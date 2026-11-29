#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Stage selene's Mali graphics stack before AERA starts.
#
# This runs at `on post-fs` in init.recovery.mt6768.rc, before init
# starts any service class. `exec` makes init wait for it.
#
# selene uses dynamic partitions: vendor/system are inside `super`.
# The Mali driver at /vendor/lib64/egl/libGLES_mali.so needs libraries
# from BOTH /vendor and /system (libui.so, libnativewindow.so, etc.).
# We bind-mount the real partitions so the driver finds all its deps.
#
# The blob store on `rescue` holds gralloc.mt6768.so (gralloc1 shim)
# which is NOT on the stock vendor. Everything else comes from stock.

export PATH=/system/bin:/sbin:/vendor/bin
LOG=/tmp/aera-gpu-boot.log
: > "$LOG"

log() { echo "$*" >> "$LOG"; }

mkdir -p /gpu /gpu-rescue /gpu/stock-vendor /gpu/stock-system

# Mount the blob store (for gralloc1 shim)
if ! grep -qs " /gpu-rescue " /proc/mounts; then
    mount -o ro /dev/block/by-name/rescue /gpu-rescue 2>/dev/null &&
        log "mounted rescue -> /gpu-rescue" ||
        log "could not mount rescue"
fi

# Bind-mount real vendor (dm-6) and system (dm-4) so Mali driver finds deps
# These are the logical partitions mapped by init before on post-fs runs
if ! grep -qs " /gpu/stock-vendor " /proc/mounts; then
    mount --bind /vendor /gpu/stock-vendor 2>/dev/null &&
        log "bound /vendor -> /gpu/stock-vendor" ||
        log "could not bind /vendor"
fi

if ! grep -qs " /gpu/stock-system " /proc/mounts; then
    mount --bind /system_root /gpu/stock-system 2>/dev/null &&
        log "bound /system_root -> /gpu/stock-system" ||
        log "could not bind /system_root"
fi

# Verify the three critical blobs exist
for f in \
    "/vendor/lib64/egl/libGLES_mali.so" \
    "/vendor/lib64/hw/hwcomposer.mt6768.so" \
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