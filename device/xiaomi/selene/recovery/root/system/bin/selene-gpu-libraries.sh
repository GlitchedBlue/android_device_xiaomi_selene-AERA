#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Build /gpu/lib64 from the stock libraries in real partitions + blob store.
#
# The Mali backend puts this directory on its private linker namespace search
# path, so the vendor EGL driver and HALs resolve their own matching Android 12
# dependencies instead of AERA's Android 16 ones. Only libc/libm/libdl are
# deliberately not linked: the driver namespace is linked to the recovery
# process for exactly those three, and the driver must use the process copy of
# them or its malloc/file state would diverge from AERA's.
#
# Links point to /gpu/stock-vendor, /gpu/stock-system, and /gpu-rescue.
# These are all listed in ro.aera.gpu.mali_permitted_paths. bionic checks the
# *realpath* of a library against the namespace's permitted paths, so a link
# that leaves those paths is refused even though the path it was opened by is allowed.

set -e
mkdir -p /gpu/lib64

# Sources: real partitions (bind-mounted) + blob store
VENDOR_REAL=/gpu/stock-vendor
SYSTEM_REAL=/gpu/stock-system
BLOB_VENDOR=/gpu-rescue/aera-gpu/vendor
BLOB_SYSTEM=/gpu-rescue/aera-gpu/system

# Stage from real vendor + system (where libui.so, libnativewindow.so, etc. live)
for directory in \
    "$SYSTEM_REAL/system/lib64" \
    "$SYSTEM_REAL/system/lib64/vndk-33" \
    "$SYSTEM_REAL/system/lib64/vndk-sp-33" \
    "$SYSTEM_REAL/system/lib64/vndk-32" \
    "$SYSTEM_REAL/system/lib64/vndk-sp-32" \
    "$VENDOR_REAL/lib64" \
    "$VENDOR_REAL/lib64/mt6768" \
    "$VENDOR_REAL/lib64/hw" \
    "$BLOB_SYSTEM/lib64" \
    "$BLOB_SYSTEM/lib64/vndk-33" \
    "$BLOB_SYSTEM/lib64/vndk-sp-33" \
    "$BLOB_SYSTEM/lib64/vndk-32" \
    "$BLOB_SYSTEM/lib64/vndk-sp-32" \
    "$BLOB_SYSTEM/lib64/vndk-31" \
    "$BLOB_SYSTEM/lib64/vndk-sp-31" \
    "$BLOB_VENDOR/lib64"; do
    [ -d "$directory" ] || continue
    for library in "$directory"/*.so; do
        [ -f "$library" ] || continue
        name=${library##*/}
        case "$name" in
            libc.so|libdl.so|libm.so) continue ;;
        esac
        ln -sf "$library" "/gpu/lib64/$name" 2>/dev/null || true
    done
done

# Last resort: the recovery ramdisk own Android 16 /system/lib64. The probe ran
# with /system/lib64 after the stock paths and the driver resolved through it
# (libui.so, libnativewindow.so, libgui.so, ...), so fill in only the names the
# stock vendor/system and the blob store did not supply. Stock A12 wins when
# it is reachable; this keeps the namespace complete when dm-4 does not mount.
for directory in /system/lib64 /system/lib64/vndk-33 /system/lib64/vndk-sp-33; do
    [ -d "$directory" ] || continue
    for library in "$directory"/*.so; do
        [ -f "$library" ] || continue
        name=${library##*/}
        case "$name" in
            libc.so|libdl.so|libm.so) continue ;;
        esac
        if [ -e "/gpu/lib64/$name" ]; then
            continue
        fi
        ln -sf "$library" "/gpu/lib64/$name" 2>/dev/null || true
    done
done

# libGLES_mali.so is the combined EGL/GLES driver; expose the usual sonames.
# Prefer the real vendor copy; fall back to the blob store.
MALI_DRIVER=""
if [ -f "$VENDOR_REAL/lib64/egl/libGLES_mali.so" ]; then
    MALI_DRIVER="$VENDOR_REAL/lib64/egl/libGLES_mali.so"
elif [ -f "$BLOB_VENDOR/lib64/egl/libGLES_mali.so" ]; then
    MALI_DRIVER="$BLOB_VENDOR/lib64/egl/libGLES_mali.so"
fi
if [ -n "$MALI_DRIVER" ]; then
    for library in libGLESv1_CM.so libGLESv2.so libEGL.so; do
        ln -sf "$MALI_DRIVER" "/gpu/lib64/$library" 2>/dev/null || true
    done
fi

# hw_get_module() resolves HAL modules under <search path>/hw, and the gralloc1
# shim looks for the MediaTek allocator next to itself. Put the modules where
# both can find them.
mkdir -p /gpu/lib64/hw
for module in \
    gralloc.mt6768.so \
    hwcomposer.mt6768.so \
    android.hardware.graphics.allocator@4.0-impl-mediatek.so \
    android.hardware.graphics.mapper@4.0-impl-mediatek.so; do
    # Try blob store first (gralloc1 shim), then real vendor
    if [ -f "$BLOB_VENDOR/lib64/hw/$module" ]; then
        ln -sf "$BLOB_VENDOR/lib64/hw/$module" "/gpu/lib64/hw/$module"
    elif [ -f "$VENDOR_REAL/lib64/hw/$module" ]; then
        ln -sf "$VENDOR_REAL/lib64/hw/$module" "/gpu/lib64/hw/$module"
    fi
done

# The MediaTek vendor ships some modules under lib64/mt6768 and some HIDL
# interface libraries under lib64/hw. hw_get_module() only searches hw/, so
# make the interface libraries reachable from there too.
for library in "$VENDOR_REAL"/lib64/hw/*.so; do
    [ -f "$library" ] || continue
    name=${library##*/}
    ln -sf "$library" "/gpu/lib64/hw/$name" 2>/dev/null || true
done

# One line in the boot log that says whether the system deps are actually
# present. The Mali backend needs all of these to reach the GPU.
for dep in libui.so libnativewindow.so libgui.so libutils.so libbase.so; do
    if [ -e "/gpu/lib64/$dep" ]; then
        echo "system dep present: $dep -> $(readlink -f "/gpu/lib64/$dep" 2>/dev/null)"
    else
        echo "system dep missing: $dep"
    fi
done
