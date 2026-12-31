#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Build apkreader's offscreen Mali EGL bridge (libhybris) for the AERA browser.
#
#   tools/build-mali-bridge.sh OUT [WORK]
#
# OUT receives the staged runtime at OUT/runtime/usr/lib/mali plus provenance.
# WORK is a scratch directory (defaults to a fresh mktemp directory). The
# bridge sources and both dependency checkouts are pinned. Requires git, make,
# autoreconf/automake/libtool, pkg-config, curl, python3 and clang/lld/llvm.
set -euo pipefail

OUT_ARG="${1:?usage: build-mali-bridge.sh OUT [WORK]}"
mkdir -p "$OUT_ARG"
OUT="$(cd "$OUT_ARG" && pwd)"
WORK="${2:-$(mktemp -d)}"
mkdir -p "$WORK"
WORK="$(cd "$WORK" && pwd)"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

BROWSER_REPO="apkreader/browser"
BROWSER_SHA="f53da2b59581e6b3de6b76e4b0bfb1f5c6cc133f"
HYBRIS_REPO="https://github.com/eclipse-oniro4openharmony/libhybris.git"
HYBRIS_SHA="488510b2745bb3afccbea83709cc1966681d34bb"
HEADERS_REPO="https://github.com/Halium/android-headers.git"
HEADERS_SHA="00543b4ff3f56a9f96be336df276365aef46f8a2"
ALPINE_VERSION="v3.22"
ALPINE_ARCH="aarch64"
ALPINE_PACKAGES="musl musl-dev linux-headers libgcc gcc libstdc++ libstdc++-dev"

rm -rf "$OUT/runtime" "$OUT/build" "$OUT/toolchain" "$OUT/provenance.json"

echo "== fetching pinned sources =="
HYBRIS_SRC="$WORK/libhybris"
HEADERS_SRC="$WORK/android-headers"
BROWSER_SRC="$WORK/browser/source/hybris"
rm -rf "$HYBRIS_SRC" "$HEADERS_SRC" "$WORK/browser"
mkdir -p "$WORK/browser/source"

checkout_pinned() {
    local repo="$1" sha="$2" dir="$3"
    mkdir -p "$dir"
    git -C "$dir" init -q
    git -C "$dir" remote add origin "$repo"
    git -C "$dir" fetch --quiet --depth=1 origin "$sha"
    git -C "$dir" checkout --quiet --detach FETCH_HEAD
    local actual
    actual="$(git -C "$dir" rev-parse HEAD)"
    if [ "$actual" != "$sha" ]; then
        echo "ERROR: $dir is at $actual, expected $sha" >&2
        exit 1
    fi
}

checkout_pinned "$HYBRIS_REPO" "$HYBRIS_SHA" "$HYBRIS_SRC"
checkout_pinned "$HEADERS_REPO" "$HEADERS_SHA" "$HEADERS_SRC"

python3 "$SCRIPT_DIR/fetch-github-dir.py" \
    "$BROWSER_REPO" "$BROWSER_SHA" source/hybris "$BROWSER_SRC"

echo "== applying libhybris patches =="
MUSL_PATCH="$BROWSER_SRC/libhybris-musl.patch"
HOOKS_PATCH="$SCRIPT_DIR/libhybris-hooks.patch"
RELR_PATCH="$SCRIPT_DIR/libhybris-relr.patch"
READBACK_PATCH="$SCRIPT_DIR/libhybris-readback.patch"
for patch in "$MUSL_PATCH" "$HOOKS_PATCH" "$RELR_PATCH" "$READBACK_PATCH"; do
    test -f "$patch" || { echo "ERROR: missing $patch" >&2; exit 1; }
done

# build.py also applies the musl patch when it is not yet present; apply it
# here first so the bionic libc compatibility hooks can build on top of it.
if git -C "$HYBRIS_SRC" apply --check "$MUSL_PATCH"; then
    git -C "$HYBRIS_SRC" apply "$MUSL_PATCH"
elif ! git -C "$HYBRIS_SRC" apply --reverse --check "$MUSL_PATCH"; then
    echo "ERROR: libhybris-musl.patch does not apply cleanly" >&2
    exit 1
fi

# Bionic libc imports from Android libraries must not execute bionic TLS code
# under musl; map the safe ones to musl and provide shims for the rest.
git -C "$HYBRIS_SRC" apply --check "$HOOKS_PATCH"
git -C "$HYBRIS_SRC" apply "$HOOKS_PATCH"

# Android 16/17 system and vendor libraries compact R_*_RELATIVE
# relocations into DT_RELR/DT_ANDROID_RELR. The pinned libhybris predates
# RELR and otherwise leaves pointers (including DT_INIT_ARRAY entries in
# libc++.so) unrelocated, so add support before building the bridge.
git -C "$HYBRIS_SRC" apply --check "$RELR_PATCH"
git -C "$HYBRIS_SRC" apply "$RELR_PATCH"

# WebKit's WPE SHM render target reads its RGBA8 framebuffer back as
# GL_BGRA/GL_UNSIGNED_BYTE, which is a slow conversion in Mali. Request the
# driver's preferred native RGBA format and swap red/blue with NEON when the
# pixel pack state is compatible.
git -C "$HYBRIS_SRC" apply --check "$READBACK_PATCH"
git -C "$HYBRIS_SRC" apply "$READBACK_PATCH"

echo "== building ARM64 Alpine musl sysroot ($ALPINE_VERSION) =="
SYSROOT="$WORK/sysroot"
APKS="$WORK/apks"
rm -rf "$SYSROOT" "$APKS"
mkdir -p "$SYSROOT" "$APKS"
python3 - "$SYSROOT" "$APKS" "$ALPINE_VERSION" "$ALPINE_ARCH" "$ALPINE_PACKAGES" <<'PY'
import io
import os
import re
import sys
import tarfile
import urllib.request
import zlib

sysroot, apks, version, arch, package_list = sys.argv[1:6]
base = "https://dl-cdn.alpinelinux.org/alpine/%s/main/%s/" % (version, arch)
index_data = urllib.request.urlopen(base + "APKINDEX.tar.gz", timeout=60).read()
with tarfile.open(fileobj=io.BytesIO(index_data), mode="r:gz") as archive:
    index = archive.extractfile("APKINDEX").read().decode()

entries = {}
for match in re.finditer(r"(?:^|\n)P:(\S+)\n(.*?)(?:\n\n|\Z)", index, re.S):
    name, body = match.group(1), match.group(2)

    def field(key):
        found = re.search(r"(?:^|\n)%s:(\S+)" % key, body)
        return found.group(1) if found else None

    entries[name] = (field("V"), field("S"))

for package in package_list.split():
    if package not in entries:
        raise SystemExit("package missing from Alpine index: " + package)
    pkg_version, pkg_size = entries[package]
    filename = "%s-%s.apk" % (package, pkg_version)
    data = urllib.request.urlopen(base + filename, timeout=120).read()
    if pkg_size is not None and len(data) != int(pkg_size):
        raise SystemExit("%s: expected %s bytes, got %d" % (filename, pkg_size, len(data)))
    with open(os.path.join(apks, filename), "wb") as handle:
        handle.write(data)
    print("downloaded %s (%d bytes)" % (filename, len(data)))

    # Alpine packages are concatenated gzip streams: signature, control, data.
    rest = data
    member_index = 0
    while rest:
        decompressor = zlib.decompressobj(16 + zlib.MAX_WBITS)
        raw = decompressor.decompress(rest) + decompressor.flush()
        rest = decompressor.unused_data
        if member_index == 2:
            with tarfile.open(fileobj=io.BytesIO(raw), mode="r:") as payload:
                for member in payload:
                    name = member.name
                    if package == "gcc" and not (
                        member.isdir() or name.startswith("usr/lib/gcc/")
                    ):
                        continue
                    if name.startswith("/") or ".." in name.split("/"):
                        raise SystemExit("unsafe path in %s: %s" % (filename, name))
                    payload.extract(member, sysroot)
        member_index += 1
    if member_index < 3:
        raise SystemExit("%s: expected three gzip members, got %d" % (filename, member_index))

required = [
    "lib/ld-musl-aarch64.so.1",
    "usr/lib/libc.so",
    "usr/include/stdio.h",
    "usr/include/c++",
]
for path in required:
    if not os.path.exists(os.path.join(sysroot, path)):
        raise SystemExit("sysroot is missing " + path)
gcc_dir = os.path.join(sysroot, "usr/lib/gcc/aarch64-alpine-linux-musl")
found = []
for root, dirs, files in os.walk(gcc_dir):
    for filename in files:
        if filename in ("crtbegin.o", "crtend.o", "libgcc.a"):
            found.append(os.path.join(root, filename))
missing = {"crtbegin.o", "crtend.o", "libgcc.a"} - {os.path.basename(p) for p in found}
if missing:
    raise SystemExit("GCC runtime missing: " + ", ".join(sorted(missing)))
print("sysroot ready:", len(found), "GCC runtime files")
PY

# Alpine's libgcc ships only the versioned shared library; clang still passes
# -lgcc_s to the linker, so provide the usual development symlink.
if [ ! -e "$SYSROOT/usr/lib/libgcc_s.so.1" ]; then
    echo "ERROR: sysroot libgcc_s.so.1 missing" >&2
    exit 1
fi
ln -sf libgcc_s.so.1 "$SYSROOT/usr/lib/libgcc_s.so"

echo "== locating host LLVM tools =="
LLVM_BIN="$WORK/llvm-bin"
rm -rf "$LLVM_BIN"
mkdir -p "$LLVM_BIN"
for tool in clang clang++ ld.lld llvm-ar llvm-nm llvm-ranlib llvm-strip llvm-objdump llvm-readelf; do
    found=""
    if command -v "$tool" >/dev/null 2>&1; then
        found="$(command -v "$tool")"
    else
        for dir in /usr/lib/llvm-*/bin /usr/lib/llvm-*/bin; do
            if [ -x "$dir/$tool" ]; then
                found="$dir/$tool"
                break
            fi
        done
    fi
    if [ -z "$found" ]; then
        echo "ERROR: host LLVM tool not found: $tool" >&2
        exit 1
    fi
    ln -s "$(readlink -f "$found")" "$LLVM_BIN/$tool"
done
export PATH="$LLVM_BIN:$PATH"

echo "== building offscreen Mali EGL bridge =="
if ! python3 "$BROWSER_SRC/build.py" \
    --source "$HYBRIS_SRC" \
    --android-headers "$HEADERS_SRC" \
    --sysroot "$SYSROOT" \
    --llvm-bin "$LLVM_BIN" \
    "$OUT"; then
    if [ -f "$OUT/build/config.log" ]; then
        echo "--- config.log error context ---"
        grep -n -B 8 -A 40 -E "error:|cannot find|failed|No such file|not found" "$OUT/build/config.log" | head -n 140 || true
        echo "--- cc wrapper ---"
        cat "$OUT/toolchain/cc" || true
        echo "--- config.log head ---"
        head -n 80 "$OUT/build/config.log"
    fi
    exit 1
fi

echo "== verifying staged bridge =="
python3 - "$OUT/runtime/usr/lib/mali" <<'PY'
import os
import subprocess
import sys

root = os.path.realpath(sys.argv[1])
required = [
    "libhybris/libeglplatform_offscreen.z.so",
    "libhybris/linker/libo.z.so",
]
total = 0
files = 0
for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
    for name in sorted(filenames):
        path = os.path.join(dirpath, name)
        rel = os.path.relpath(path, root)
        if os.path.islink(path):
            target = os.readlink(path)
            resolved = os.path.realpath(os.path.join(dirpath, target))
            if os.path.isabs(target) or not (resolved == root or resolved.startswith(root + os.sep)):
                raise SystemExit("bridge symlink escapes runtime: %s -> %s" % (rel, target))
            continue
        files += 1
        total += os.path.getsize(path)
        header = open(path, "rb").read(20)
        if header[:4] != b"\x7fELF":
            raise SystemExit("non-ELF file in bridge runtime: " + rel)
        if header[4] != 2 or header[5] != 1 or int.from_bytes(header[18:20], "little") != 183:
            raise SystemExit("not a little-endian AArch64 ELF: " + rel)
for rel in required:
    if not os.path.isfile(os.path.join(root, rel)):
        raise SystemExit("bridge runtime is missing " + rel)
linker = open(os.path.join(root, "libhybris/linker/libo.z.so"), "rb").read()
if b"RELR bitmap without a preceding address" not in linker:
    raise SystemExit("libhybris linker is missing the RELR relocation patch")
glesv2 = open(os.path.join(root, "libGLESv2.so"), "rb").read()
if b"aera-readback" not in glesv2:
    raise SystemExit("libGLESv2 is missing the native RGBA readback optimization")
common = open(os.path.join(root, "libhybris-common.so"), "rb").read()
for symbol in (
    b"__fwrite_chk",
    b"__cmsg_nxthdr",
    b"__system_property_read_callback",
    b"__cxa_thread_atexit_impl",
    b"__register_atfork",
    b"sem_timedwait",
    b"sigaction",
):
    if symbol not in common:
        raise SystemExit("libhybris-common is missing the musl bionic shim for " +
                         symbol.decode())
print("bridge runtime: %d ELF files, %.1f KiB" % (files, total / 1024.0))
needed = set()
for dirpath, dirnames, filenames in os.walk(root):
    for name in filenames:
        path = os.path.join(dirpath, name)
        if os.path.islink(path):
            continue
        out = subprocess.run(["llvm-readelf", "-d", path], capture_output=True, text=True).stdout
        for line in out.splitlines():
            if "(NEEDED)" in line:
                needed.add(line.split("[", 1)[1].split("]", 1)[0])
print("bridge NEEDED libraries:", ", ".join(sorted(needed)) or "(none)")
for path in sorted(os.listdir(os.path.join(root, "libhybris"))):
    print("  libhybris/" + path)
for path in sorted(os.listdir(os.path.join(root, "libhybris/linker"))):
    print("  libhybris/linker/" + path)
PY
echo "Mali bridge staged at $OUT/runtime/usr/lib/mali"
