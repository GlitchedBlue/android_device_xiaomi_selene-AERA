#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Stage selene's Mali graphics stack before AERA starts.
#
# This runs as an `exec` on post-fs in init.recovery.mt6768.rc, before init
# starts any service class. `exec` makes init wait for it.
#
# selene uses dynamic partitions: vendor/system are inside `super`.
# The dm devices are unstable in recovery (remapped by recovery app).
# Primary source: blob store (mmcblk0p50, static ext4). Fallback: stock partitions.

export PATH=/system/bin:/sbin:/vendor/bin
LOG=/tmp/aera-gpu-boot.log
: > "$LOG"

log() { echo "$*" >> "$LOG"; }

log "selene-gpu-setup starting"
mkdir -p /gpu /gpu/stock-vendor /gpu/stock-system /gpu-rescue

# ---------------------------------------------------------------------------
# Map dynamic partitions and create by-name symlinks.
mkdir -p /dev/block
for i in 0 1 2 3 4 5 6; do
    [ -b /dev/block/dm-$i ] || mknod /dev/block/dm-$i b 253 $i 2>/dev/null
done
mkdir -p /dev/block/by-name
ln -sf /dev/block/dm-4 /dev/block/by-name/system 2>/dev/null
ln -sf /dev/block/dm-6 /dev/block/by-name/vendor 2>/dev/null
ln -sf /dev/block/dm-5 /dev/block/by-name/product 2>/dev/null

# ---------------------------------------------------------------------------
# Mount blob store (primary, stable source). The by-name symlink is normally
# created by ueventd, but recovery can come up before it exists, so fall back
# to the raw block device (rescue is mmcblk0p50 on this device).
RESCUE_DEV=""
for candidate in /dev/block/by-name/rescue /dev/block/mmcblk0p50; do
    if [ -b "$candidate" ]; then
        RESCUE_DEV="$candidate"
        break
    fi
done
if [ -n "$RESCUE_DEV" ]; then
    mount -o ro -t ext4 "$RESCUE_DEV" /gpu-rescue 2>/dev/null &&
        log "mounted $RESCUE_DEV -> /gpu-rescue" ||
        log "could not mount $RESCUE_DEV"
else
    log "no rescue block device found"
fi

# ---------------------------------------------------------------------------
# Try to mount stock vendor (dm-6) and system (dm-4) with retry.
# These are unstable in recovery; don't block if unavailable.
log "attempting to mount stock partitions..."
for attempt in 1 2 3 4 5; do
    if mount -o ro /dev/block/dm-6 /gpu/stock-vendor 2>/dev/null; then
        log "mounted /dev/block/dm-6 -> /gpu/stock-vendor"
        break
    fi
    sleep 1
done

for attempt in 1 2 3 4 5; do
    if mount -o ro /dev/block/dm-4 /gpu/stock-system 2>/dev/null; then
        log "mounted /dev/block/dm-4 -> /gpu/stock-system"
        break
    fi
    sleep 1
done

# ---------------------------------------------------------------------------
# Create Mali and ION device nodes.
for misc in mali0 ion; do
    minor=$(cat /sys/class/misc/$misc/dev 2>/dev/null | cut -d: -f2)
    if [ -n "$minor" ]; then
        mknod /dev/$misc c 10 $minor 2>/dev/null && log "created /dev/$misc (10:$minor)"
    fi
done

# ---------------------------------------------------------------------------
# Bind-mount vendor: prefer stock vendor, fallback to blob store.
# GPU properties point at /vendor/lib64/...
if [ -f /gpu/stock-vendor/lib64/egl/libGLES_mali.so ]; then
    mount --bind /gpu/stock-vendor /vendor 2>/dev/null &&
        log "bound /gpu/stock-vendor -> /vendor" ||
        log "could not bind /gpu/stock-vendor -> /vendor"
elif [ -f /gpu-rescue/aera-gpu/vendor/lib64/egl/libGLES_mali.so ]; then
    mount --bind /gpu-rescue/aera-gpu/vendor /vendor 2>/dev/null &&
        log "bound /gpu-rescue/aera-gpu/vendor -> /vendor (blob store fallback)" ||
        log "could not bind blob store vendor"
fi

# ---------------------------------------------------------------------------
# Verify critical blobs (prefer stock, fallback to blob store).
for f in \
    "/gpu/stock-vendor/lib64/egl/libGLES_mali.so" \
    "/gpu/stock-vendor/lib64/hw/hwcomposer.mt6768.so" \
    "/gpu-rescue/aera-gpu/vendor/lib64/hw/gralloc.mt6768.so"; do
    if [ -f "$f" ]; then
        log "present: $f"
    else
        log "missing: $f"
    fi
done

# ---------------------------------------------------------------------------
# Stage soname links from stock partitions + blob store.
sh /system/bin/selene-gpu-libraries.sh >> "$LOG" 2>&1 || log "library staging failed"
log "staged: $(ls /gpu/lib64 2>/dev/null | wc -l) libraries in /gpu/lib64"

# ---------------------------------------------------------------------------
# Publish the GPU configuration to the Mali backend. The values are also in
# PRODUCT_DEFAULT_PROPERTY_OVERRIDES, but recovery init does not always load
# prop.default, and a missing ro.aera.gpu.* makes the backend fall straight
# back to software rendering. Setting them here is the dependable path; if the
# static values did load, the ro.* writes below are refused and change nothing.
#
# Blob store first (stable ext4 on `rescue`), then the stock mount. Do not
# point these at dm-4/dm-6 directly: AERA remaps the dynamic partitions while
# it is running, so a path that resolves at post-fs can vanish later.
BLOB=/gpu-rescue/aera-gpu

set_gpu_prop() {
    key="$1"
    value="$2"
    command -v resetprop >/dev/null 2>&1 && resetprop "$key" "$value" 2>/dev/null
    setprop "$key" "$value" 2>/dev/null
    log "$key=$(getprop "$key" 2>/dev/null)"
}

if [ -f "$BLOB/vendor/lib64/egl/libGLES_mali.so" ]; then
    DRIVER="$BLOB/vendor/lib64/egl/libGLES_mali.so"
elif [ -f /vendor/lib64/egl/libGLES_mali.so ]; then
    DRIVER=/vendor/lib64/egl/libGLES_mali.so
else
    DRIVER=""
fi

if [ -f "$BLOB/vendor/lib64/hw/gralloc.mt6768.so" ]; then
    GRALLOC="$BLOB/vendor/lib64/hw/gralloc.mt6768.so"
elif [ -f /gpu/lib64/hw/gralloc.mt6768.so ]; then
    GRALLOC=/gpu/lib64/hw/gralloc.mt6768.so
else
    GRALLOC=/vendor/lib64/hw/gralloc.mt6768.so
fi

if [ -f "$BLOB/vendor/lib64/hw/hwcomposer.mt6768.so" ]; then
    HWC="$BLOB/vendor/lib64/hw/hwcomposer.mt6768.so"
else
    HWC=/vendor/lib64/hw/hwcomposer.mt6768.so
fi

if [ -n "$DRIVER" ] && [ -f "$GRALLOC" ] && [ -f "$HWC" ]; then
    log "GPU stack: driver=$DRIVER gralloc=$GRALLOC hwc=$HWC"
    set_gpu_prop ro.aera.gpu.mali_driver "$DRIVER"
    set_gpu_prop ro.aera.gpu.mali_libraries "/gpu/lib64:/vendor/lib64:/system/lib64"
    set_gpu_prop ro.aera.gpu.gralloc "$GRALLOC"
    set_gpu_prop ro.aera.gpu.hwcomposer "$HWC"
    set_gpu_prop ro.aera.gpu.mali_permitted_paths "/gpu:/gpu-rescue:/vendor:/system"
    set_gpu_prop ro.aera.gpu.hwc_acquire_fence_ownership composer
    set_gpu_prop ro.aera.gpu.native_fence true
    set_gpu_prop ro.aera.gpu.mali_buffers 3
else
    log "GPU stack incomplete: driver=$DRIVER gralloc=$GRALLOC hwc=$HWC"
    log "Mali backend will stay in software rendering"
fi

log "done"
