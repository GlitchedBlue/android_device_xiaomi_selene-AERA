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
# so the vendor EGL driver and HALs resolve their own matching Android 12/13
# dependencies instead of AERA's Android 16 ones. libc/libm/libdl/libdl_android
# are deliberately not linked from the ROM: the driver namespace is linked to
# the recovery process for those, and the driver must use the running linker's
# copies or its malloc/file state would diverge from AERA's. The recovery's
# ld-android.so, libdl_android.so and libc++.so are copied in afterwards for
# the vendor libraries whose DT_NEEDED names them.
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
stage_dir "$VENDOR/lib64"

# The recovery image's own bionic pieces have to win over the ROM's. The stock
# Android 13 ld-android.so and libdl_android.so are bootstrap copies that only
# exist to load the runtime APEX; inside the driver namespace they resolve
# __loader_* symbols to traps. The stock libc++.so in turn is older than the
# libc++ the recovery's own HALs were built against. stage_dir linked the ROM's
# ld-android.so and libc++.so into /gpu/lib64, so replace all three with real
# copies of the running AERA libraries. rm -f first so cp never follows a
# link into the read-only ROM mount.
for lib in ld-android.so libdl_android.so libc++.so; do
    if [ -f "/system/lib64/$lib" ]; then
        rm -f "/gpu/lib64/$lib"
        cp -f "/system/lib64/$lib" "/gpu/lib64/$lib"
        chmod 0644 "/gpu/lib64/$lib"
    fi
done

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
        rm -f "/gpu/lib64/$icu"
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

# Vendor code resolves some dependencies by absolute path: hw_get_module()
# looks for HAL modules under /vendor/lib64/hw, and a few MTK libraries dlopen
# their siblings under /vendor/lib64. Recovery's /vendor is the ramdisk tree,
# so mirror the staged libraries there as symlinks. Recovery's ld.config only
# searches /system/lib64 for its own binaries, so these never shadow AERA's
# libraries; inside the Mali namespace the realpath of every link still
# resolves under /gpu. Existing ramdisk files are left alone.
expose_libraries() {
    src=$1
    dst=$2
    [ -d "$src" ] || return 0
    # A symlinked destination would resolve into the read-only ROM mount.
    if [ -L "$dst" ]; then rm -f "$dst"; fi
    mkdir -p "$dst"
    for library in "$src"/*.so; do
        [ -e "$library" ] || [ -L "$library" ] || continue
        name=${library##*/}
        if [ ! -e "$dst/$name" ] && [ ! -L "$dst/$name" ]; then
            ln -s "$library" "$dst/$name"
        fi
    done
}
expose_libraries /gpu/lib64 /vendor/lib64
expose_libraries "$VENDOR/lib64/hw" /vendor/lib64/hw
expose_libraries "$VENDOR/lib" /vendor/lib
expose_libraries "$VENDOR/lib/hw" /vendor/lib/hw

# The generic @4.0-impl.so names are what hw_get_module()-style lookups use for
# the graphics allocator and mapper; the MediaTek implementations are the
# -mediatek.so files.
for module in allocator mapper; do
    impl="$VENDOR/lib64/hw/android.hardware.graphics.$module@4.0-impl-mediatek.so"
    alias="/vendor/lib64/hw/android.hardware.graphics.$module@4.0-impl.so"
    if [ -f "$impl" ] && [ ! -e "$alias" ] && [ ! -L "$alias" ]; then
        ln -s "$impl" "$alias"
    fi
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
