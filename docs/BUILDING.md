# Building AERA Recovery for selene

The **canonical build** is the GitHub Actions workflow in
[`.github/workflows/build-aera.yml`](../.github/workflows/build-aera.yml),
which builds on a public `ubuntu-24.04` runner and publishes the tested release
artifacts. Local builds are supported for bring-up and kernel experiments; they
need the same stream-consuming Android 16 source tree.

## Host requirements

AERA is a full Android 16 source build. It **cannot** be compiled on Windows
natively.

| Item | Minimum | Recommended |
| --- | --- | --- |
| OS | Ubuntu 22.04 | Ubuntu 24.04 |
| CPU | 8 cores | 16+ cores |
| RAM | 16 GB | 32 GB |
| Disk | 300 GB free (SSD) | 400 GB |
| Swap | 16 GB | 32 GB |

Windows users: use **WSL2 with Ubuntu 22.04/24.04** and keep the source on the
Linux filesystem (`~/android/...`), not under `/mnt/c`, or the build will be
extremely slow.

### Install the build packages (Ubuntu)

```bash
sudo apt update
sudo apt install -y git curl python3 repo openjdk-17-jdk \
  bc bison build-essential ccache flex g++-multilib gcc-multilib \
  gnupg gperf imagemagick lib32ncurses5-dev lib32readline-dev \
  lib32z1-dev libelf-dev liblz4-tool libncurses5 libncurses5-dev \
  libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop pngcrush \
  rsync schedtool squashfs-tools xsltproc zip zlib1g-dev
```

## 1. Sync the AERA manifest

```bash
mkdir -p ~/android/AERA_16.0
cd ~/android/AERA_16.0
repo init -u https://github.com/AERA-Recovery/android_manifest.git -b aera-16.0
repo sync -c --force-sync --no-clone-bundle --no-tags -j$(nproc)
```

The first sync is large (tens of GB).

## 2. Install this device tree

Copy `device/xiaomi/selene` into the checkout:

```bash
mkdir -p device/xiaomi
rsync -a --delete /path/to/aera-selene/device/xiaomi/selene/ device/xiaomi/selene/
```

If the tree lives in its own git repo, use `local_manifests/selene.xml` instead
(replace `YOUR_GITHUB_USER`).

## 3. Build

The AERA wiki's build rules apply: set `AERA_BUILD_DEVICE` in the calling shell
**before** sourcing `envsetup.sh` so another device tree cannot leak exports,
and use a fresh shell for the build. `twrp_selene` is the inherited product
name; the UI is AERA.

The convenience script performs the sync, device-tree copy, kernel assembly,
shim staging and build:

```bash
./build-aera-selene.sh
```

Or manually in a fresh shell:

```bash
export AERA_BUILD_DEVICE=selene
source build/envsetup.sh
lunch twrp_selene-bp2a-eng

# The prebuilt kernels ship split; join each once and check its size/digest.
device/xiaomi/selene/prebuilt/assemble-kernel.sh
device/xiaomi/selene/prebuilt-414/assemble-kernel.sh

# Build and stage both shims into recovery/root/sbin before packing boot.img.
# CI does this before the main build; without them the boot HAL and boot-only
# GPU path are incomplete.
m libaera_boot_trim libaera_gralloc1
SHIM=$(find out/target/product/selene -name libaera_boot_trim.so -print -quit)
[ -n "$SHIM" ] || SHIM=$(find out/soong/.intermediates -name libaera_boot_trim.so -print -quit)
mkdir -p device/xiaomi/selene/recovery/root/sbin
cp -f "$SHIM" device/xiaomi/selene/recovery/root/sbin/libaera_boot_trim.so

for candidate in $(find out/target/product/selene out/soong/.intermediates -name libaera_gralloc1.so 2>/dev/null); do
  if readelf -hW "$candidate" | grep -q AArch64; then
    cp -f "$candidate" device/xiaomi/selene/recovery/root/sbin/gralloc.mt6768.so
    break
  fi
done

mka adbd bootimage -j$(nproc --all)
```

`AERA_BUILD_DEVICE=selene` must be exported before `source build/envsetup.sh`.
`vendorsetup.sh` then exports the release environment, including
`AERA_MAINTAINER="Blu"`, `AERA_BUILD_STATUS=Unofficial`,
`AERA_BUILD_TYPE=Alpha`, `AERA_ENABLE_WLAN` (from `aera_selene.mk`), and the
early-settings paths.

### Output

```
out/target/product/selene/boot.img
out/target/product/selene/AERA-R1.0-Alpha-Unofficial-selene.img
out/target/product/selene/AERA-R1.0-Alpha-Unofficial-selene.zip
```

Because selene is **recovery-as-boot**, `boot.img` is the recovery image. It is
a dual-boot image: normal boot runs the installed ROM, recovery boot runs AERA.

The release `boot.img` is padded to 64 MiB (67,108,864 bytes). The internal
content is close to the partition limit; see `docs/FLASHING.md`.

### Building the 4.14 lane (`boot-4.14.img`)

`boot.img` from the Soong build above always carries the dieD 4.19.325 kernel.
The separate 4.14 lane repacks the **same AERA ramdisk** onto the
LittleSpammyMailman 4.14.357 kernel and stock MIUI 14 device tree, and CI builds
it after `bootimage`:

```bash
python3 tools/build-414-boot.py \
  --aera out/target/product/selene/boot.img \
  --out out/target/product/selene/boot-4.14.img
```

`build-414-boot.py` reads `prebuilt-414/Image.gz`, `prebuilt-414/dtb.img` and
the stock MIUI 14 device-tree/load-address settings, and pads to 67,108,864
bytes. It does not modify `boot.img`. The 4.14 asset is for **stock MIUI 14
only**; on LineageOS 24 (a 4.19 vendor) the GPU fails on the DDK version check.
The 4.19 `boot.img` is for LineageOS 24 / 4.19 vendors only and is not supported
on stock MIUI 14 (normal boot fails on `checkpoint_merge`). See
`docs/KERNEL-4.14.md` and `docs/ANY-KERNEL.md`.

## 4. Rebuild

```bash
export AERA_BUILD_DEVICE=selene
source build/envsetup.sh
lunch twrp_selene-bp2a-eng
mka adbd bootimage -j$(nproc --all)
```

Use `mka clean` (or delete `out/target/product/selene`) after changing
`BoardConfig.mk` or the prebuilts. If a `recovery/root` overlay file changes
and the ramdisk still looks stale, clean the recovery intermediates as well;
incremental output is not proof that obsolete files disappeared.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| `Unable to find product twrp_selene` | Device tree is not at `device/xiaomi/selene`, or `AndroidProducts.mk` was not picked up. Re-run `source build/envsetup.sh` in a fresh shell with `AERA_BUILD_DEVICE=selene`. |
| Missing `Image.gz` / `dtb.img` | The `prebuilt/` folder is empty. Re-copy the tree, or run `prebuilt/assemble-kernel.sh` to join the tracked `Image.gz.00`/`.01` parts. For the 4.14 lane run `prebuilt-414/assemble-kernel.sh` too. |
| `BOARD_KERNEL_SEPARATED_DTBO` errors | Ensure `prebuilt/dtbo.img` exists and `BOARD_PREBUILT_DTBOIMAGE` points at it. |
| Boot HAL fails with missing `android::base::Trim` | `libaera_boot_trim.so` was not staged into `recovery/root/sbin`; build `libaera_boot_trim` and copy it as shown above. |
| No GPU / software renderer on a local build | `gralloc.mt6768.so` (`libaera_gralloc1`) was not staged into `recovery/root/sbin` before packing `boot.img`; rebuild after staging it. |
| Out of memory / `ninja` killed | Lower `-j` (e.g. `-j4`) and add swap. |
| `repo: command not found` | Install the `repo` launcher (see the AOSP docs) or `apt install repo`. |

## CI: building on GitHub Actions

`.github/workflows/build-aera.yml` compiles AERA directly on a GitHub-hosted
runner and publishes a **release** tagged `aera-selene-<run id>` plus a
workflow artifact named `AERA-selene-<run id>`. Crave.io shut down in November
2026, so Actions is the path the AERA device ports use.

Two things make it fit on a stock runner:

1. **`ubuntu-24.04`, not 22.04.** The 24.04 public image has a **145 GB** root
   disk. On 22.04 the runner was much smaller, and
   `easimon/maximize-build-space` only pooled it to **84 GB** — it cost space.
2. **The repository must be public.** A private repo gets a 2 vCPU / 8 GB
   runner and Soong is OOM-killed about 48 minutes in. Public gets 4 vCPU / 16 GB
   and unlimited Actions minutes.

`rokibhasansagar/slimhub_actions` deletes the preinstalled SDKs, CLR, Haskell
and CodeQL, and `pierotofy/set-swap-space` adds 30 GB of swap so `-j$(nproc)` on
4 cores survives Soong's peak RSS in 16 GB of RAM. The workflow also sets
`GOGC=40`, `GOMEMLIMIT=11GiB`, `GOMAXPROCS=2`, and wires ccache through the
`CC_WRAPPER` environment variable (Soong ignores `USE_CCACHE`). It restores a
`.repo` source cache and saves ccache on every run so a retry is much faster.

### Running

Actions → *Build AERA Recovery (selene)* → **Run workflow**, or push to
`aera-16.0` with a change under `device/**`, `patches/**`, or the workflow.
A scheduled gate continues the chain when HEAD has no green build.

The job runs the equivalent of:

```bash
repo init --depth=1 -u https://github.com/AERA-Recovery/android_manifest.git -b aera-16.0
repo sync -c --no-clone-bundle --no-tags --prune -j4
# install device/xiaomi/selene, prebuilt kernel assembly (4.19 + 4.14)
rm -rf .repo            # reclaims ~18 GB before the build
export AERA_BUILD_DEVICE=selene   # must come BEFORE envsetup is sourced
source build/envsetup.sh
lunch twrp_selene-bp2a-eng
m libaera_boot_trim libaera_gralloc1   # staged into recovery/root/sbin
build/soong/soong_ui.bash --make-mode adbd bootimage libaera_gralloc1
# after bootimage: build boot-4.14.img from the same ramdisk
python3 tools/build-414-boot.py --aera out/target/product/selene/boot.img \
    --out out/target/product/selene/boot-4.14.img
```

Expect roughly **1.5–2.5 hours** per attempt depending on cache warmth. The sync
is retried three times with a 45-minute cap, a heartbeat, watchdog scripts and a
free-space guard. The build step checks the artefact: both shims are in the
staged recovery root, the gralloc shim exports `HMI`, the boot HAL `.rc`
preloads `/sbin/libaera_boot_trim.so`, the GPU patch markers are present in the
built binary, the boot HAL/data and WiFi socket-dir fixes are present in the
staged root, and the VINTF manifest carries `@1.2`. The release step has
`fail_on_unmatched_files: true`, so a build that produces nothing fails loudly
instead of publishing an empty release.

### Release contents

A successful CI run publishes:

| Asset | Purpose |
| --- | --- |
| `boot.img` | 4.19 AERA / dual-boot image for LineageOS 24 / 4.19 vendors only (not stock MIUI 14) |
| `boot-4.14.img` | 4.14 lane (LittleSpammyMailman 4.14.357) — stock MIUI 14 only |
| `AERA-R1.0-Alpha-Unofficial-selene.img` | Same image as `boot.img` under the product name |
| `AERA-R1.0-Alpha-Unofficial-selene.zip` | AERA installer ZIP |
| `gralloc.mt6768.so` | gralloc1 shim for the rescue-blob-store fallback |

### Changing the maintainer and docs-only commits

`AERA_MAINTAINER` lives in `device/xiaomi/selene/vendorsetup.sh` **inside the
selected-device guard** (`if [ "$1" = "$FDEVICE" ] || [ "$AERA_BUILD_DEVICE" = "$FDEVICE" ]`).
It is currently `Blu`. Changing it (or any `device/**` file) triggers a new CI
build because the value is compiled into the recovery binary.

Documentation-only commits (for example README/HANDOFF changes) add `[skip ci]`
to the commit subject so they do not launch an image build. A build commit must
**not** carry `[skip ci]`.

### Tuning

| Knob | Where | Why |
| --- | --- | --- |
| `runs-on` | workflow | `ubuntu-24.04` gives a 145 GB disk; 22.04 does not |
| `swap-size-gb` | workflow | 30 GB is what makes `-j$(nproc)` survive Soong on 16 GB |
| `GOMEMLIMIT` | workflow `Build` step | 11 GiB is safe on 16 GB; the working set is ~30 GB so swap carries it |
| `target` input | workflow dispatch | `bootimage` (default, selene is recovery-as-boot), `recoveryimage`, `vendorboot` |

### Any-kernel builds

The release ships two kernels: dieD 4.19.325 (`boot.img`, LineageOS 24 lane) and
LittleSpammyMailman 4.14.357 (`boot-4.14.img`, stock MIUI 14 lane only). To pair the
AERA ramdisk with another selene kernel, see [`ANY-KERNEL.md`](ANY-KERNEL.md)
and [`KERNEL-4.14.md`](KERNEL-4.14.md).
