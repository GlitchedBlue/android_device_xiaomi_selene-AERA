#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Stage selene's Mali graphics stack before AERA starts.
#
# This runs at `on post-fs` in init.recovery.mt6768.rc, after init has
# bind-mounted /vendor -> /gpu/stock-vendor and /system_root -> /gpu/stock-system.
# The bind mounts are created by init's mount command so they survive recovery restarts.
#
# The blob store on `rescue` holds gralloc.mt6768.so (gralloc1 shim)
# which is NOT on the stock vendor. Everything else comes from stock.
#
# This script verifies the bind mounts and then runs the library stager.

export PATH=/system/bin:/sbin:/vendor/bin
LOG=/tmp/aera-gpu-boot.log
: > "$LOG"

log() { echo "$*" >> "$LOG"; }

# Verify bind mounts exist (created by init)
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