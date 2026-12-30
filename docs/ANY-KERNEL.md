# Running AERA on any kernel

AERA's recovery is a userspace. It talks to the kernel through standard
interfaces -- block devices, FUSE, FunctionFS, netlink, framebuffer -- so the
same ramdisk boots on 4.14 and 4.19 kernels, on a stock Xiaomi kernel or a
custom one. This is the "any kernel" path: keep the kernel you want, replace the
ramdisk.

`tools/repack-aera.py` does that. The release ships two prebuilt lanes so most
users do not need to repack at all:

- `boot.img` — AERA ramdisk + dieD 4.19.325 kernel (LineageOS 24 / 4.19
  vendors only),
- `boot-4.14.img` — AERA ramdisk + LittleSpammyMailman 4.14.357 kernel (stock
  MIUI 14 only).

## What the kernel actually has to provide

Four things matter. With the shipped dieD 4.19.325 kernel all four are present
and the release works on **LineageOS 24** (Android 17, SDK 37); it is not
supported on stock MIUI 14, whose fstab passes `checkpoint_merge` that 4.19.325
rejects, and whose GPU falls back to CPU readback there. With the shipped
4.14.357 kernel everything works on **stock MIUI 14** (GPU through CPU
readback, WiFi in-tree); it does not give GPU acceleration against the
LineageOS 24 r32p1 userspace. With the stock 4.14.186 kernel, everything except
the items called out below works -- verified on `4.14.186-perf-gd9116d4b45d4`.

| Requirement | Why | How to check |
| --- | --- | --- |
| Mali DDK at least as new as the vendor userspace | `libGLES_mali.so` calls into `/dev/mali0`; a kbase older than the userspace's is rejected with `Kernel DDK version %s` + `EINVAL` | `dmesg \| grep 'Kernel DDK version'` |
| A WLAN driver in the kernel or matching modules | `wlan0` must exist before `wpa_supplicant` can do anything. Stock 4.14.186 has **no** in-kernel WLAN driver; MIUI gets `wlan0` from ROM modules built for its own kernel | `ls /sys/class/net` |
| FunctionFS (`CONFIG_USB_CONFIGFS_F_FS`) | MTP and fastbootd are FunctionFS gadgets, not the kernel `f_mtp`/`f_fastboot` functions | `mount \| grep functionfs` |
| exFAT in the kernel (`CONFIG_EXFAT_FS`) or FUSE | AERA sets `TW_NO_EXFAT_FUSE := true`, so an exFAT card needs the kernel driver | `grep exfat /proc/filesystems` |

### The GPU version rule

The vendor userspace differs between the two verified ROMs:

| Vendor | Mali userspace | Needs kernel DDK |
| --- | --- | --- |
| Stock MIUI 14 (`V14.0.7.0.TKUMIXM`) | r26p0 (`UK 11.27`) | >= 11.27 |
| LineageOS 24 (Android 17, SDK 37) | r32p1 (`UK 11.31`) | >= 11.31 |

The kernels:

| Kernel | Kernel DDK | UK version | Result |
| --- | --- | --- | --- |
| stock `4.14.186` | `r26p0` | 11.27 | no release asset; rejects the LineageOS 24 r32p1 userspace (`user 11.31`); not tested against MIUI vendor with the readback backend; stock 4.14 has no in-tree WiFi |
| `boot-4.14.img` — LittleSpammyMailman `4.14.357+17` | `r26p0` | 11.27 | works on stock MIUI 14 (the only supported lane) via **CPU readback**; fails on LineageOS 24 (`user 11.31, kernel 11.27`) |
| `boot.img` — dieD `4.19.325` | `r32p1` | 11.38 | works on LineageOS 24 with zero-copy; **not supported on stock MIUI 14** (MIUI normal boot fails on `checkpoint_merge`; GPU falls back to CPU readback there) |

`/dev/mali0` will exist and the kernel logs a successful probe even when the
DDK is too old -- the failure only shows up when the userspace opens the
device. So check the version string, not the device node.

The 4.14.357 kernel also rejects scanout dma-buf import
(`dma-buf import 0 failed: 0x300c ... using readback`), so the Mali backend
renders into an offscreen FBO, reads the pixels back and copies the rows into
the mmap'd scanout buffer. `ro.aera.gpu.readback=1` forces that path on 4.19 for
debugging; normal 4.19 boot on LineageOS 24 stays zero-copy.

### WiFi: in-tree or matching modules

`wlan0` comes from MediaTek's `gen4m` driver. On the shipped dieD 4.19 kernel it
is linked into the kernel (`CONFIG_MTK_COMBO_WIFI=y` plus
`CONFIG_WLAN_DRV_BUILD_IN=y`), so no module load is needed. The shipped
4.14.357 kernel also has an in-tree `gen4m` driver (the `insmod` tries for
`/gpu/stock-vendor/lib/modules/*.ko` fail with `Exec format error`, yet `wlan0`
still registers). The stock 4.14.186 kernel instead has
`CONFIG_MTK_COMBO_WIFI=y` but no in-tree WLAN driver: it needs
`wlan_drv_gen4m*.ko` built from the *same* tree and config, loaded with matching
dependencies. A `.ko` from another build fails `insmod` on vermagic and is
useless.

`aera-wlan-up.sh` handles the power sequence for both: it runs connsys
bring-up, waits for `Calibration end`, then writes `1` to `/dev/wmtWifi`. If
`wlan0` still does not appear it tries `insmod` on the three WLAN modules from
`/gpu/stock-vendor/lib/modules`, `/vendor/lib/modules` and
`/system/lib/modules`, logging and continuing when a module is rejected. This
module fallback is **not** a verified path on the release: the shipped kernels
are in-tree, and a kernel without an in-tree driver needs its own matching
`.ko` added to the ramdisk or the rescue directory before WiFi can work. On a
freshly formatted `/data`, `aera-wlan-up.sh` also creates
`/data/vendor/wifi/wpa/sockets` and `/data/misc/wifi/sockets` (`wifi:wifi`,
`0770`) because `wpa_cli`/`wpa_ctrl` clients bind their local socket there.
See [`KERNEL-4.14.md`](KERNEL-4.14.md) for the source-level analysis.

## Repacking

```sh
python tools/repack-aera.py \
    --donor stock-boot.img \
    --aera  boot.img \
    --out   AERA-selene-my-kernel.img \
    --pad   67108864
```

`--donor` supplies the kernel, the device tree, the dtbo and the load
addresses. `--aera` supplies only the ramdisk. The donor's cmdline is kept
unless `--cmdline` overrides it. The release `boot.img` is already a dual-boot
image: its ramdisk carries AERA at the root plus the system's
`/first_stage_ramdisk`, so repacking it onto another kernel keeps the
dual-boot handoff. Use the release asset name `boot.img`; the older
`AERA-selene-dualboot-dieD419.img` file name is only the historical rollback
image. `boot-4.14.img` is built by `tools/build-414-boot.py` from the 4.14
prebuilt and the stock MIUI 14 device tree.

If the kernel is not inside a boot image yet -- an AnyKernel3 zip ships a raw
`Image`, a kernel CI artifact ships `Image.gz` -- pass it separately. A raw
`Image` is gzipped for you:

```sh
python tools/repack-aera.py --donor stock-boot.img --kernel Image \
    --aera boot.img --out out.img --pad 67108864
```

`--pad 67108864` matches selene's 64 MiB boot partition. The image does not
have to be padded to flash, but the release images are, and a padded image is
easier to spot-check with `md5sum`.

## AnyKernel3 ZIPs and runtime compression

Builds from `a5493b4` pack most of AERA's recovery runtime into
`aera-runtime.tar.xz` and unpack it from early-init with the static BusyBox
(`tar -xJpf`), keeping the outer ramdisk gzip because the stock 4.14 kernel only
has `CONFIG_RD_GZIP`. In release `aera-selene-52770356540` the ramdisk shrank
from 53,771,036 to 43,869,695 bytes (-9,901,341 bytes / 9.44 MiB); the local
packed test ramdisk was 43,727,094 bytes (-10,043,942 bytes / 9.58 MiB). Release
image content leaves room for larger kernels in the 64 MiB boot partition:

- `boot.img` (4.19) content 56,682,496 bytes (54.06 MiB), 9.94 MiB free,
  kernel headroom ~21.75 MiB;
- `boot-4.14.img` (4.14) content 55,369,728 bytes (52.80 MiB), 11.20 MiB
  free, kernel headroom ~22.03 MiB.

Measured with an AnyKernel3 repack: the LittleSpammyMailman 4.19.325 AK3 ZIP
(2026.11.05, kernel only, sha256 `c2eae50c…`) flashed through AERA on the
release `boot.img` repacked `boot_a` to `96bcb3e2…`, 58,066,944 bytes (55.38 MiB,
8.62 MiB free; kernel 13,906,430, ramdisk 43,730,504, recovery_dtbo 278,528,
dtb 145,796), left `dtbo_a` unchanged, and booted AERA on
`4.19.325-cip136-st20-LittleSpammyMailman-2026.11-l24 #8` (runtime unpacked in
4910 ms, zero-copy GPU on LineageOS 24, `/data` `dm-6` f2fs). The same ZIP on
the packed 4.19 local test image repacked `boot_a` to `c65a5626…` (ramdisk
43,730,223, runtime unpacked in 3360 ms) and normal LineageOS 24 boot also
worked.

AnyKernel3's `write_boot` also flashes a `dtbo` file if the ZIP contains one.
That overwrites `dtbo_a`; a `dtbo` that does not match the phone's stock `dtbo`
can make the phone unresponsive. Prefer kernel-only ZIPs (no `dtbo`), or keep
the stock `dtbo` from the matching ROM and restore it with `fastboot flash
dtbo_a stock-dtbo.img` (or mtkclient) if the phone does not boot.

## Flashing

selene cannot `fastboot boot` -- the bootloader only flashes. Keep a known-good
image and flash it back if the new one does not boot:

```sh
fastboot flash boot_a AERA-selene-my-kernel.img
fastboot reboot
# then choose recovery: adb reboot recovery, fastboot reboot recovery,
# or hold Volume Up while booting
adb shell uname -r
```

`fastboot reboot recovery` works on this bootloader (earlier notes wrongly said
it did not); it also sets the MTK RTC recovery flag, so the BCB `misc` write is
the quiet way to enter AERA during testing. `boot_a` is `mmcblk0p27`; `boot_b`
is `mmcblk0p43` (untested). The stock boot image from your running ROM is the
clean rollback; the known-good dual-boot rollback from the previous round is
`AERA-selene-dualboot-dieD419.img`.

## Verified combinations

| Kernel | WiFi | GPU | Notes |
| --- | --- | --- | --- |
| dieD `4.19.325-cip136-st20-dieD` (`boot.img`) | yes (in-tree; `wpa_cli` PONG/scan on LineageOS 24) | yes — zero-copy on LineageOS 24 (`r32p1`, UK 11.38); **not supported on stock MIUI 14** (normal boot fails on `checkpoint_merge`, GPU falls back to CPU readback) | LineageOS 24 / 4.19-vendor lane only |
| `4.19.325-cip136-st20-LittleSpammyMailman-2026.11-l24 #8` (AnyKernel3 ZIP 2026.11.05) | not re-tested | yes — zero-copy on LineageOS 24; `/data` `dm-6` f2fs; runtime unpacked in 3360 ms | flashed via AERA on packed ramdisk; kernel-only ZIP (no `dtbo`); normal LineageOS 24 boot works |
| `4.14.357+17-LittleSpammyMailman-2026.8.30-r` (`boot-4.14.img`) | yes (in-tree; stock MIUI 14, verified via AERA WiFi RPC/UI) | yes on **stock MIUI 14 only** via CPU readback (`r26p0`, UK 11.27 matches MIUI userspace); fails on LOS24 vendor (`user 11.31, kernel 11.27`) | stock MIUI 14 lane only; never flash on LOS24 |
| stock `4.14.186-perf-gd9116d4b45d4` | no in stock image (needs matching modules) | no for LOS24 r32p1 userspace (`r26p0`, UK 11.27); UI/touch/MTP/fastbootd/exFAT/`/data` work with software canvas | reference only; not a release asset |

A 4.14 kernel can run AERA fine, but a **4.19 vendor ROM** will not boot on a
4.14 kernel: init comes up and `system_server` never starts. That is a vendor
problem, not an AERA one -- use `boot-4.14.img` only with stock MIUI 14, and
use `boot.img` (4.19) with a 4.19 vendor such as LineageOS 24.

See [`KERNEL-4.14.md`](KERNEL-4.14.md) for the stock-4.14 source-level analysis.
