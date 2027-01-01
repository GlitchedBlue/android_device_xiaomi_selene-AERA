# Handoff / current status

Release of the selene (Xiaomi Redmi 10) port of AERA Recovery (Android 16,
`R1.0`, **Unofficial / Alpha**). Maintainer: **Blu** (`@realblu`;
`AERA_MAINTAINER="Blu"` in `device/xiaomi/selene/vendorsetup.sh`, inside the
selected-device guard).

The long-form bring-up log is in [`docs/HISTORY.md`](docs/HISTORY.md). The AERA
wiki bring-up checklist mapped item by item against this port, with evidence and
open release-test gaps, is in [`docs/BRINGUP.md`](docs/BRINGUP.md).

## Current release

| | |
| --- | --- |
| Build command | CI: `.github/workflows/build-aera.yml` (canonical). Local: `./build-aera-selene.sh` |
| Release tag | `aera-selene-53133729492` — CI success, published `2027-01-01T12:47:08Z` |
| `boot.img` (4.19 default; `boot-4.19.img` in the announcement) | `67,108,864` bytes, sha256 `3ce834276dc7d58a8accb6fd9fcfc75eaaacef3b3d3e6ca2f2135043ce6be5f8` |
| `boot-4.14.img` (stock MIUI only) | `67,108,864` bytes, sha256 `0a49ade6068f90015e4b727f32b263fbfe21bbc9da5eaa280a74fea72f92a45d` |
| Other assets | `AERA-R1.0-Alpha-Unofficial-selene.img` (same as `boot.img`), `AERA-R1.0-Alpha-Unofficial-selene.zip` (`recovery.zip` in the announcement; `56,778,778` bytes, sha256 `625a303ce936496ae82b0d35580b6600f6b30c9fea55226f1f993782e88a40fc`), `gralloc.mt6768.so` (fallback only; `23,440` bytes, sha256 `71ec49ad1f1e110750f6777d8a6f26ea35ae17b0e12f9539ca0db8d6ba6c88cd`) |
| Tested slot | `boot_a` (`/dev/block/mmcblk0p27`); `boot_b` (`mmcblk0p43`) untested |

Release `aera-selene-53133729492` ships the runtime-compression change
(`a5493b4`, 2026-12-30; see *Runtime compression and AnyKernel3 kernels*
below) plus the Mali browser backend (see *Browser Mali integration*). The
`boot.img` (4.19) artifact was flashed and verified on LineageOS 24 with the
live Browser; the `boot-4.14.img` artifact in this release was built but not
re-flashed during this pass (the last 4.14 hardware pass was release
`aera-selene-52770356540`). Earlier releases remain untouched.

Flash **one image** to `boot_a`, matching the ROM lane:

```bash
# LineageOS 24 / 4.19-vendor ROMs:
fastboot flash boot_a boot.img        # 4.19.325
# Stock MIUI 14 only:
fastboot flash boot_a boot-4.14.img   # 4.14.357
```

No rescue partition, blob store or extra script needs to be flashed for the GPU
path. Keep a backup of the stock boot image from the running ROM as rollback.

The two lanes (do not cross them):

- `boot.img` (dieD 4.19.325) is the **LineageOS 24 lane**. Verified on
  clean-flashed LineageOS 24 (Android 17, SDK 37): normal boot, AERA recovery,
  zero-copy GPU, boot HAL, `/data`, WiFi scan, silent audio, release ZIP
  install. **Not supported on stock MIUI 14**: normal MIUI boot fails because
  MIUI's fstab passes `checkpoint_merge`, which 4.19.325 rejects, so vold cannot
  mount `/data` and the boot falls to Rescue Party/recovery; its GPU also falls
  back to CPU readback there. Use `boot-4.14.img` on MIUI 14.
- `boot-4.14.img` (LittleSpammyMailman / `@sabrinum0` 4.14.357, stock MIUI 14
  device tree) is the **stock MIUI 14 lane** only. Verified on stock MIUI 14
  (`V14.0.7.0.TKUMIXM`, Android 13, SDK 33): AERA recovery, `/data` (`dm-8`
  f2fs with `checkpoint_merge`), boot HAL, CPU-readback GPU, WiFi RPC/UI,
  silent audio, normal MIUI boot on initialized data. On LineageOS 24 vendor it
  boots and mounts `/data`, but the GPU fails (`user 11.31, kernel 11.27`); that
  vendor is a 4.19 vendor and out of scope for this lane.

## Browser Mali integration (`24a4b07`, 2026-12-31)

The Browser runs the signed AERA Browser plugin runtime (v1.5.6, musl-based)
unchanged and uses selene's stock Mali GPU driver through an offscreen EGL
bridge instead of software rendering:

- CI checks out `apkreader/android_bootable_recovery` branch `mali-testing`
  and applies this tree's `patches/**` (including patch 0006, which sets
  `WPE_SHELL_MEDIA_DISK_CACHE_PATH=/tmp/cache` in the browser jail
  environment so WebKit's media download buffer has a writable directory).
- `tools/build-mali-bridge.sh` builds apkreader's pinned offscreen libhybris
  EGL bridge for the musl runtime; CI stages it into the recovery ramdisk at
  `/sbin/aera-browser-mali` (also buildable alone through
  `.github/workflows/mali-bridge-test.yml`).
- `device/xiaomi/selene/device.mk` sets the Browser Mali properties
  `ro.aera.browser.mali_libraries=/gpu/browser-lib64`,
  `ro.aera.browser.android_sdk=33` and
  `ro.aera.browser.mali_bridge=/sbin/aera-browser-mali`.
- `selene-gpu-libraries.sh` stages the ROM's graphics closure as real files
  in the flat root-owned directory `/gpu/browser-lib64` (including
  `libGLES_mali.so`, ~39.7 MB) for the jail to bind-mount.
- `patches/bootable/recovery/0006-browser-set-media-disk-cache-path.patch`
  is asserted by CI alongside the bridge files and properties.

`boot.img` (4.19) release `aera-selene-53133729492` hardware verification
(2027-01-01, LineageOS 24):

- `ro.build.date.utc_aera=1798807540`; Mali browser properties present;
  `/gpu/browser-lib64/libGLES_mali.so`, `/sbin/aera-browser-mali`,
  `/dev/mali0`, `/dev/ion` and `/system/bin/aera-browser-jail` present.
- Clean jail active: `/system/bin/aera-browser-jail` sha256
  `fd6143e3ea8419d304db00944f102782c165b6a2e7bb4df621f11a00e7a1f654`.
- Relaunching AERA Browser extracted a fresh runtime directory
  `/tmp/aera-web-*` (clean worker sha256 `192d4c85…`); the Browser UI and
  `https://m.youtube.com/` rendered on screen.
- The web process (`WPEWebProcess`) maps the runtime's
  `android/lib64/libGLES_mali.so`, `usr/lib/mali/libEGL.so.1.0.0` and
  `/dev/mali0`, confirming Mali GPU rendering in the Browser.
- With a real touch on the mobile YouTube page, "Crab Rave" (3:13) played
  and rendered frames to about 1:00, then stopped with YouTube's
  "Something went wrong. Refresh or try again later." message (the ~60 s
  long-form playback limit below). Short clips play; audio remains the
  silent fallback.

Browser limitation (verified both in the live Browser and with a headless
probe): long-form YouTube playback stops after roughly 60 s / ~5--6 MB.
Captured SABR `videoplayback` responses return `STREAM_PROTECTION_STATUS`
status 3 and subsequent requests are ~145-byte rejections while the PO token
(`streamerContext` field 2) rotates on each request. Headed Edge receives a
stable token and plays on; headless Edge (with or without GPU) behaves like
WPE. The runtime has no WebGL context backend (enabling the WebGL setting
still returns no context); disabling MSE or switching to a Safari user agent
did not change the failure. This is not fixed in this release.

## Runtime compression and AnyKernel3 kernels (`a5493b4`, 2026-12-30)

The 64 MiB boot partition could not fit larger AnyKernel3 kernels around the
old 53.77 MB compressed hybrid ramdisk, which left only ~12.3–12.6 MB of kernel
headroom. `device/xiaomi/selene/BoardConfig.mk` now sets
`AERA_USE_EXTREME_COMPRESSION := 1`: the recovery tree's `pack_ramdisk.py` packs
most of the runtime into `aera-runtime.tar.xz` (16,165,292 bytes, 3,128 files)
and early-init unpacks it with static BusyBox (`busybox tar -xJpf
/aera-runtime.tar.xz -C /`); the bootstrap closure (init, recovery, ADB, linker
libraries, BusyBox) stays directly in the outer ramdisk. The outer ramdisk stays
gzip because the stock 4.14 kernel only has `CONFIG_RD_GZIP`, so the xz payload
is unpacked by userspace, not the kernel.

Measured on the published release (`aera-selene-52770356540`) ramdisk:
53,771,036 -> 43,869,695 bytes (-9,901,341 bytes / 9.44 MiB); the local packed
test ramdisk was 43,727,094 bytes (-10,043,942 bytes / 9.58 MiB). Release image
content: 4.19 `boot.img` 56,682,496 bytes (54.06 MiB, 9.94 MiB free, kernel
headroom ~21.75 MiB); 4.14 `boot-4.14.img` 55,369,728 bytes (52.80 MiB,
11.20 MiB free, kernel headroom ~22.03 MiB).

Release `aera-selene-53133729492` hardware verification (2027-01-01):

- `boot.img` (`3ce83427…`, dieD 4.19.325) on LineageOS 24: flashed to
  `boot_a` from the downloaded release asset (rollback backup
  `boot_a-active-old-52770356540.img` sha256 `f9291592…` matched `boot_a`
  before flashing), readback matched, booted AERA recovery;
  `ro.build.date.utc_aera=1798807540`, boot HAL and `/data` up, Mali browser
  properties and `/sbin/aera-browser-mali` present, clean jail hash
  `fd6143e3…`; Browser runtime extraction, Mali-rendered YouTube mobile home
  and touched-YouTube playback to ~1:00 verified (see *Browser Mali
  integration*).
- `boot-4.14.img` (`0a49ade6…`) and the installer ZIP (`625a303c…`) from this
  run were not re-flashed during this pass; they are built from the same tree
  and ramdisk as the verified 4.19 image. Earlier release assets were left
  untouched.

Release `aera-selene-52770356540` hardware verification (2026-12-30):

- `boot.img` (`42279d49…`, dieD 4.19.325) on LineageOS 24: AERA recovery
  booted, `AERA runtime: unpacked successfully in 4190 ms`, `/data` `dm-6`
  f2fs 47 GB, zero-copy GPU, ADB, stock `dtbo_a`; normal LineageOS 24 boot
  worked on the release image.
- Release ZIP `AERA-R1.0-Alpha-Unofficial-selene.zip` (`15fe1d29…`) installed
  on-device with `aera --timeout 300 flash` (`Finished installing AERA!`,
  exit 0), patched `boot_a`/`boot_b` and left `dtbo_a` stock. Patched `boot_a`
  was `aafa4202…` (kernel 12,325,784 after repack, ramdisk 43,727,102,
  recovery_dtbo 278,528, dtb 145,780; 56,483,840 bytes / 53.87 MiB, 10.13 MiB
  free); patched `boot_b` was `836799db…` (kernel 12,374,699, ramdisk
  43,727,102). It booted AERA on dieD with runtime unpacked in 4180 ms,
  zero-copy GPU, `/data` `dm-6` f2fs, ADB. `boot_b` was then restored from the
  pre-test backup `2f4c368e…` and `boot_a` restored to the release `boot.img`.
- `boot-4.14.img` (`0876f8fb…`) on LineageOS 24 vendor (out of lane): AERA
  recovery booted on `4.14.357+17-LittleSpammyMailman-2026.8.30-r #26`,
  runtime unpacked in 2540 ms, `/data` `dm-6` f2fs, ADB; GPU failed with the
  expected DDK mismatch (`user 11.31, kernel 11.27`). The exact CI artifact
  was not re-tested on stock MIUI 14; the packed 4.14 test image below was.
- LittleSpammyMailman 4.19.325 AK3 ZIP (2026.11.05, sha256 `c2eae50c…`, kernel
  only, no `dtbo`) flashed through AERA on the release `boot.img` repacked
  `boot_a` to `96bcb3e2…` (kernel 13,906,430, ramdisk 43,730,504, recovery_dtbo
  278,528, dtb 145,796; 58,066,944 bytes / 55.38 MiB, 8.62 MiB free), left
  `dtbo_a` unchanged (stock `bc5b16db…`). AERA booted on
  `4.19.325-cip136-st20-LittleSpammyMailman-2026.11-l24 #8`, runtime unpacked
  in 4910 ms, zero-copy GPU (`Mali HWC2 GPU ready: Mali-G52 MC2; 2 shared
  buffers without readback`), `/data` `dm-6` f2fs, ADB.

Local packed test images (2026-12-30):

- Packed 4.19 test image `5095c8c8…` (dieD 4.19.325) on LineageOS 24: AERA
  recovery booted, `AERA runtime: unpacked successfully in 4720 ms`, `/data`
  `dm-6` f2fs 47 GB, zero-copy GPU, ADB.
- Packed 4.14 test image `8ee2acb4…` on stock MIUI 14: AERA booted, ADB worked,
  runtime unpacked, storage mounted.
- LittleSpammyMailman AK3 ZIP on the packed 4.19 test image repacked `boot_a`
  to `c65a5626…` (kernel 13,906,430, ramdisk 43,730,223, recovery_dtbo 278,528,
  dtb 145,796; 58,066,944 bytes / 55.38 MiB, 8.62 MiB free), left `dtbo_a`
  unchanged, and booted AERA (runtime unpacked in 3360 ms, zero-copy GPU,
  `/data` `dm-6` f2fs, ADB); normal LineageOS 24 boot also worked.

AnyKernel3 caveat: `write_boot` flashes a `dtbo` file from the ZIP if present.
A package whose `dtbo` does not match the phone's stock `dtbo` can leave the
phone unresponsive; keep the stock `dtbo` image and restore it with `fastboot
flash dtbo_a` (or mtkclient) if needed. Kernel-only packages leave `dtbo_a`
untouched.

## What works (verified on device)

| Area | State | Evidence / note |
| --- | --- | --- |
| Dual boot (one image per lane) | works | hybrid ramdisk boots the ROM normally and AERA on recovery request (`ro.boot.mode=recovery`): LineageOS 24 with `boot.img`; stock MIUI 14 with `boot-4.14.img` on initialized `/data` |
| UI / touch / battery | works | cold boot to UI, touch events, charging; `/data` mounts after unlock |
| Boot-only GPU (`boot.img`, 4.19) | works on LineageOS 24 only | ROM `vendor<slot>`/`system<slot>` loop-mounted ro from `super` at `on post-fs`; zero-copy on LineageOS 24; gralloc1 shim from ramdisk; no `/gpu-rescue` mappings on the normal path. Not supported on stock MIUI 14 (CPU-readback fallback observed there) |
| Boot-only GPU (`boot-4.14.img`, 4.14) | works on stock MIUI 14 only | CPU readback (`Mali HWC2 GPU ready (CPU readback): Mali-G52; 2 scanout buffers, 1080x2400, EGL 1.4`); LOS24 vendor rejected (DDK mismatch) |
| FBE v2 + metadata decryption | works | clean-flashed LineageOS 24 with `boot.img` (`/data` `dm-6` f2fs 47 GB) and stock MIUI 14 with `boot-4.14.img` (`/data` `dm-8` f2fs); PIN-locked stock MIUI during bring-up; keymaster 4.1 / beanpod, gatekeeper, TEE, fscrypt policy 2 |
| Boot-control HAL | works | `libaera_boot_trim` at `/sbin`, preloaded only into `boot-hal-1-2`; VINTF 1.0/1.1/1.2; on LOS24 the staged MTK impl is exposed under `/vendor/lib64/hw` and the `.rc` resolves `/system/lib64` first; running on both lanes |
| Backup / restore / ZIP install | works (bring-up + LOS24 release ZIP) | `boot.emmc.win` 64 MB + `.sha2`; ZIP returns `{"code":0}`; release `AERA-R1.0-Alpha-Unofficial-selene.zip` installed on-device via `aera flash` on LineageOS 24 and booted AERA |
| MTP / exFAT / USB mass storage | works (bring-up) | FunctionFS `ffs.mtp`; kernel `exfat` driver; `exfat-fuse` disabled |
| WiFi | works (scan verified; full release matrix open) | bring-up: `wlan0`, `PONG`, scan, DHCP, ping, DNS, HTTP; 2026-12-29 LineageOS 24 + `boot.img`: `wpa_cli` `PONG`, `DISCONNECTED`, scan APs; stock MIUI 14 + `boot-4.14.img`: AERA WiFi RPC/UI `enabled yes`, `state enabled`, scanned networks (manual `wpa_cli ping` → `Permission denied` on MIUI); fresh-`/data` socket-dir fix verified on both |
| Adaptive UI | expected | logical 1440×3200 rendered to 1080×2400; `AERA_UI_ADAPTIVE_RESOLUTION := true` |
| Browser | **works via Mali GPU; long-form YouTube limited** | release `aera-selene-53133729492` on LineageOS 24 + `boot.img`: fresh runtime on relaunch, clean jail, mobile YouTube home rendered with `WPEWebProcess` mapping `libGLES_mali.so`/`/dev/mali0`; a touched video played to ~1:00 then hit YouTube's server-side ~60 s SABR/PO-token rejection (`STREAM_PROTECTION_STATUS` status 3). Short clips/direct video work; audio is silent fallback; stock MIUI 14 + `boot-4.14.img` lane not Browser-tested |
| Audio | **not implemented** | silent fallback only (`aera-audio-null-bridge`); `aera-audio-bridge` not built; kernel ALSA card `mt6768-mt6358` present but no AERA integration. Optional per AERA wiki |
| Mobile data | **not implemented** | intentional; `AERA_ENABLE_MOBILE_DATA` unset, no `aera-cellular-provider`; WiFi only |

## Boot HAL and /data on newer ROM vendors (`1ab0e9f`)

On LineageOS 24 (Android 17, SDK 37) the stock boot-control HAL could not start
and recovery's main thread hung in
`fscrypt_mount_metadata_encrypted -> cp_needsCheckpoint -> BootControlClient::WaitForService`,
so `/data` never mounted even though metadata decryption worked. Fixes:

- `boot@1.2-service.rc` resolves libraries from `/system/lib64` before
  `/vendor/lib64`; the staged ROM `liblog.so` needs its own SDK 37 `libc++`.
- `selene-gpu-libraries.sh` exposes AERA's
  `android.hardware.boot@1.0-impl-1.2-mtkimpl.so` under `/vendor/lib64/hw` when
  the ROM ships none (HIDL passthrough lookup never scans `/system/lib64/hw`).
- `recovery.fstab` mounts `/metadata` from `md_udc` (the real metadata
  partition) instead of `metadata`.
- The HIDL `getService` wait is bounded to 5 s with `tryGetService` so a
  missing boot HAL cannot wedge the `/data` mount again.
- CI asserts all of the above in the staged root.

Verified on clean-flashed LineageOS 24 with `boot.img` from `52519926371`:
`init.svc.boot-hal-1-2=running`, `/data` decrypted and mounted, AERA Home
rendered, `Mali HWC2 GPU ready: Mali-G52 MC2; 2 shared buffers without readback;
native fence disabled`, ROM SDK 37 `libc++.so` kept (`staged: 1311 libraries`).

## WiFi on fresh `/data` (`6ced88e`)

`wpa_cli`/`wpa_ctrl` clients bind their local control socket under
`/data/vendor/wifi/wpa/sockets`. A freshly formatted `/data` has no such
directory until Android has booted once, so the client failed with `No such file
or directory` even though `wpa_supplicant` was listening on
`/tmp/recovery/sockets/wlan0`. `aera-wlan-up.sh` now waits briefly for `/data`
to be mounted and creates `/data/vendor/wifi/wpa/sockets` and
`/data/misc/wifi/sockets` (`wifi:wifi`, `0770`) before starting
`wpa_supplicant`. On the previous release (`52519926371`) the same clean-flashed
LOS24 `/data` showed the failure; with the dirs created manually, `wpa_cli -p
/tmp/recovery/sockets -i wlan0 ping` returned `PONG`, `status` was
`DISCONNECTED`, `scan` returned `OK` and 13 APs. Release `52547518639` (and
later releases) carries the fix in the ramdisk: on clean-flashed LineageOS 24
with `boot.img` the same PONG/DISCONNECTED/scan check passed, and on stock MIUI
14 with `boot-4.14.img` the dirs were created automatically (`wifi:wifi 0770`)
and `aera wifi status` reported `enabled yes`, `state enabled` and scanned
networks.

On stock MIUI 14, AERA's own WiFi RPC/UI is the verified path: after
`setprop sys.aera.wlan.up 1`, `wpa_supplicant` is running,
`/tmp/recovery/sockets/wlan0` exists and `aera wifi status` lists networks.
Manual `wpa_cli -p /tmp/recovery/sockets -i wlan0 ping` returned `Permission
denied` on MIUI (observed on the MIUI 4.19 run) and `aera wifi scan` printed
empty stdout on MIUI while `aera wifi status` still listed networks; do not use
`wpa_cli` as the MIUI verification command.

Note: `wpa_cli -i wlan0` without `-p` is not the AERA call path; it looks for
`/data/vendor/wifi/wpa/sockets/wlan0`, where an old socket from Android's own
wpa_supplicant can remain and returns `Connection refused`. AERA uses
`/tmp/recovery/sockets`.

## 4.14 lane details (`50c4d9d`, `784280d`, `047fec4`, `f4fa5ec`)

`boot-4.14.img` pairs the same AERA ramdisk with the LittleSpammyMailman
`4.14.357+17-LittleSpammyMailman-2026.8.30-r` kernel and the stock MIUI 14
device tree (no recovery DTBO, stock 4.14 load addresses/cmdline), built by
`tools/build-414-boot.py` and `prebuilt-414/`. `boot.img` is unchanged by that
lane.

- Stock MIUI 14 vendor/system (release `52547518639`, 2026-12-29): kernel
  `4.14.357+17-LittleSpammyMailman-2026.8.30-r` boots, `/data` decrypts/mounts
  (`dm-8` f2fs with `checkpoint_merge`), boot HAL runs, ROM stages 1341 libs
  (`ROM SDK 33, AERA SDK 36`), audio is silent fallback only, WiFi works via
  AERA RPC/UI (`aera wifi status`: `enabled yes`, `state enabled`, scanned
  networks; supplicant running; `/tmp/recovery/sockets/wlan0`), and GPU comes up
  through the CPU readback fallback (`dma-buf import 0 failed: 0x300c ... using
  readback` because the 4.14 kernel rejects dma-buf import). The readback copies
  rows straight into the mmap'd scanout buffer without the extra vertical flip.
  AERA Home rendered (`exp-414-miui-52547518639.png`).
- Normal MIUI 14 boot with `boot-4.14.img`: works on initialized `/data`
  (`aera reboot system` → host enumerated MTP `VID_2717&PID_FF40 | Redmi 10
  2022` at ~80 s, stable past 150 s; USB debugging was off). After erasing
  `userdata` + `md_udc` + `metadata`, the first normal boot fell back to
  recovery (`vold: keystore2 Keystore generateKey returned service specific
  error: -67`, `BootMonitor`) while MIUI created `/data` labels and
  `/metadata/vold/metadata_encryption/{key,key_back}`; the next normal boot
  reached MIUI. Do not run AERA WiFi on a freshly wiped MIUI `/data` before
  MIUI's first normal boot.
- LineageOS 24 vendor/system: kernel boots and `/data` mounts, but the GPU
  fails (`eglInitialize failed`, `uku_open: file /dev/mali0 is not of a
  compatible version (user 11.31, kernel 11.27)`). Do not use this lane on
  LOS24.
- `f4fa5ec` keeps `CLIENT_TARGET` on the 4.19 allocation (ION heap 11, the only
  zero-copy scanout allocation) and retries once without it when allocation
  fails, which is what the 4.14 kernel needs (heap 10 -> readback). 4.19 stays
  zero-copy on LineageOS 24.

## Release `aera-selene-52547518639` verification (2026-12-29)

- **LineageOS 24 + `boot.img` (4.19):** flashed to `boot_a` (sha256
  `4975097f...`); normal Android boot; `fastboot reboot recovery` → AERA;
  kernel `4.19.325-cip136-st20-dieD`, boot HAL running, `/data` `dm-6` f2fs,
  zero-copy GPU, silent audio, WiFi `wpa_cli` PONG + scan, screenshot.
- **Release ZIP on LineageOS 24:** `aera --timeout 180 flash
  /tmp/aera-install.zip` → `Finished installing AERA!`, exit 0, patches
  `boot_a`/`boot_b`; `adb reboot recovery` → AERA with same kernel/GPU.
- **Stock MIUI 14 + `boot-4.14.img` (4.14):** flashed to `boot_a` (sha256
  `ed558f6f...`); AERA recovery, `/data`, boot HAL, CPU-readback GPU, WiFi
  RPC/UI, silent audio, screenshot; normal MIUI boot on initialized data.
- **Not supported / out of lane:** `boot.img` (4.19) on stock MIUI 14 — AERA
  runs, but normal MIUI boot fails: MIUI's fstab passes `checkpoint_merge`,
  which 4.19.325 rejects (`F2FS-fs (dm-36): Unrecognized mount option
  "checkpoint_merge" or missing value`) → vold mount fails →
  `init_user0_failed` → Rescue Party/recovery; its GPU falls back to CPU
  readback (`ion_alloc_fd failed (-19)`, `dma-buf import 0 failed: 0x300c ...
  using readback`). `boot-4.14.img` on LineageOS 24 — GPU DDK mismatch.
- **Known defect:** `aera format-data --confirm` fails while MIUI's `dm-8`
  mapping is active (`make_f2fs ... /dev/block/mmcblk0p53 ... Error: In use by
  the system!`); `aera wipe data` fails and `partition /data unmap` is not a
  valid command. Workaround used for testing: `fastboot erase userdata`,
  `erase md_udc`, `erase metadata`. Not fixed in this release.

## Audio check (2026-12-27, rechecked 2026-12-29)

`/proc/asound/cards` shows `mt6768-mt6358`; `/dev/snd/controlC0` and `pcmC0D*`
exist. `/system/bin` contains only `aera-audio-null-bridge` and
`aera-artillery-audio`; there is no `aera-audio-bridge` or
`aera-audio-bootstrap`. The null bridge logs `AERA audio: using silent fallback`
and defaults the volume file to `30`; artillery exits 0 with no bridge. The
vendor has 32-bit `audio.primary.mt6768.so`, 64-bit `audio.primary.default.so`
and `libtinyalsa.so`, but no AERA mixer/policy integration was built. **No
audible sound is possible; this is AERA's intended silent-fallback state.**

## Maintainer change

`c31517d selene: set AERA_MAINTAINER to Blu` changes `vendorsetup.sh` line 27
from the previous value to `"Blu"`, inside the selected-device guard.
`AERA_MAINTAINER_PATCH_VERSION` is left unset. The value is compiled into the
recovery binary.

## Open release-test gaps

Full detail and evidence pointers in [`docs/BRINGUP.md`](docs/BRINGUP.md).

1. WiFi release matrix: saved-network auto-connect after reboot, manual
   connection, off/on/off/on, disconnect/reconnect, MAC stability across boots,
   Unicode SSIDs and symbol passwords, Android WiFi after recovery. WPA3/SAE
   untested (WPA2-PSK verified).
2. Slot `_b`: untested; keep `_a` as the documented slot.
3. Decryption/settings: locked PIN/pattern, no-passcode, skip/failed unlock,
   early settings persistence and unlock-screen language/theme on the release
   build.
4. fastbootd actual slot/partition state; harmless sideload test; format-data
   on a sacrificial setup (known to fail while MIUI's `dm-8` mapping is active —
   `make_f2fs ... Error: In use by the system!`; not fixed); secondary Android
   user; PC Connection/plugins.
5. Audio: not implemented; needs compatible bridge/bootstrap, vendor audio HAL
   and policy/mixer paths, playback tests and Android audio check after leaving
   recovery.
6. Mobile data: not implemented; needs a cellular provider and tested modem
   stack.
7. Custom-ROM `super` layouts other than stock MIUI 14 and LineageOS 24 untested
   for the boot-only GPU parser.
8. Stale inline comments in `recovery/root/init.recovery.mt6768.rc` and
   `gralloc1_compat/Android.bp` still describe the old blob-store path;
   functional scripts and docs are authoritative.
9. Browser: verified on LineageOS 24 + `boot.img` (Mali GPU, fresh runtime,
   YouTube home, touched playback to ~1:00). Not yet Browser-tested on stock
   MIUI 14 + `boot-4.14.img`; long-form YouTube stops at ~60 s from YouTube's
   server-side SABR/PO-token rejection (not fixed); audio remains silent
   fallback.
10. Runtime-compression release: `boot-4.14.img` CI artifact was booted on
    hardware only with LineageOS 24 vendor (expected GPU DDK mismatch); the
    exact CI artifact has not been re-tested on stock MIUI 14 (the packed 4.14
    test image from the same fix was).
11. Release `aera-selene-53133729492`: `boot.img` was flashed and verified on
    LineageOS 24; the release's `boot-4.14.img` and installer ZIP were not
    re-flashed on hardware in this pass.

## Rollback and rescue state

- Stock boot image from MIUI 14 `V14.0.7.0.TKUMIXM`, md5
  `65275652ea012c5b04f85207c4d23627`.
- Known-good dual-boot rollback `AERA-selene-dualboot-dieD419.img`, sha256
  `9BFE2A9C27424BEEEF7D21D52BCFF0416AFA49101E3F0AE21C859F626C04B467`.
- Release `aera-selene-53133729492` assets: `boot.img` `3ce83427…`,
  `boot-4.14.img` `0a49ade6…`, installer ZIP `625a303c…`,
  `AERA-R1.0-Alpha-Unofficial-selene.img` (same as `boot.img`),
  `gralloc.mt6768.so` `71ec49ad…`.
- Release `aera-selene-52770356540` assets: `boot.img` `42279d49…`,
  `boot-4.14.img` `0876f8fb…`, installer ZIP `15fe1d29…`.
- Packed-ramdisk test images (2026-12-30): 4.19 `5095c8c8…` (dieD + packed
  ramdisk) and 4.14 `8ee2acb4…`; AnyKernel3-repacked 4.19 `c65a5626…`
  (LittleSpammyMailman 4.19.325 + packed ramdisk on the test image) and
  `96bcb3e2…` (on the release `boot.img`); ZIP-installed patch test
  `aafa4202…` (`boot_a`) and `836799db…` (`boot_b`), with pre-test `boot_b`
  backup `2f4c368e…`.
- Stock `dtbo` for slot `_a` (stock MIUI/LOS24): file sha256 `12ebe310…`,
  padded 8 MiB partition sha256 `bc5b16db…`.
- Current phone state (2027-01-01): in AERA recovery on LineageOS 24,
  `boot_a` = release `boot.img` `3ce83427…`, `boot_b` = `2f4c368e…`,
  `dtbo_a` = stock `bc5b16db…`, `/data` `dm-6` f2fs, zero-copy GPU, clean
  `/system/bin/aera-browser-jail` (`fd6143e3…`), Browser active on a fresh
  `/tmp/aera-web-*` runtime; diagnostic runtime and probe files removed.
- Rescue blob store present at `/gpu-rescue/aera-gpu` (not needed for the
  boot-only path); raw backup in the local temp workspace
  `known-good/rescue_blobstore.img`.
- Device serial `55ec505f0603`; adb at `C:\platform-tools\adb.exe`, fastboot at
  `C:\platform-tools\fastboot.exe`.
- `fastboot reboot recovery` works on this bootloader (earlier docs wrongly
  said it did not); it also sets the MTK RTC recovery flag, so the BCB `misc`
  write (`boot-recovery` + `fastboot reboot`) is the quiet way to enter AERA
  during testing. AERA clears the BCB on boot.

## Documentation map

| Page | Contents |
| --- | --- |
| [`README.md`](README.md) | Overview, verified status, GPU/WiFi/audio evidence, flash and build quickstart |
| [`docs/FLASHING.md`](docs/FLASHING.md) | Flashing both lanes, dual-boot explanation, rollback, troubleshooting |
| [`docs/BUILDING.md`](docs/BUILDING.md) | Host setup, local build with shim staging, CI/release behavior, maintainer location |
| [`docs/BRINGUP.md`](docs/BRINGUP.md) | Wiki bring-up checklist vs selene, evidence and release-test gaps |
| [`docs/PORTING-NOTES.md`](docs/PORTING-NOTES.md) | Current flag/export mapping and hardware details |
| [`docs/ANY-KERNEL.md`](docs/ANY-KERNEL.md) | Repacking onto other kernels, requirements and verified combinations |
| [`docs/KERNEL-4.14.md`](docs/KERNEL-4.14.md) | Why stock 4.14 lacks WiFi/GPU and what the 4.14 lane does |
| [`docs/HISTORY.md`](docs/HISTORY.md) | Archived long-form bring-up log |
