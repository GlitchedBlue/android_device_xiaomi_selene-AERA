# Flashing AERA on the Redmi 10 (selene)

> **Read this first.** selene stores recovery in the **boot** partition. Each
> release carries one boot image per verified ROM lane:
>
> - **`boot.img`** (listed as `boot-4.19.img` in the community announcement) —
>   the **LineageOS 24 lane**, with the dieD **4.19.325** kernel. Use it on
>   **LineageOS 24 (Android 17)** or another 4.19-vendor ROM.
>   Do **not** use it on stock MIUI 14: normal boot fails because MIUI's fstab
>   passes `checkpoint_merge`, which 4.19.325 rejects, and the GPU also falls
>   back to CPU readback there. One flash covers AERA, the installed ROM
>   dual-boot and the boot-only GPU stack. No rescue partition, blob store or
>   extra script needs to be flashed.
> - **`boot-4.14.img`** — the **stock MIUI 14 lane** (LittleSpammyMailman
>   4.14.357 kernel + stock MIUI 14 device tree), for **stock MIUI 14 only**.
>   Do **not** flash it on LineageOS 24: that is a 4.19 vendor; `/data` mounts,
>   but the GPU fails on the DDK version check (`user 11.31, kernel 11.27`).
>
> Both are **dual-boot images**: the phone still boots the installed ROM
> normally and only starts AERA when the bootloader asks for recovery. Normal
> boot is verified on LineageOS 24 with `boot.img` and on stock MIUI 14 with
> `boot-4.14.img` (initialized data; after a fresh MIUI data wipe the first
> boot may return to recovery while MIUI creates its encryption metadata — boot
> again). Keep a backup of your current stock boot image anyway; it is the one
> thing that always gets you out of a bad flash.
>
> Current release:
> [`aera-selene-53133729492`](https://github.com/GlitchedBlue/android_device_xiaomi_selene-AERA/releases/tag/aera-selene-53133729492)
> — `boot.img` 67,108,864 bytes, sha256 `3ce834276dc7d58a8accb6fd9fcfc75eaaacef3b3d3e6ca2f2135043ce6be5f8`;
> `boot-4.14.img` 67,108,864 bytes, sha256 `0a49ade6068f90015e4b727f32b263fbfe21bbc9da5eaa280a74fea72f92a45d`;
> `AERA-R1.0-Alpha-Unofficial-selene.zip` 56,778,778 bytes, sha256 `625a303ce936496ae82b0d35580b6600f6b30c9fea55226f1f993782e88a40fc`.

## Before you start

1. **Unlock the bootloader** (Mi Unlock). An unlocked bootloader is required.
2. **Back up the boot image from the ROM you are actually running.** The stock
   boot image is a valid rollback.
   ```bash
   adb shell su -c 'dd if=/dev/block/by-name/boot_a of=/sdcard/stock-boot.img'
   adb pull /sdcard/stock-boot.img
   ```
   If ADB root is not available on your ROM, extract `boot.img` from the matching
   fastboot firmware package. Keep the file somewhere besides the phone.
3. Install platform-tools (`adb`, `fastboot`) and confirm the device is visible:
   ```bash
   adb devices
   adb reboot bootloader
   fastboot devices
   ```
4. Know the current slot:
   ```bash
   fastboot getvar current-slot
   ```
   The tested configuration is current slot `_a`. Slot `_b` is **untested**;
   do not assume `boot_b` behaves the same.

## Flash

Download the image for the ROM's kernel lane:

- **`boot.img`** — 4.19 image. For clean-flashed LineageOS 24 (Android 17,
  SDK 37) and other 4.19-vendor ROMs only.
- **`boot-4.14.img`** — 4.14 image. For stock MIUI 14 only.

Flash it to `boot_a`:

```bash
# LineageOS 24 / 4.19-vendor ROM:
fastboot flash boot_a boot.img
# stock MIUI 14:
fastboot flash boot_a boot-4.14.img
```

The release also carries `AERA-R1.0-Alpha-Unofficial-selene.img`, which is the
same image as `boot.img` under the product name, and the installer ZIP
`AERA-R1.0-Alpha-Unofficial-selene.zip`. The community announcement lists the
4.19 image as `boot-4.19.img` (release asset `boot.img`) and the ZIP as
`recovery.zip` (release asset `AERA-R1.0-Alpha-Unofficial-selene.zip`).

If `current-slot` is not `_a`, the phone will boot the other slot, not this
image. The verified path is slot `_a`; switching slots or flashing `boot_b` is
outside what this release has tested.

AVB is not enforced on this unlocked stock bootloader (`verifiedbootstate=orange`,
`veritymode=disabled`), so no vbmeta re-sign is needed. If a particular device
refuses to boot with verification enabled, the stock vbmeta from the matching
firmware can be flashed with verification disabled:

```bash
fastboot --disable-verity --disable-verification flash vbmeta vbmeta.img
```

## Boot into Android

Nothing special. Power on, or let the flash reboot it, and the installed ROM
comes up: LineageOS 24 with `boot.img`, stock MIUI 14 with `boot-4.14.img`.
Both images are drop-in replacements for the matching ROM's boot image.

On stock MIUI 14 with freshly wiped data, the first normal boot with
`boot-4.14.img` may stop in recovery (`BootMonitor`) after a `keystore2
generateKey ... -67` error while MIUI creates its encryption metadata. Boot the
system again and it completes. Let MIUI finish one normal boot before using
AERA WiFi on fresh data. Do not use `boot.img` (4.19) on stock MIUI 14: normal
boot fails because MIUI's `fstab.mt6768` passes `checkpoint_merge`, which
4.19.325 rejects (`F2FS-fs ... Unrecognized mount option "checkpoint_merge"`),
so `/data` cannot be mounted and the boot falls to Rescue Party/recovery.

## Boot into recovery

Because recovery is in `boot`, the bootloader has to be told to ask for it:

- From Android: `adb reboot recovery`
- From fastboot: `fastboot reboot recovery` (works on this bootloader)
- From fastboot: `fastboot reboot`, then hold **Volume Up** while booting
- Power off, then hold **Volume Up + Power** until the AERA splash appears

The device reports `ro.boot.mode=recovery` when this works. Booting normally
afterwards is just a reboot — AERA does not replace or uninstall anything in
the ROM.

## What the boot images contain

- **AERA recovery** as the primary ramdisk.
- **The installed system's first stage** under `/first_stage_ramdisk` (the
  system fstab and `e2fsck`), so normal boot hands over to the ROM's own init.
- **The boot-only GPU path.** At `on post-fs`, `selene-gpu-launch.sh` resolves
  `vendor<slot>` and `system<slot>` from the LP metadata at the head of `super`,
  loop-mounts them read-only at `/gpu/stock-vendor` and `/gpu/stock-system`, and
  stages the ROM's own libraries into `/gpu/lib64`. The gralloc1 shim is embedded
  in the ramdisk (`/sbin/gralloc.mt6768.so`, built as `libaera_gralloc1`).
- **The lane kernel and device tree.** `boot.img` uses the dieD 4.19.325 kernel
  with its matching DTBO/DTB. `boot-4.14.img` uses the LittleSpammyMailman
  4.14.357 kernel with the stock MIUI 14 DTB, stock 4.14 load addresses and no
  recovery DTBO.

No rescue-partition blob store is needed for the GPU. The rescue partition is
only a fallback if `super` parsing/mounting fails. The GPU path expects the
ROM's `vendor` and `system` images inside `super`; clean-flashed LineageOS 24
with `boot.img` (4.19) and stock MIUI 14 with `boot-4.14.img` (4.14) are
verified, other layouts are untested. If the ROM lacks the expected Mali
libraries AERA falls back to software rendering.

GPU per lane: `boot.img` (4.19) on LineageOS 24 is the only zero-copy lane
(`Mali HWC2 GPU ready: Mali-G52 MC2; 2 shared buffers without readback; native
fence disabled`). Stock MIUI 14 with `boot-4.14.img` (4.14) uses the
CPU-readback fallback below. Using `boot.img` on stock MIUI 14 is unsupported
(normal boot fails on `checkpoint_merge`; GPU falls back to CPU readback).

On a newer vendor (LineageOS 24, SDK 37), staging keeps the ROM's `libc++.so`
(AERA's SDK 36 copy is older), exposes AERA's boot-control HAL under
`/vendor/lib64/hw` when the ROM lacks it, resolves `/system/lib64` before
`/vendor/lib64` in the boot HAL `.rc`, and mounts `/metadata` from `md_udc`.

`device/xiaomi/selene/gralloc1_compat/` is the source of the shim;
`selene-gpu-libraries.sh` does the library staging. See the README for the
device evidence.

## GPU on the 4.14 lane

`boot-4.14.img` on stock MIUI 14 uses the CPU-readback fallback: `eglInitialize`
works (EGL 1.4), the 4.14 kernel rejects dma-buf import, AERA renders to an
offscreen FBO, reads back the pixels and copies the rows into the mmap'd scanout
buffer (`Mali HWC2 GPU ready (CPU readback): Mali-G52; 2 scanout buffers,
1080x2400, EGL 1.4`). It is slower than the 4.19 zero-copy path but fully
functional on stock MIUI. On LineageOS 24 the 4.14 lane's GPU fails
(`uku_open ... user 11.31, kernel 11.27`) because that vendor ships the r32p1
userspace; use `boot.img` there.

## How the two live in one image

`boot_a` holds the lane kernel plus a hybrid ramdisk: AERA's recovery ramdisk at
the root, and the system's `/first_stage_ramdisk` alongside it. This handoff is
the same in both images, but the kernel must match the ROM's vendor lane
(`boot.img` 4.19 for LineageOS 24; `boot-4.14.img` 4.14 for stock MIUI 14).

- **Normal boot.** init bind-mounts the system's `/first_stage_ramdisk` over `/`
  before first stage, so the system's own init and fstab run and the ROM comes
  up. AERA's files are still there, just not the ones first stage reads.
  Verified on LineageOS 24 with `boot.img` and on stock MIUI 14 with
  `boot-4.14.img` (initialized data; first boot after a fresh MIUI wipe may
  need a second boot).
- **Recovery boot.** The mode check in init sends it to AERA, which uses the
  recovery ramdisk at the root as usual. Verified on both lanes.

The first-stage fstab is the system's, not AERA's. AERA's recovery fstab uses
`avb=vbmeta_system` with `avb_keys=/avb/q-g` and lists only ext4; the system's
lists erofs then ext4 with no AVB, which is what first-stage `fs_mgr` needs to
mount both HyperOS (erofs) and MIUI (ext4) systems.

## Restore a rollback image

Use the stock boot image you saved before flashing:

```bash
fastboot flash boot_a stock-boot.img
```

Or flash the `boot.img` from the ROM you are running. Do this if the phone will
not boot at all, or when returning to a plain stock boot image. A known-good
dual-boot rollback from this project is `AERA-selene-dualboot-dieD419.img`
(`boot_a`), but the stock image is the clean rollback.

## Known limitations

- **No audible sound.** The release ships only AERA's silent fallback bridge
  (`aera-audio-null-bridge`); audio is optional per the AERA wiki and not
  implemented for selene. `aera-audio-bridge` is not built.
- **Slot `_b` is untested.** The boot script handles the suffix in code, but
  only `_a` was booted on hardware.
- **Mobile data is not available.** WiFi is the only network path.
- **Browser: Mali rendering works; long-form YouTube stops after ~60 s.**
  On LineageOS 24 + `boot.img` (release `aera-selene-53133729492`) the Browser
  renders on the Mali GPU and touched YouTube playback runs to ~1:00 before
  YouTube stops it with "Something went wrong" (server-side SABR/PO-token
  rejection; see `README.md` *Known limitations*). Short clips and direct
  `<video>` work; audio is the silent fallback; the stock MIUI 14 lane has not
  been Browser-tested.
- **WiFi release tests still open:** saved-network auto-connect after reboot,
  manual join, off/on/off/on, disconnect/reconnect, MAC stability,
  Unicode/symbol credentials and Android WiFi after recovery are not yet
  re-tested on this build. On LineageOS 24 + `boot.img`, `wpa_cli` PONG/scan
  work. On stock MIUI 14 + `boot-4.14.img`, use the AERA WiFi RPC/UI (`aera
  wifi status`); manual `wpa_cli ping` returned `Permission denied` on MIUI.
  WPA2-PSK is the verified mode; WPA3 is untested.
- **Lane mismatch is unsupported.** `boot-4.14.img` is stock-MIUI-14-only and
  is not for LineageOS 24 or any 4.19 vendor. `boot.img` (4.19) is for
  LineageOS 24 / 4.19 vendors and is not supported on stock MIUI 14 (normal
  boot fails on `checkpoint_merge`).
- **`format-data` fails on MIUI-encrypted `/data`.** `aera format-data
  --confirm` ends with `make_f2fs ... /dev/block/mmcblk0p53 ... Error: In use
  by the system!` while MIUI's `dm-8` mapping is active; `aera wipe data` fails
  and `partition /data unmap` is not a valid command. Not fixed in this
  release.
- **Fresh MIUI `/data` needs a normal boot first.** Let MIUI complete one
  normal boot before using AERA WiFi on freshly wiped data; the first boot may
  land back in recovery (`BootMonitor`), the next boot succeeds.
- **`/sdcard` may be empty before user unlock** on an encrypted device; this is
  expected, AERA uses `/data/recovery` for early settings.
- **Other custom ROM `super` layouts are untested** for the boot-only GPU
  parser.

## Troubleshooting

| Symptom | Likely cause |
| --- | --- |
| Black screen, no ADB | Kernel/DTB mismatch, or ramdisk too large for the 64 MiB boot partition |
| Boots Android when you wanted recovery | The bootloader did not ask for recovery; use `adb reboot recovery`, `fastboot reboot recovery`, or hold Volume Up |
| Boots AERA on a normal boot | The hybrid ramdisk lost its `first_stage_ramdisk`, so first stage never handed over to the system — or the wrong lane image is flashed (e.g. `boot.img` 4.19 on stock MIUI 14: `/data` fails on `checkpoint_merge` and falls to recovery) |
| Stuck at splash | Missing HAL libs; capture `recovery.log` and `logcat` |
| Software rendering / no `Mali HWC2 GPU ready` | `super` metadata/mount failure or missing ROM GPU libraries; check `/tmp/aera-gpu-boot.log`. On LineageOS 24 with `boot-4.14.img`, flash `boot.img` (4.19) instead |
| `/data` will not mount on LineageOS 24 | Use the current release (boot-control HAL and `md_udc` fixes); see `docs/PORTING-NOTES.md` and `docs/BRINGUP.md` |
| MIUI normal boot fails / returns to AERA with `checkpoint_merge` | You flashed `boot.img` (4.19) on stock MIUI 14; flash `boot-4.14.img` |
| First MIUI boot after a data wipe returns to recovery | MIUI is creating its encryption metadata (`BootMonitor`); boot the system again |
| WiFi `No such file or directory` on fresh `/data` | Use the current release: `aera-wlan-up.sh` creates the `wpa_ctrl` socket directories |
| WiFi `wpa_cli` says `Permission denied` on MIUI | Expected on MIUI; use AERA's WiFi UI / `aera wifi status` RPC instead |
| `format-data` fails with `Error: In use by the system!` | Known defect on MIUI-encrypted `/data` (active `dm-8`); not fixed in this release |
| No sound in AERA | Expected: only the silent fallback bridge is built |
| Fastboot rejects the image | AVB/verification still enabled; flash the stock `vbmeta.img` with verification disabled |
| AnyKernel3 aborts with `New image larger than target partition` | The kernel plus the old uncompressed ramdisk does not fit 64 MiB; use a build from `a5493b4` onward or repack with `tools/repack-aera.py` |
| Phone hangs after flashing an AnyKernel3 ZIP | The ZIP probably wrote its own `dtbo`; restore the stock `dtbo` with `fastboot flash dtbo_a stock-dtbo.img` (or mtkclient) and use a kernel-only package |
| Flash wrote the wrong slot | Check `fastboot getvar current-slot`; only `boot_a` is tested |

### Image size, runtime compression and AnyKernel3 kernels

Builds from `a5493b4` pack the recovery runtime into `aera-runtime.tar.xz`
(`AERA_USE_EXTREME_COMPRESSION := 1`) and unpack it from early-init with the
static BusyBox (`tar -xJpf /aera-runtime.tar.xz -C /`). The outer ramdisk stays
gzip because the stock 4.14 kernel only has `CONFIG_RD_GZIP`, so the xz payload
is unpacked by userspace, not the kernel.

The published release ramdisk shrank from 53,771,036 to 43,869,695 bytes
(-9,901,341 bytes / 9.44 MiB); the local packed test ramdisk was 43,727,094
bytes (-10,043,942 bytes / 9.58 MiB). Image content in release
`aera-selene-52770356540` is:

| Image | Content | Free in 64 MiB `boot` | Max raw kernel |
| --- | --- | --- | --- |
| `boot.img` (4.19) | 56,682,496 bytes (54.06 MiB) | 9.94 MiB | ~21.75 MiB |
| `boot-4.14.img` (4.14) | 55,369,728 bytes (52.80 MiB) | 11.20 MiB | ~22.03 MiB |

The released files are padded to 67,108,864 bytes. Adding large files to
`recovery/root` still grows the outer ramdisk; check the output size before
flashing a locally built image.

AnyKernel3 repacks work with the packed ramdisk: the tested LittleSpammyMailman
4.19.325 AK3 ZIP repacked the release `boot_a` to 58,066,944 bytes (55.38 MiB,
8.62 MiB free) and left `dtbo_a` untouched. Unpacking adds about 2.5–4.9 s to
recovery early boot (`AERA runtime: unpacked successfully in ... ms`).

AnyKernel3's `write_boot` also flashes a `dtbo` file from the ZIP if present.
That overwrites `dtbo_a`; a `dtbo` that does not match your phone's stock
`dtbo` can leave the phone unresponsive. Prefer a kernel-only package (no
`dtbo`), or keep the stock `dtbo` image from the matching ROM and restore it
with `fastboot flash dtbo_a stock-dtbo.img` (or mtkclient) if the phone does
not boot.

## Release evidence

Current status, verification notes and open release-test gaps are in
[`../HANDOFF.md`](../HANDOFF.md) and [`BRINGUP.md`](BRINGUP.md).
