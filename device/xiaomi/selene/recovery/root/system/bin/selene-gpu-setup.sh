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
# Mount blob store (primary, stable source).
mount -o ro -t ext4 /dev/block/by-name/rescue /gpu-rescue 2>/dev/null &&
    log "mounted rescue -> /gpu-rescue" ||
    log "could not mount rescue"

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

log "done"