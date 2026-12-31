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
# ld-android.so and libdl_android.so are copied in afterwards for the vendor
# libraries whose DT_NEEDED names them. libc++.so is chosen by API level: see
# the comment at that step below.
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

# The recovery image's own bionic pieces have to win over the ROM's ld-android
# and libdl_android. The stock Android 13 ld-android.so and libdl_android.so are
# bootstrap copies that only exist to load the runtime APEX; inside the driver
# namespace they resolve __loader_* symbols to traps. stage_dir linked the ROM's
# copies into /gpu/lib64, so replace both with real copies of the running AERA
# libraries. rm -f first so cp never follows a link into the read-only ROM
# mount.
#
# libc++.so is the one exception that depends on the ROM's API level:
#
#   * An older ROM (MIUI 14 / Android 13, SDK 33) ships a libc++ that is older
#     than the one AERA's own HALs were built against, so AERA's libc++ must
#     win, exactly like ld-android/libdl_android above.
#   * A newer ROM (LineageOS 24 / Android 17, SDK 37) ships libraries that use
#     symbols AERA's Android 16 libc++ does not export -- e.g. liblog.so needs
#     _ZNSt3__113__hash_memoryEPKvm. Overwriting the ROM's libc++ with AERA's
#     makes every vendor binary in the driver namespace fail to link, and the
#     Mali backend reports only "EGL driver loading failed". Keep the ROM's
#     libc++.so when its SDK is greater than AERA's.
#
# When the ROM's libc++ is kept, /gpu/lib64/libc++.so stays the symlink
# stage_dir made, resolving under /gpu/stock-vendor or /gpu/stock-system, both
# of which are listed in ro.aera.gpu.mali_permitted_paths.
for lib in ld-android.so libdl_android.so; do
    if [ -f "/system/lib64/$lib" ]; then
        rm -f "/gpu/lib64/$lib"
        cp -f "/system/lib64/$lib" "/gpu/lib64/$lib"
        chmod 0644 "/gpu/lib64/$lib"
    fi
done

aera_sdk=$(getprop ro.build.version.sdk 2>/dev/null | tr -cd '0-9') || true
rom_sdk=
for prop in "$SYSTEM/build.prop" "$VENDOR/build.prop"; do
    [ -f "$prop" ] || continue
    rom_sdk=$(sed -n \
        -e 's/^ro\.build\.version\.sdk=\([0-9][0-9]*\).*/\1/p' \
        -e 's/^ro\.vendor\.build\.version\.sdk=\([0-9][0-9]*\).*/\1/p' \
        "$prop" 2>/dev/null | tr -d '\r' | head -n 1) || true
    [ -n "$rom_sdk" ] && break
done

use_rom_libcxx=0
if [ -n "$rom_sdk" ] && [ -n "$aera_sdk" ]; then
    case "$rom_sdk$aera_sdk" in
        *[!0-9]*)
            ;;
        *)
            if [ "$rom_sdk" -gt "$aera_sdk" ] && [ -e "/gpu/lib64/libc++.so" ]; then
                use_rom_libcxx=1
            fi
            ;;
    esac
fi

if [ "$use_rom_libcxx" = 1 ]; then
    echo "libc++: ROM SDK $rom_sdk > AERA SDK $aera_sdk, keeping the ROM's libc++.so"
elif [ -f "/system/lib64/libc++.so" ]; then
    rm -f "/gpu/lib64/libc++.so"
    cp -f "/system/lib64/libc++.so" "/gpu/lib64/libc++.so"
    chmod 0644 "/gpu/lib64/libc++.so"
    echo "libc++: ROM SDK ${rom_sdk:-unknown}, AERA SDK ${aera_sdk:-unknown}, using AERA's libc++.so"
fi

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

# The boot-control HAL service is a vendor binary (built with
# __ANDROID_VNDK__), so HIDL's passthrough lookup only scans /odm/lib64/hw,
# /vendor/lib64/hw and the VNDK-SP hw directory -- never /system/lib64/hw.
# LineageOS 24 no longer ships MTK's boot impl in its vendor partition,
# while AERA's copy lives at /system/lib64/hw. Expose it under
# /vendor/lib64/hw when the ROM has none, so boot-hal-1-2 can register and
# BootControlClient stops waiting. On MIUI the ROM's own copy is already
# exposed above and is left untouched.
boot_impl=android.hardware.boot@1.0-impl-1.2-mtkimpl.so
if [ ! -e "/vendor/lib64/hw/$boot_impl" ] && [ ! -L "/vendor/lib64/hw/$boot_impl" ] \
        && [ -f "/system/lib64/hw/$boot_impl" ]; then
    mkdir -p /vendor/lib64/hw
    ln -sf "/system/lib64/hw/$boot_impl" "/vendor/lib64/hw/$boot_impl"
fi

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

# ---------------------------------------------------------------------------
# Browser Mali library directory
# ---------------------------------------------------------------------------
# The browser jail validates /gpu/browser-lib64 strictly: every parent and the
# directory itself must be root-owned and not group/other writable, and every
# entry must be a regular root-owned file with no group/other write permission.
# Symlinks (including the absolute symlinks in ROM vendor lib64) and
# subdirectories are rejected, so stage the full DT_NEEDED closure as flat real
# copies. The closure is computed from the mounted ROM rather than hard-coded so
# both the LineageOS 24 and stock MIUI 14 vendor stacks are handled.
resolve_browser_library() {
    entry=$1
    n=0
    while [ "$n" -lt 8 ]; do
        if [ -f "$entry" ] && [ ! -L "$entry" ]; then
            echo "$entry"
            return 0
        fi
        [ -L "$entry" ] || return 1
        target=$(readlink "$entry" 2>/dev/null)
        case "$target" in
            /vendor/*) entry="$VENDOR/${target#/vendor/}" ;;
            /system/*) entry="$SYSTEM/${target#/system/}" ;;
            /*) return 1 ;;
            *) entry="$(dirname "$entry")/$target" ;;
        esac
        n=$((n + 1))
    done
    return 1
}

find_browser_library() {
    want=$1
    case "$want" in
        libc.so|libm.so|libdl.so|libdl_android.so)
            p=""
            if p=$(resolve_browser_library "$SYSTEM/lib64/bootstrap/$want"); then
                echo "$p"
                return 0
            fi
            ;;
        ld-android.so|libc++.so)
            p=""
            if p=$(resolve_browser_library "$SYSTEM/lib64/$want"); then
                echo "$p"
                return 0
            fi
            ;;
    esac
    for dir in "$VENDOR/lib64" "$VENDOR/lib64/egl" "$VENDOR/lib64/hw" \
               "$VENDOR/lib64/mt6768" "$SYSTEM/lib64" "$SYSTEM/lib64/hw" \
               "$SYSTEM/lib64/bootstrap"; do
        if p=$(resolve_browser_library "$dir/$want"); then
            echo "$p"
            return 0
        fi
    done
    return 1
}

browser_dir=/gpu/browser-lib64
rm -rf "$browser_dir"
mkdir -p "$browser_dir"
chmod 0755 "$browser_dir"

browser_seen=/tmp/aera-browser-lib-seen.$$
: > "$browser_seen"
browser_missing=0
if browser_mali=$(resolve_browser_library "$VENDOR/lib64/egl/libGLES_mali.so"); then
    printf '%s\n' libGLES_mali.so >> "$browser_seen"
    cp -f "$browser_mali" "$browser_dir/libGLES_mali.so"
    chmod 0644 "$browser_dir/libGLES_mali.so"
    browser_total=$(wc -l < "$browser_seen")
    browser_i=1
    while [ "$browser_i" -le "$browser_total" ]; do
        browser_name=$(sed -n "${browser_i}p" "$browser_seen")
        browser_file="$browser_dir/$browser_name"
        browser_deps=$(readelf -d "$browser_file" 2>/dev/null |
            sed -n 's/.*Shared library: \[\(.*\)\].*/\1/p')
        for browser_dep in $browser_deps; do
            case "$browser_dep" in
                */*|..|.)
                    echo "browser Mali dependency with unsafe name: $browser_dep (needed by $browser_name)" >&2
                    browser_missing=1
                    continue
                    ;;
            esac
            if grep -qxF "$browser_dep" "$browser_seen"; then
                continue
            fi
            if browser_src=$(find_browser_library "$browser_dep"); then
                printf '%s\n' "$browser_dep" >> "$browser_seen"
                cp -f "$browser_src" "$browser_dir/$browser_dep"
                chmod 0644 "$browser_dir/$browser_dep"
            else
                echo "browser Mali library missing: $browser_dep (needed by $browser_name)" >&2
                browser_missing=1
            fi
        done
        browser_total=$(wc -l < "$browser_seen")
        browser_i=$((browser_i + 1))
    done
else
    echo "browser Mali driver not found: $VENDOR/lib64/egl/libGLES_mali.so" >&2
    browser_missing=1
fi
cp -f "$browser_seen" /tmp/aera-browser-lib-list.txt 2>/dev/null || true
echo "browser libs: $(ls "$browser_dir" 2>/dev/null | wc -l) in $browser_dir"
rm -f "$browser_seen"
[ "$browser_missing" = 0 ]
