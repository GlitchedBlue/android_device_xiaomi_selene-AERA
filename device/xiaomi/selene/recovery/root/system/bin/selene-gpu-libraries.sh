#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
#
# Build /gpu/lib64 from the graphics libraries of the phone's own ROM.
#
# AERA_GPU_VENDOR is a directory containing lib64/ (a mounted vendor
# partition: /gpu/stock-vendor when loop-mounted from super, or the blob
# store fallback). AERA_GPU_SYSTEM is a directory containing lib64/ (the
# ROM's /system directory, normally /gpu/stock-system/system).
#
# The Mali backend puts /gpu/lib64 on its private linker namespace search path,
# so the vendor EGL driver and HALs resolve their own matching Android 12
# dependencies instead of AERA's Android 16 ones. Only libc/libm/libdl are
# deliberately not linked: the driver namespace is linked to the recovery
# process for exactly those three, and the driver must use the process copy of
# them or its malloc/file state would diverge from AERA's.
#
# Every link points inside /gpu, /gpu/stock-vendor, /gpu/stock-system or
# /gpu-rescue, all listed in ro.aera.gpu.mali_permitted_paths. bionic checks
# the *realpath* of a library against the namespace's permitted paths, so a
# link that leaves those paths is refused even though the path it was opened
# by is allowed.

set -e
mkdir -p /gpu/lib64 /gpu/lib64/hw

VENDOR=${AERA_GPU_VENDOR:-/gpu/stock-vendor}
SYSTEM=${AERA_GPU_SYSTEM:-/gpu/stock-system/system}
SHIM=${AERA_GPU_SHIM:-/sbin/gralloc.mt6768.so}

# Resolve a library entry to a real path. ROM vendor libraries include a few
# absolute symlinks (e.g. libdpframework.so -> /vendor/lib64/mt6768/...), which
# do not resolve inside recovery because /vendor is the ramdisk directory. Map
# those back onto the mounted partition.
resolve_library() {
    entry=$1
    if [ -f "$entry" ]; then
        echo "$entry"
        return 0
    fi
    [ -L "$entry" ] || return 1
    target=$(readlink "$entry" 2>/dev/null)
    case "$target" in
        /vendor/*)
            candidate="$VENDOR/${target#/vendor/}"
            ;;
        /system/*)
            candidate="$SYSTEM/${target#/system/}"
            ;;
        /*)
            return 1
            ;;
        *)
            candidate="$(dirname "$entry")/$target"
            ;;
    esac
    [ -f "$candidate" ] || return 1
    echo "$candidate"
}

stage_dir() {
    dir=$1
    [ -d "$dir" ] || return 0
    for library in "$dir"/*.so; do
        [ -e "$library" ] || [ -L "$library" ] || continue
        name=${library##*/}
        case "$name" in
            libc.so|libdl.so|libm.so) continue ;;
        esac
        if resolved=$(resolve_library "$library"); then
            ln -sf "$resolved" "/gpu/lib64/$name"
        fi
    done
}

stage_dir "$SYSTEM/lib64"

# system/lib64/libdl_android.so is a symlink into the runtime APEX; the real
# library that ships on the system partition is the bootstrap copy.
if [ ! -e /gpu/lib64/libdl_android.so ] &&
    [ -f "$SYSTEM/lib64/bootstrap/libdl_android.so" ]; then
    ln -sf "$SYSTEM/lib64/bootstrap/libdl_android.so" /gpu/lib64/libdl_android.so
fi

stage_dir "$VENDOR/lib64"

# libGLES_mali.so is the combined EGL/GLES driver; expose the usual sonames.
for library in libGLESv1_CM.so libGLESv2.so libEGL.so; do
    ln -sf "$VENDOR/lib64/egl/libGLES_mali.so" "/gpu/lib64/$library"
done

# Android 13 keeps ICU in the com.android.i18n APEX, so stock system/lib64 has
# no libandroidicu.so -- and the vendor libxml2 that hwcomposer pulls in needs
# it (plus libicuuc/libicui18n). Recovery's own /system/lib64 has flattened
# copies of all three; copy them in so the aera_mali namespace can resolve
# libxml2's DT_NEEDED. Without this the composer fails to dlopen and AERA
# falls back to minui rendering.
for icu in libandroidicu.so libicuuc.so libicui18n.so; do
    if [ ! -e "/gpu/lib64/$icu" ] && [ -f "/system/lib64/$icu" ]; then
        cp -f "/system/lib64/$icu" "/gpu/lib64/$icu"
        chmod 0644 "/gpu/lib64/$icu"
    fi
done

# hw_get_module() resolves HAL modules under <search path>/hw, and the gralloc1
# shim looks for the MediaTek allocator next to itself. Put the modules where
# both can find them.
for module in hwcomposer.mt6768.so \
              android.hardware.graphics.allocator@4.0-impl-mediatek.so \
              android.hardware.graphics.mapper@4.0-impl-mediatek.so; do
    [ -f "$VENDOR/lib64/hw/$module" ] || continue
    ln -sf "$VENDOR/lib64/hw/$module" "/gpu/lib64/hw/$module"
done

# gralloc.mt6768.so is AERA's shim (built as libaera_gralloc1), embedded in the
# ramdisk at /sbin by the build. Copy it as a real file under /gpu so its
# realpath is inside the permitted namespace paths. The blob-store fallback
# may still supply a shim when an older boot image is running.
rm -f /gpu/lib64/hw/gralloc.mt6768.so
if [ -f "$SHIM" ]; then
    cp -f "$SHIM" /gpu/lib64/hw/gralloc.mt6768.so
elif [ -f "$VENDOR/lib64/hw/gralloc.mt6768.so" ]; then
    cp -f "$VENDOR/lib64/hw/gralloc.mt6768.so" /gpu/lib64/hw/gralloc.mt6768.so
else
    echo "gralloc.mt6768.so shim not found (looked at $SHIM and $VENDOR/lib64/hw)" >&2
    exit 1
fi
chmod 0644 /gpu/lib64/hw/gralloc.mt6768.so
