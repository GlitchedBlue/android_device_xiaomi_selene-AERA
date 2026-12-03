#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Stage selene's Mali graphics stack before AERA opens the GPU.
#
# Started as the `selene-gpu` service at the end of `on post-fs` and also
# invoked synchronously from MaliDisplay::OpenDriver() when the driver is not
# staged yet. The service runs in parallel with the recovery app, so it must
# wait for AERA to map the dynamic partitions: they do not exist at post-fs.
#
# selene uses dynamic partitions: vendor/system are inside `super`, mapped by
# the recovery app a few seconds into boot. Never assume dm minors: the kernel
# assigns them per boot. Resolve by the name in /sys/block/dm-*/dm/name.
# Primary blob source: the rescue partition (mmcblk0p50, static ext4).
# Fallback: the stock vendor/system partitions themselves.

export PATH=/system/bin:/sbin:/vendor/bin
LOG=/tmp/aera-gpu-boot.log
[ -f "$LOG" ] || : > "$LOG"

log() { echo "$(date +%H:%M:%S) $*" >> "$LOG"; }

log "selene-gpu-setup starting (pid $$)"
mkdir -p /gpu /gpu/stock-vendor /gpu/stock-system /gpu-rescue /gpu/lib64/hw

# Resolve a dynamic partition name (system_a, vendor_a, ...) to its live
# /dev/block/dm-N. dm minors are not stable, so this is the only safe way.
resolve_dm() {
    name="$1"
    for d in /sys/block/dm-*; do
        [ -e "$d/dm/name" ] || continue
        [ "$(cat "$d/dm/name" 2>/dev/null)" = "$name" ] || continue
        dev="/dev/block/$(basename "$d")"
        [ -b "$dev" ] || continue
        echo "$dev"
        return 0
    done
    return 1
}

# AERA maps the partitions; wait for them instead of racing it. 90 s covers a
# cold first boot with a slow userdata/metadata read.
VENDOR_DEV=""
SYSTEM_DEV=""
i=0
while [ $i -lt 90 ]; do
    VENDOR_DEV=$(resolve_dm vendor_a) || VENDOR_DEV=""
    SYSTEM_DEV=$(resolve_dm system_a) || SYSTEM_DEV=""
    [ -n "$VENDOR_DEV" ] && [ -n "$SYSTEM_DEV" ] && break
    i=$((i + 1))
    sleep 1
done
log "partitions: vendor_a=${VENDOR_DEV:-missing} system_a=${SYSTEM_DEV:-missing}"

# Mount the stock partitions read-only. erofs/module autodetect.
mount_ro() {
    dev="$1"
    dest="$2"
    [ -n "$dev" ] && [ -b "$dev" ] || return 1
    mountpoint -q "$dest" && return 0
    mount -o ro "$dev" "$dest" 2>/dev/null
}

mount_ro "$VENDOR_DEV" /gpu/stock-vendor && log "mounted $VENDOR_DEV -> /gpu/stock-vendor"
mount_ro "$SYSTEM_DEV" /gpu/stock-system && log "mounted $SYSTEM_DEV -> /gpu/stock-system"

# Keep the by-name links consistent with what is actually mapped. Only these
# names; the old script wrote system->dm-4 / vendor->dm-6, which are prism_a
# and mi_ext_a on a normal boot and made recovery mount the wrong partition.
mkdir -p /dev/block/by-name
[ -n "$VENDOR_DEV" ] && ln -sf "$VENDOR_DEV" /dev/block/by-name/vendor
[ -n "$SYSTEM_DEV" ] && ln -sf "$SYSTEM_DEV" /dev/block/by-name/system
PRODUCT_DEV=$(resolve_dm product_a) || PRODUCT_DEV=""
[ -n "$PRODUCT_DEV" ] && ln -sf "$PRODUCT_DEV" /dev/block/by-name/product
log "by-name: system=${SYSTEM_DEV:-?} vendor=${VENDOR_DEV:-?} product=${PRODUCT_DEV:-?}"

# Rescue/blob store (optional but preferred for the gralloc1 shim).
RESCUE_DEV=""
for candidate in /dev/block/by-name/rescue /dev/block/mmcblk0p50; do
    if [ -b "$candidate" ]; then RESCUE_DEV="$candidate"; break; fi
done
if [ -n "$RESCUE_DEV" ] && ! mountpoint -q /gpu-rescue; then
    mount -o ro -t ext4 "$RESCUE_DEV" /gpu-rescue 2>/dev/null &&
        log "mounted $RESCUE_DEV -> /gpu-rescue" || log "could not mount $RESCUE_DEV"
fi

# Mali/ION character devices are normally created by ueventd, but recovery
# sometimes starts before /dev is fully populated.
for misc in mali0 ion; do
    [ -e "/dev/$misc" ] && continue
    minor=$(cat "/sys/class/misc/$misc/dev" 2>/dev/null | cut -d: -f2)
    [ -n "$minor" ] && mknod "/dev/$misc" c 10 "$minor" 2>/dev/null &&
        log "created /dev/$misc (10:$minor)"
done

# Stage the vendor EGL/GLES stack into /gpu/lib64. This also creates the /hw
# links the gralloc1 shim and hw_get_module() need.
sh /system/bin/selene-gpu-libraries.sh >> "$LOG" 2>&1 || log "library staging failed"
log "staged: $(ls /gpu/lib64 2>/dev/null | wc -l) entries in /gpu/lib64"

# The gralloc1 shim is small and now part of the recovery ramdisk. Prefer the
# blob-store copy when it exists (it can be updated without rebuilding boot),
# otherwise copy the ramdisk copy to /gpu/lib64/hw. The MTK allocator impl is
# found by the shim under /gpu/lib64/hw, which libraries.sh populated.
GRALLOC=""
if [ -f /gpu-rescue/aera-gpu/vendor/lib64/hw/gralloc.mt6768.so ]; then
    GRALLOC=/gpu-rescue/aera-gpu/vendor/lib64/hw/gralloc.mt6768.so
elif [ -f /system/lib64/libaera_gralloc1.so ]; then
    mkdir -p /gpu/lib64/hw
    cp -f /system/lib64/libaera_gralloc1.so /gpu/lib64/hw/.gralloc.tmp 2>/dev/null &&
        chmod 644 /gpu/lib64/hw/.gralloc.tmp 2>/dev/null &&
        mv -f /gpu/lib64/hw/.gralloc.tmp /gpu/lib64/hw/gralloc.mt6768.so 2>/dev/null &&
        GRALLOC=/gpu/lib64/hw/gralloc.mt6768.so
elif [ -f /gpu/lib64/hw/gralloc.mt6768.so ]; then
    GRALLOC=/gpu/lib64/hw/gralloc.mt6768.so
fi
log "gralloc1 shim: ${GRALLOC:-missing}"

# Expose the stock vendor tree at /vendor (the EGL driver's DT_NEEDED and
# hw_get_module("hwcomposer") resolve there). The blob store is used only if
# the real vendor could not be mounted.
if [ -f /gpu/stock-vendor/lib64/egl/libGLES_mali.so ]; then
    if ! mountpoint -q /vendor; then
        mount --bind /gpu/stock-vendor /vendor 2>/dev/null &&
            log "bound /gpu/stock-vendor -> /vendor" || log "could not bind stock vendor -> /vendor"
    fi
    DRIVER=/vendor/lib64/egl/libGLES_mali.so
    HWC=/vendor/lib64/hw/hwcomposer.mt6768.so
elif [ -f /gpu-rescue/aera-gpu/vendor/lib64/egl/libGLES_mali.so ]; then
    if ! mountpoint -q /vendor; then
        mount --bind /gpu-rescue/aera-gpu/vendor /vendor 2>/dev/null &&
            log "bound blob store vendor -> /vendor" || log "could not bind blob vendor"
    fi
    DRIVER=/vendor/lib64/egl/libGLES_mali.so
    HWC=/vendor/lib64/hw/hwcomposer.mt6768.so
else
    DRIVER=""
    HWC=""
fi

# Verify the critical pieces before advertising the stack.
for f in "$DRIVER" "$HWC" "${GRALLOC:-/nonexistent}" \
         /gpu/lib64/libui.so /gpu/lib64/libnativewindow.so /gpu/lib64/libgui.so; do
    if [ -f "$f" ] || [ -L "$f" ]; then log "present: $f"; else log "missing: $f"; fi
done

set_gpu_prop() {
    key="$1"
    value="$2"
    command -v resetprop >/dev/null 2>&1 && resetprop "$key" "$value" 2>/dev/null
    setprop "$key" "$value" 2>/dev/null
    log "$key=$(getprop "$key" 2>/dev/null)"
}

if [ -n "$DRIVER" ] && [ -n "$HWC" ] && [ -n "$GRALLOC" ] &&
   [ -e /gpu/lib64/libui.so ] && [ -e /gpu/lib64/libnativewindow.so ] && [ -e /gpu/lib64/libgui.so ]; then
    set_gpu_prop ro.aera.gpu.mali_driver "$DRIVER"
    set_gpu_prop ro.aera.gpu.mali_libraries "/gpu/lib64:/vendor/lib64:/system/lib64"
    set_gpu_prop ro.aera.gpu.gralloc "$GRALLOC"
    set_gpu_prop ro.aera.gpu.hwcomposer "$HWC"
    set_gpu_prop ro.aera.gpu.mali_permitted_paths "/gpu:/gpu-rescue:/vendor:/system"
    set_gpu_prop ro.aera.gpu.hwc_acquire_fence_ownership composer
    log "GPU stack ready: driver=$DRIVER gralloc=$GRALLOC hwc=$HWC"
else
    log "GPU stack incomplete: driver=${DRIVER:-missing} gralloc=${GRALLOC:-missing} hwc=${HWC:-missing}"
    log "Mali backend will stay in software rendering"
fi

log "done"
exit 0
