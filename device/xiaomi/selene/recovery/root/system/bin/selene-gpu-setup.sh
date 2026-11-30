#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Stage selene's Mali graphics stack before AERA starts.
#
# This runs at `on post-fs` in init.recovery.mt6768.rc, before init
# starts any service class. `exec` makes init wait for it.
#
# selene uses dynamic partitions: vendor/system are inside `super`.
# `vendor` is dm-6 (pl_b, erofs) and `system` is dm-4 (system_ext_a) on this device.
# The ramdisk's /vendor directory is EMPTY -- the real vendor only appears after the
# logical partition is mapped and mounted. So we bind-mount the real
# device nodes ourselves and point the GPU staging at those paths.
#
# The Mali driver at /vendor/lib64/egl/libGLES_mali.so needs libraries
# from BOTH /vendor and /system (libui.so, libnativewindow.so, etc.).

export PATH=/system/bin:/sbin:/vendor/bin
LOG=/tmp/aera-gpu-boot.log
: > "$LOG"

log() { echo "$*" >> "$LOG"; }

mkdir -p /gpu /gpu/stock-vendor /gpu/stock-system

# ---------------------------------------------------------------------------
# Map dynamic partitions (dm-4=system, dm-5=product, dm-6=vendor) and create
# by-name symlinks. The kernel exposes them as /sys/block/dm-* but ueventd
# may not create the /dev/block/dm-* nodes in recovery.
mkdir -p /dev/block
for i in 0 1 2 3 4 5 6; do
    [ -b /dev/block/dm-$i ] || mknod /dev/block/dm-$i b 253 $i 2>/dev/null
done
mkdir -p /dev/block/by-name
ln -sf /dev/block/dm-4 /dev/block/by-name/system 2>/dev/null
ln -sf /dev/block/dm-6 /dev/block/by-name/vendor 2>/dev/null
ln -sf /dev/block/dm-5 /dev/block/by-name/product 2>/dev/null

# ---------------------------------------------------------------------------
# Create Mali and ION device nodes (kernel creates them under /sys/class/misc/
# but ueventd may not run in recovery; create them manually from the misc major
# and the dynamic minors exposed in sysfs).
for misc in mali0 ion; do
    minor=$(cat /sys/class/misc/$misc/dev 2>/dev/null | cut -d: -f2)
    if [ -n "$minor" ]; then
        mknod /dev/$misc c 10 $minor 2>/dev/null && log "created /dev/$misc (10:$minor)"
    fi
done

# ---------------------------------------------------------------------------
# Mount the real vendor (dm-6, erofs) read-only under /gpu/stock-vendor.
# The ramdisk /vendor is an empty directory, so bind-mounting it is useless.
# ---------------------------------------------------------------------------
VENDOR_DEV=""
for candidate in \
    /dev/block/dm-6 \
    /dev/block/mmcblk0p51 \
    /dev/block/by-name/vendor \
    /dev/block/by-name/vendor_a; do
    if [ -b "$candidate" ]; then
        VENDOR_DEV="$candidate"
        break
    fi
done

if [ -n "$VENDOR_DEV" ]; then
    if mount -o ro -t erofs "$VENDOR_DEV" /gpu/stock-vendor 2>/dev/null; then
        log "mounted $VENDOR_DEV -> /gpu/stock-vendor"
    else
        log "could not mount $VENDOR_DEV"
    fi
else
    log "no vendor block device found"
fi

# ---------------------------------------------------------------------------
# Mount the real system (dm-4) read-only under /gpu/stock-system.
# ---------------------------------------------------------------------------
SYSTEM_DEV=""
for candidate in \
    /dev/block/dm-4 \
    /dev/block/mmcblk0p52 \
    /dev/block/by-name/system \
    /dev/block/by-name/system_a; do
    if [ -b "$candidate" ]; then
        SYSTEM_DEV="$candidate"
        break
    fi
done

if [ -n "$SYSTEM_DEV" ]; then
    if mount -o ro "$SYSTEM_DEV" /gpu/stock-system 2>/dev/null; then
        log "mounted $SYSTEM_DEV -> /gpu/stock-system"
    else
        log "could not mount $SYSTEM_DEV"
    fi
else
    log "no system block device found"
fi

# ---------------------------------------------------------------------------
# Bind-mount the real vendor over /vendor too, so the GPU properties that
# point at /vendor/lib64/... resolve to the actual libraries.
# ---------------------------------------------------------------------------
if [ -f /gpu/stock-vendor/lib64/egl/libGLES_mali.so ]; then
    mount --bind /gpu/stock-vendor /vendor 2>/dev/null &&
        log "bound /gpu/stock-vendor -> /vendor" ||
        log "could not bind /gpu/stock-vendor -> /vendor"
fi

# ---------------------------------------------------------------------------
# Mount the blob store (for the gralloc1 shim, when the stock vendor has
# no gralloc1 module).
# ---------------------------------------------------------------------------
mkdir -p /gpu-rescue
if ! grep -qs " /gpu-rescue " /proc/mounts; then
    mount -o ro /dev/block/by-name/rescue /gpu-rescue 2>/dev/null &&
        log "mounted rescue -> /gpu-rescue" ||
        log "could not mount rescue"
fi

# Verify the three critical blobs exist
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

# Stage soname links from real partitions + blob store
sh /system/bin/selene-gpu-libraries.sh >> "$LOG" 2>&1 || log "library staging failed"
log "staged: $(ls /gpu/lib64 2>/dev/null | wc -l) libraries in /gpu/lib64"

log "done"