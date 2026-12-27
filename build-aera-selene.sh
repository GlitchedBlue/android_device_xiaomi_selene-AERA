#!/usr/bin/env bash
#
# Build AERA Recovery for the Xiaomi Redmi 10 (selene).
#
# Requirements (Linux only):
#   - Ubuntu 22.04 / 24.04 (or a compatible distribution)
#   - 16 GB RAM minimum, 32 GB recommended
#   - 300 GB free disk space on an SSD
#   - repo, git, curl, OpenJDK 17, and the standard AOSP build packages
#
# Usage:
#   ./build-aera-selene.sh              # sync + build
#   AERA_SRC=~/android/AERA_16.0 ./build-aera-selene.sh
#   JOBS=8 ./build-aera-selene.sh
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="${AERA_SRC:-$HOME/android/AERA_16.0}"
MANIFEST="https://github.com/AERA-Recovery/android_manifest.git"
BRANCH="aera-16.0"
JOBS="${JOBS:-$(nproc --all 2>/dev/null || echo 4)}"
DEVICE="selene"

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Sanity checks
# ---------------------------------------------------------------------------
[ "$(uname -s)" = "Linux" ] || die "AERA must be built on Linux. Use WSL2/Ubuntu, a Linux box, or a Linux CI runner."
command -v repo >/dev/null 2>&1 || die "'repo' is not installed. See https://source.android.com/setup/develop#installing-repo"
command -v git  >/dev/null 2>&1 || die "'git' is not installed."

if [ -d "$SRC" ]; then
    free_gb=$(df -Pk "$SRC" | awk 'NR==2 {printf "%d", $4/1024/1024}')
else
    free_gb=$(df -Pk "$(dirname "$SRC")" | awk 'NR==2 {printf "%d", $4/1024/1024}')
fi
[ "${free_gb:-0}" -ge 250 ] || die "Only ${free_gb} GB free. AERA needs roughly 300 GB."

mem_gb=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo)
[ "${mem_gb:-0}" -ge 15 ] || log "WARNING: ${mem_gb} GB RAM detected; 16 GB minimum, 32 GB recommended."

# ---------------------------------------------------------------------------
# Sync the AERA manifest
# ---------------------------------------------------------------------------
mkdir -p "$SRC"
cd "$SRC"

if [ ! -d .repo ]; then
    log "Initialising AERA manifest in $SRC"
    repo init -u "$MANIFEST" -b "$BRANCH"
fi

log "Syncing AERA source (this takes a while on the first run)"
repo sync -c --force-sync --no-clone-bundle --no-tags -j"$JOBS"

# ---------------------------------------------------------------------------
# Install the device tree
# ---------------------------------------------------------------------------
log "Installing device/xiaomi/$DEVICE"
mkdir -p "device/xiaomi"
if command -v rsync >/dev/null 2>&1; then
    rsync -a --delete "$SCRIPT_DIR/device/xiaomi/$DEVICE/" "device/xiaomi/$DEVICE/"
else
    rm -rf "device/xiaomi/$DEVICE"
    cp -a "$SCRIPT_DIR/device/xiaomi/$DEVICE" "device/xiaomi/$DEVICE"
fi

# ---------------------------------------------------------------------------
# Assemble the kernel prebuilt
# ---------------------------------------------------------------------------
# The 12.4 MB Image.gz is over the GitHub blob size limit, so the tree stores
# it split as Image.gz.00 + .01. Join it here; the script checks the size and
# md5, which turns a truncated part into an immediate failure instead of a
# kernel that builds and does not boot.
log "Assembling the kernel prebuilt"
"device/xiaomi/$DEVICE/prebuilt/assemble-kernel.sh"

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
log "Building twrp_$DEVICE-bp2a-eng"
set +u
# shellcheck disable=SC1091
source build/envsetup.sh
lunch "twrp_${DEVICE}-bp2a-eng"

# Build and stage the two shims into recovery/root/sbin before packing
# boot.img. CI does the same: without them the boot-control HAL has no
# android::base::Trim and the boot-only GPU path has no gralloc1 module.
log "Building and staging shims"
m libaera_boot_trim libaera_gralloc1

SHIM=$(find "out/target/product/$DEVICE" -name libaera_boot_trim.so -print -quit 2>/dev/null)
[ -n "$SHIM" ] || SHIM=$(find out/soong/.intermediates -name libaera_boot_trim.so -print -quit 2>/dev/null)
[ -n "$SHIM" ] || die "libaera_boot_trim.so was not produced"
mkdir -p "device/xiaomi/$DEVICE/recovery/root/sbin"
cp -f "$SHIM" "device/xiaomi/$DEVICE/recovery/root/sbin/libaera_boot_trim.so"

GRALLOC_SHIM=""
while IFS= read -r candidate; do
    if readelf -hW "$candidate" 2>/dev/null | grep -q 'AArch64'; then
        GRALLOC_SHIM="$candidate"
        break
    fi
done < <(find "out/target/product/$DEVICE" out/soong/.intermediates \
    -name libaera_gralloc1.so 2>/dev/null)
[ -n "$GRALLOC_SHIM" ] || die "64-bit libaera_gralloc1.so was not produced"
cp -f "$GRALLOC_SHIM" "device/xiaomi/$DEVICE/recovery/root/sbin/gralloc.mt6768.so"

set -u

# selene is recovery-as-boot, so the recovery image is boot.img.
mka adbd bootimage -j"$JOBS"

# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------
OUT_DIR="out/target/product/$DEVICE"
log "Build finished. Artifacts in $OUT_DIR:"
ls -lh "$OUT_DIR"/AERA-*.img "$OUT_DIR"/boot.img 2>/dev/null || true
echo
echo "Flash the AERA boot image with:"
echo "  fastboot flash boot $OUT_DIR/boot.img"
echo "It is a dual-boot image: the ROM boots normally, 'adb reboot recovery'"
echo "starts AERA. Read docs/FLASHING.md before flashing."
