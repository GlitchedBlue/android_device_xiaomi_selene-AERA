#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Stage selene's Mali graphics stack before AERA opens the GPU.
#
# Started as the `selene-gpu` service at the end of `on post-fs`. The recovery
# app maps the dynamic partitions a few seconds into boot, so this polls for
# them by name instead of assuming dm minors (they change every boot).
#
# Order matters: AERA opens the GPU ~12 s into boot, so the cheap pieces (the
# vendor bind and the gralloc1 shim) must be in place before the slow full
# library staging. Everything the backend needs at open time is reachable from
# /gpu/stock-* and /gpu/lib64 as soon as the partitions mount.

export PATH=/system/bin:/sbin:/vendor/bin
LOG=/tmp/aera-gpu-boot.log
[ -f "$LOG" ] || : > "$LOG"

log() { echo "$(date +%H:%M:%S) $*" >> "$LOG"; }

# The library search path for the private Mali linker namespace. The stock
# system partition is listed directly so the driver and HWC resolve their
# Android 12 dependencies even before the full staging finishes.
GPU_LIBS="/gpu/lib64:/gpu/stock-system/system/lib64:/gpu/stock-system/system/lib64/vndk-33:/gpu/stock-system/system/lib64/vndk-sp-33:/gpu/stock-system/system/lib64/vndk-32:/gpu/stock-system/system/lib64/vndk-sp-32:/vendor/lib64:/vendor/lib64/hw:/vendor/lib64/egl:/vendor/lib64/mt6768:/system/lib64"

log "selene-gpu-setup starting (pid $$)"
mkdir -p /gpu /gpu/stock-vendor /gpu/stock-system /gpu-rescue /gpu/lib64/hw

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

# AERA maps the partitions; wait for them instead of racing it.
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

mount_ro() {
    dev="$1"
    dest="$2"
    [ -n "$dev" ] && [ -b "$dev" ] || return 1
    mountpoint -q "$dest" && return 0
    mount -o ro "$dev" "$dest" 2>/dev/null
}

mount_ro "$VENDOR_DEV" /gpu/stock-vendor && log "mounted $VENDOR_DEV -> /gpu/stock-vendor"
mount_ro "$SYSTEM_DEV" /gpu/stock-system && log "mounted $SYSTEM_DEV -> /gpu/stock-system"

# by-name links must match what is actually mapped. The old script wrote
# system->dm-4 / vendor->dm-6, which are prism_a / mi_ext_a on a normal boot.
mkdir -p /dev/block/by-name
[ -n "$VENDOR_DEV" ] && ln -sf "$VENDOR_DEV" /dev/block/by-name/vendor
[ -n "$SYSTEM_DEV" ] && ln -sf "$SYSTEM_DEV" /dev/block/by-name/system
PRODUCT_DEV=$(resolve_dm product_a) || PRODUCT_DEV=""
[ -n "$PRODUCT_DEV" ] && ln -sf "$PRODUCT_DEV" /dev/block/by-name/product
log "by-name: system=${SYSTEM_DEV:-?} vendor=${VENDOR_DEV:-?} product=${PRODUCT_DEV:-?}"

# Rescue/blob store (optional; gralloc1 shim overrides still live there).
RESCUE_DEV=""
for candidate in /dev/block/by-name/rescue /dev/block/mmcblk0p50; do
    if [ -b "$candidate" ]; then RESCUE_DEV="$candidate"; break; fi
done
if [ -n "$RESCUE_DEV" ] && ! mountpoint -q /gpu-rescue; then
    mount -o ro -t ext4 "$RESCUE_DEV" /gpu-rescue 2>/dev/null &&
        log "mounted $RESCUE_DEV -> /gpu-rescue" || log "could not mount $RESCUE_DEV"
fi

for misc in mali0 ion; do
    [ -e "/dev/$misc" ] && continue
    minor=$(cat "/sys/class/misc/$misc/dev" 2>/dev/null | cut -d: -f2)
    [ -n "$minor" ] && mknod "/dev/$misc" c 10 "$minor" 2>/dev/null &&
        log "created /dev/$misc (10:$minor)"
done

# --- fast path: everything the backend needs at GPU open time -------------
# Bind the stock vendor tree at /vendor first: HALs and the EGL driver look
# there before the slower staging finishes.
if [ -f /gpu/stock-vendor/lib64/egl/libGLES_mali.so ] && ! mountpoint -q /vendor; then
    mount --bind /gpu/stock-vendor /vendor 2>/dev/null &&
        log "bound /gpu/stock-vendor -> /vendor" || log "could not bind stock vendor -> /vendor"
fi

# The gralloc1 shim is part of the ramdisk. Copy it now (not after staging)
# and seed the MediaTek allocator/mapper it dlopens from /gpu/lib64/hw.
GRALLOC=""
if [ -f /gpu-rescue/aera-gpu/vendor/lib64/hw/gralloc.mt6768.so ]; then
    GRALLOC=/gpu-rescue/aera-gpu/vendor/lib64/hw/gralloc.mt6768.so
elif [ -f /system/lib64/libaera_gralloc1.so ]; then
    if cp -f /system/lib64/libaera_gralloc1.so /gpu/lib64/hw/.gralloc.tmp 2>/dev/null; then
        chmod 644 /gpu/lib64/hw/.gralloc.tmp 2>/dev/null
        mv -f /gpu/lib64/hw/.gralloc.tmp /gpu/lib64/hw/gralloc.mt6768.so 2>/dev/null
    fi
    [ -f /gpu/lib64/hw/gralloc.mt6768.so ] && GRALLOC=/gpu/lib64/hw/gralloc.mt6768.so
elif [ -f /gpu/lib64/hw/gralloc.mt6768.so ]; then
    GRALLOC=/gpu/lib64/hw/gralloc.mt6768.so
fi

# hw_get_module() style dependencies of the shim, linked from the real vendor
# hw/ so an explicit-path dlopen still resolves them.
for module in \
    android.hardware.graphics.allocator@4.0-impl-mediatek.so \
    android.hardware.graphics.mapper@4.0-impl-mediatek.so; do
    if [ -f "/gpu/stock-vendor/lib64/hw/$module" ]; then
        ln -sf "/gpu/stock-vendor/lib64/hw/$module" "/gpu/lib64/hw/$module" 2>/dev/null
    fi
done
log "gralloc1 shim: ${GRALLOC:-missing}"

# Publish early; if the properties are read-only this is a no-op and the
# static prop.default values (which already point at /gpu paths) win.
DRIVER=/gpu/stock-vendor/lib64/egl/libGLES_mali.so
HWC=/gpu/stock-vendor/lib64/hw/hwcomposer.mt6768.so
[ -f "$DRIVER" ] || DRIVER=/vendor/lib64/egl/libGLES_mali.so
[ -f "$HWC" ] || HWC=/vendor/lib64/hw/hwcomposer.mt6768.so

set_gpu_prop() {
    key="$1"
    value="$2"
    command -v resetprop >/dev/null 2>&1 && resetprop "$key" "$value" 2>/dev/null
    setprop "$key" "$value" 2>/dev/null
    log "$key=$(getprop "$key" 2>/dev/null)"
}

if [ -f "$DRIVER" ] && [ -f "$HWC" ] && [ -n "$GRALLOC" ]; then
    set_gpu_prop ro.aera.gpu.mali_driver "$DRIVER"
    set_gpu_prop ro.aera.gpu.mali_libraries "$GPU_LIBS"
    set_gpu_prop ro.aera.gpu.gralloc "$GRALLOC"
    set_gpu_prop ro.aera.gpu.hwcomposer "$HWC"
    set_gpu_prop ro.aera.gpu.mali_permitted_paths "/gpu:/gpu-rescue:/vendor:/system"
    set_gpu_prop ro.aera.gpu.hwc_acquire_fence_ownership composer
fi

# --- slow path: full stock library staging into /gpu/lib64 -----------------
sh /system/bin/selene-gpu-libraries.sh >> "$LOG" 2>&1 || log "library staging failed"
log "staged: $(ls /gpu/lib64 2>/dev/null | wc -l) entries in /gpu/lib64"

# libraries.sh must not have replaced the shim with a vendor stub; re-check.
[ -n "$GRALLOC" ] || GRALLOC=/gpu/lib64/hw/gralloc.mt6768.so

for f in "$DRIVER" "$HWC" "$GRALLOC" /gpu/lib64/libui.so /gpu/lib64/libnativewindow.so /gpu/lib64/libgui.so; do
    if [ -f "$f" ] || [ -L "$f" ]; then log "present: $f"; else log "missing: $f"; fi
done

if [ -f "$DRIVER" ] && [ -f "$HWC" ] && [ -f "$GRALLOC" ] &&
   [ -e /gpu/lib64/libui.so ] && [ -e /gpu/lib64/libnativewindow.so ] && [ -e /gpu/lib64/libgui.so ]; then
    log "GPU stack ready: driver=$DRIVER gralloc=$GRALLOC hwc=$HWC"
else
    log "GPU stack incomplete: driver=${DRIVER:-missing} gralloc=${GRALLOC:-missing} hwc=${HWC:-missing}"
    log "Mali backend will stay in software rendering"
fi

log "done"
exit 0
