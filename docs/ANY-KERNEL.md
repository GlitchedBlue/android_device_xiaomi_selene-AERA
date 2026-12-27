# Running AERA on any kernel

AERA's recovery is a userspace. It talks to the kernel through standard
interfaces -- block devices, FUSE, FunctionFS, netlink, DRM -- so the same
ramdisk boots on 4.14 and 4.19 kernels, on a stock Xiaomi kernel or a custom
one. This is the "any kernel" path: keep the kernel you want, replace the
ramdisk.

`tools/repack-aera.py` does that.

## What the kernel actually has to provide

Four things matter. With the shipped dieD 4.19.325 kernel all four are present
and the release works. With a stock 4.14 kernel, everything except the items
called out below works -- verified on `4.14.186-perf-gd9116d4b45d4`.

| Requirement | Why | How to check |
| --- | --- | --- |
| Mali DDK at least as new as the vendor userspace | `libGLES_mali.so` calls into `/dev/mali0`; a kbase older than the userspace's is rejected with `Kernel DDK version %s` + `EINVAL`, and there is no software fallback | `dmesg \| grep 'Kernel DDK version'` |
| A WLAN driver in the kernel or matching modules | `wlan0` must exist before `wpa_supplicant` can do anything. The stock 4.14 image has **no** in-kernel WLAN driver; MIUI gets `wlan0` from ROM modules built for its own kernel | `ls /sys/class/net` |
| FunctionFS (`CONFIG_USB_CONFIGFS_F_FS`) | MTP and fastbootd are FunctionFS gadgets, not the kernel `f_mtp`/`f_fastboot` functions | `mount \| grep functionfs` |
| exFAT in the kernel (`CONFIG_EXFAT_FS`) or FUSE | AERA sets `TW_NO_EXFAT_FUSE := true`, so an exFAT card needs the kernel driver | `grep exfat /proc/filesystems` |

### The GPU version rule

The vendor userspace on selene is Mali **r32p1, UK version 11.31**. The kernel
DDK must be **>= 11.31**:

| Kernel DDK | UK version | Result |
| --- | --- | --- |
| `r26p0` (`mali_bifrost/mali-r25p0`) | 11.27 | `EINVAL`, no GPU |
| `r32p1` (`mali_valhall/mali-r32p1`) | 11.38 | works |

`/dev/mali0` will exist and the kernel logs a successful probe even when the
DDK is too old -- the failure only shows up when the userspace opens the
device. So check the version string, not the device node.

### WiFi: in-tree or matching modules

`wlan0` comes from MediaTek's `gen4m` driver. On the shipped dieD 4.19 kernel
it is linked into the kernel (`CONFIG_MTK_COMBO_WIFI=y` plus
`CONFIG_WLAN_DRV_BUILD_IN=y`), so no module load is needed. The stock 4.14
config has `CONFIG_MTK_COMBO_WIFI=y` but no `CONFIG_WLAN_DRV_BUILD_IN` and no
WLAN driver in `vmlinux`: it needs `wlan_drv_gen4m*.ko` built from the *same*
tree and config, loaded with matching dependencies. A `.ko` from another build
fails `insmod` on vermagic and is useless.

`aera-wlan-up.sh` handles the power sequence for both: it runs connsys
bring-up, waits for `Calibration end`, then writes `1` to `/dev/wmtWifi`. If
`wlan0` still does not appear it tries `insmod` on the three WLAN modules
from `/gpu-rescue/aera-modules`, `/vendor/lib/modules` and
`/system/lib/modules`, logging and continuing when a module is rejected. This
module fallback is **not** a verified path on the release: the release kernel
is in-tree, the stock 4.14 image ships no matching recovery modules, and a
kernel without an in-tree driver needs its own matching `.ko` added to the
ramdisk or the rescue directory before WiFi can work. See
[`KERNEL-4.14.md`](KERNEL-4.14.md) for the source-level analysis.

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
image.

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

## Flashing

selene cannot `fastboot boot` -- the bootloader only flashes. Keep a known-good
image and flash it back if the new one does not boot:

```sh
fastboot flash boot_a AERA-selene-my-kernel.img
fastboot reboot
# then choose recovery: adb reboot recovery, or hold Volume Up while booting
adb shell uname -r
```

There is no `fastboot reboot recovery` on this bootloader. `boot_a` is
`mmcblk0p27`; `boot_b` is `mmcblk0p43` (untested). The stock boot image from
your running ROM is the clean rollback; the known-good dual-boot rollback from
the previous round is `AERA-selene-dualboot-dieD419.img`.

## Verified combinations

| Kernel | WiFi | GPU | Notes |
| --- | --- | --- | --- |
| dieD `4.19.325-cip136-st20-dieD` (shipped) | yes (in-tree) | yes (`r32p1`, UK 11.38) | default release kernel; boot-only ROM GPU stack verified |
| stock `4.14.186-perf-gd9116d4b45d4` | no in stock image (needs matching modules) | no (`r26p0`, UK 11.27) | UI, touch, MTP, fastbootd, exFAT, `/data` work; software canvas |
| `4.14.357+17-LittleSpammyMailman-2026.8.30-r` | yes (in-tree `gen4m`) | no (`r26p0`, UK 11.27) | `wpa_cli ping` -> `PONG`, scan returns APs |

A 4.14 kernel can run AERA fine, but a **4.19 vendor ROM** will not boot on a
4.14 kernel: init comes up and `system_server` never starts. That is a vendor
problem, not an AERA one -- use the 4.14 image only with a 4.14 vendor.

See [`KERNEL-4.14.md`](KERNEL-4.14.md) for the source-level fix that gives a
4.14 kernel the `r32p1` DDK.
