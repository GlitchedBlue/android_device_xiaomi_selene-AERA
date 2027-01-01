# Porting notes — AERA on selene

Current architecture and evidence for the selene port. This replaces the
original bring-up notes; the old notes claimed WLAN was disabled, boot-control
was not started and slot switching might fail — those are no longer true.

## What was adapted

| Source | What it provides |
| --- | --- |
| `AERA-Recovery/android_device_xiaomi_chiron-AERA` | AERA device-tree format, `AERA_*` build flags, product/lunch layout, output naming |
| `PitchBlackRecoveryProject/android_device_xiaomi_selene-pbrp` | selene hardware: kernel/DTB/DTBO base, MTK HALs, fstab, `twrp.flags`, init scripts, crypto properties |

The dieD 4.19.325 kernel (`boot.img`, LineageOS 24 lane), the separate
LittleSpammyMailman 4.14.357 `boot-4.14.img` lane (stock MIUI 14 lane),
boot-only ROM GPU staging (zero-copy on 4.19 + LineageOS 24, CPU readback on
4.14 + stock MIUI 14), connsys WLAN bring-up, boot-control ABI shim, boot
HAL/data fixes for newer ROM vendors, fresh-`/data` WiFi socket directories,
early settings and release CI are selene-specific work added after the initial
port.

## Key mappings

| Flag / export | Value for selene | Why / where |
| --- | --- | --- |
| `BOARD_USES_RECOVERY_AS_BOOT` | `true` | selene has no `recovery` partition; recovery lives in `boot` |
| `AB_OTA_UPDATER` | `true` | A/B slots (`_a` / `_b`) |
| `ENABLE_VIRTUAL_AB` | `true` | stock firmware is virtual A/B |
| `PRODUCT_USE_DYNAMIC_PARTITIONS` | `true` | `super` holds `system`, `vendor`, `product` |
| `AERA_INCLUDE_CRYPTO` / `_FBE` / `_FBE_METADATA_DECRYPT` | `true` | FBE v2 + metadata encryption |
| `AERA_USE_FSCRYPT_POLICY` | `2` | matches the installed vendor fstab / Android 13 policy |
| `AERA_ENABLE_WLAN` | `1` | `aera_selene.mk`; dieD 4.19 has the MTK WLAN stack built in |
| `AERA_UI_ADAPTIVE_RESOLUTION` | `true` | `BoardConfig.mk`; native UI scales to the actual panel |
| `AERA_SCREEN_H` / `AERA_STATUS_H` | `2400` / `100` | theme reference height / status-bar height |
| `AERA_INCLUDE_FASTBOOTD` | `true` | compiled into the recovery binary through `librecovery_fastboot` |
| `AERA_EXCLUDE_DEFAULT_USB_INIT` | `true` | tree supplies `init.recovery.usb.rc` |
| `AERA_UI_LEGACY_KGSL_GPU` | **not set** | Qualcomm KGSL path; selene is MTK/Mali with fbdev |
| `AERA_SKIP_ADDITIONAL_FSTAB` | **not set** | vendor `fstab.mt6768` is needed for decryption |
| `AERA_ENABLE_MOBILE_DATA` | **unset** | intentional; no `aera-cellular-provider` shipped |
| `AERA_ENABLE_ROOT_MANAGER` | `0` | `vendorsetup.sh`; no Root Manager / ksud assets |
| `AERA_ALLOW_EARLY_SETTINGS_LOAD` | `1` | `vendorsetup.sh`; early UI cache before unlock |
| `AERA_SETTINGS_ROOT_DIRECTORY` | `/data/recovery` | `vendorsetup.sh`; readable pre-unlock root |
| `AERA_MISCELLANEOUS_ROOT_DIRECTORY` | `/sdcard` | `vendorsetup.sh`; normal shared storage after unlock |
| `AERA_MAINTAINER` | `Blu` | `vendorsetup.sh`, inside the selected-device guard |
| `AERA_BUILD_STATUS` / `AERA_BUILD_TYPE` | `Unofficial` / `Alpha` | `vendorsetup.sh` |
| `TW_NO_EXFAT_FUSE` | `true` | kernel exFAT driver is required; FUSE reads return zero bytes |

## Hardware details

- Platform: `mt6768`, boot header v2, kernel base `0x40078000`, page size
  `2048`, ramdisk offset `0x07c08000`, tags offset `0x0bc08000`.
- Boot image budget: 64 MiB (`0x4000000`); release file is 67,108,864 bytes.
- Super partition: 9,126,805,504 bytes; dynamic group holds system/vendor/product.
- Display: 1080×2400, 440 dpi, fbdev, brightness at
  `/sys/class/leds/lcd-backlight/brightness`.
- Crypto: Keymaster 4.1 (`beanpod`), gatekeeper 1.0, MicroTrust TEE
  (`teei_daemon`), FBE v2 + metadata encryption.
- USB: MTK `musb-hdrc` + configfs; custom `init.recovery.usb.rc`; MTP over
  FunctionFS (`ffs.mtp`).
- Kernel: `boot.img` uses dieD `4.19.325-cip136-st20-dieD` (in-tree WLAN
  `CONFIG_WLAN_DRV_BUILD_IN=y`, Mali `r32p1` UK 11.38) for **LineageOS 24**
  (r32p1, UK 11.31 userspace). It is **not supported on stock MIUI 14**:
  MIUI's fstab passes `checkpoint_merge`, which 4.19.325 rejects, so normal
  boot fails, and its GPU falls back to CPU readback. `boot-4.14.img` uses
  LittleSpammyMailman `4.14.357+17` (in-tree gen4m WLAN, Mali r26p0 UK 11.27)
  with the stock MIUI 14 device tree, for **stock MIUI 14 only**.
- Input: touch firmware and nodes staged from the stock vendor; `hbtp_vm`
  blacklisted so the active touch driver is used.

## Graphics: boot-only path

The GPU stack is taken from the phone's own ROM on every boot:

1. `selene-gpu-launch.sh` runs at `on post-fs`, before the recovery service.
2. It parses the LP metadata in `/dev/block/by-name/super`, computes the
   `vendor<slot>` and `system<slot>` extents (using `awk` for >2 GiB offsets),
   sets SELinux Permissive for loop reads, and runs
   `losetup -o OFFSET -S SIZE -r` plus a read-only ext4/erofs mount.
3. `selene-gpu-libraries.sh` links the ROM's libraries into `/gpu/lib64` and
   copies the ramdisk-embedded `/sbin/gralloc.mt6768.so` to `/gpu/lib64/hw/`.
   It keeps the ROM's `libc++.so` when the ROM SDK is newer than AERA's
   (LineageOS 24 SDK 37 > AERA SDK 36); for older ROMs (MIUI 14, SDK 33) it
   copies AERA's `libc++.so`. `ld-android.so` and `libdl_android.so` always come
   from AERA.
4. On a newer vendor the staged MTK boot HAL is exposed under
   `/vendor/lib64/hw` when the ROM lacks one, and `/metadata` is mounted from
   `md_udc`.
5. `ro.aera.gpu.*` in `device.mk` points AERA's Mali backend at
   `/gpu/stock-vendor` and `/gpu/lib64`.

Verified configurations: `boot.img` (4.19) on clean-flashed LineageOS 24 uses
zero-copy (`Mali HWC2 GPU ready: Mali-G52 MC2; 2 shared buffers without
readback; native fence disabled`). `boot-4.14.img` on stock MIUI 14 uses the
CPU-readback fallback (`Mali HWC2 GPU ready (CPU readback): Mali-G52; 2 scanout
buffers, 1080x2400, EGL 1.4`); on LineageOS 24 its r26p0 DDK is rejected by the
r32p1 userspace, which is why that lane is stock-MIUI-14-only. Stock MIUI 14 is
not a `boot.img` target: 4.19.325 rejects MIUI's `checkpoint_merge` mount option
on normal boot and its GPU falls back to CPU readback there.

The rescue-partition blob store is only a fallback. `/sbin/libaera_boot_trim.so`
is the scoped boot-control HAL ABI shim. The gralloc1 shim is built as
`libaera_gralloc1` and must be staged into `recovery/root/sbin/gralloc.mt6768.so`
before packing the images; CI does this and asserts it is present.

Do not point `ro.aera.gpu.gralloc` at `gralloc.default.so`: selene's vendors
ship only gralloc0/4 and the Mali backend needs the gralloc1 shim.

## Decryption and boot control

- Metadata encryption uses `dm-default-key` + Keymaster 4.1. The beanpod
  service is started by `init.recovery.mt6768.rc` after `teei_daemon` registers
  `vendor.sys.listener.registered`.
- The boot-control HAL prebuilt (`android.hardware.boot@1.0-impl-1.2-mtkimpl.so`)
  imports Android 11's `android::base::Trim(std::string const&)`. The
  `libaera_boot_trim` ABI shim supplies it and is preloaded only into the
  `boot-hal-1-2` service from `/sbin`. The VINTF manifest declares 1.0, 1.1
  and 1.2; the service is lazy-started through its interface declarations and
  was verified `running` during bring-up.
- The recovery fstab and vendor fstab are both required; `TARGET_RECOVERY_FSTAB`
  points at the tree's `recovery.fstab`.

## WLAN

`AERA_ENABLE_WLAN := 1`. Both shipped kernels have an in-tree MTK WLAN driver:
dieD 4.19 (`boot.img`) has `CONFIG_MTK_COMBO_WIFI=y` and
`CONFIG_WLAN_DRV_BUILD_IN=y`; the 4.14.357 lane kernel has in-tree `gen4m`
(its `insmod` tries against MIUI's `.ko` files fail harmlessly with `Exec format
error`). `wmt_loader`, `wmt_launcher`, the four connsys firmware/config files
and AERA's `wpa_supplicant` are in the ramdisk. `aera-wlan-up.sh --boot` waits
for the launcher's `Calibration end` line before writing `/dev/wmtWifi`,
avoiding the STP assert that the old `vendor.connsys.driver.ready` check hit.
On-demand WLAN start runs the same script without `--boot`.

`wpa_cli`/`wpa_ctrl` clients bind their own local control socket under
`/data/vendor/wifi/wpa/sockets`. A freshly formatted `/data` has no such
directory until Android boots once, so the client failed with `No such file or
directory` even though the supplicant was listening in
`/tmp/recovery/sockets/wlan0`. Since `6ced88e`, `aera-wlan-up.sh` waits up to
5 s for `/data` to be mounted and creates `/data/vendor/wifi/wpa/sockets` and
`/data/misc/wifi/sockets` (`wifi:wifi`, `0770`) before starting the supplicant.
Note that `wpa_cli -i wlan0` without `-p /tmp/recovery/sockets` is not AERA's
path: it looks in `/data/vendor/wifi/wpa/sockets/wlan0`, where an old socket
from Android's own supplicant may remain and return `Connection refused`.

Verified during bring-up: `wlan0` up, `wpa_cli ping` → `PONG`, scan, DHCP, ping,
DNS and HTTP through a phone hotspot; 5 GHz channels advertised. Verified on
the 2026-12-27 boot-only image: calibration, `wlan0 registered`,
`wpa_supplicant` running, socket `PONG`, scan returned 6 APs. No saved network
was present, so `wpa_state=DISCONNECTED` was expected. Verified 2026-12-29 on
clean-flashed LineageOS 24 with `boot.img` (4.19, release `52547518639`):
`wpa_cli -p /tmp/recovery/sockets -i wlan0 ping` → `PONG`, `status` →
`DISCONNECTED`, `scan` → `OK` with APs. Verified 2026-12-29 on stock MIUI 14
with `boot-4.14.img` (release `52547518639`): `wlan0` registered,
`wpa_supplicant` running, `/tmp/recovery/sockets/wlan0` present, fresh-`/data`
socket dirs created (`wifi:wifi`, `0770`), and AERA's WiFi RPC/UI (`aera wifi
status`) reports `enabled yes`, `state enabled` and scanned networks. On MIUI,
manual `wpa_cli ping` returned `Permission denied` and `aera wifi scan` printed
empty stdout while `aera wifi status` listed networks; the AERA RPC/UI is the
verified MIUI path.

Still to test on the release build: saved-network auto-connect after reboot,
manual join, off/on/off/on, disconnect/reconnect, MAC stability, Unicode/symbol
credentials and Android WiFi after booting out of recovery. WPA3/SAE is untested
and not in the advertised `key_mgmt`; WPA2-PSK is the verified mode.

## Audio

Not implemented. The kernel sees the ALSA card (`mt6768-mt6358`), but the
ramdisk ships only `aera-audio-null-bridge` and `aera-artillery-audio`;
`aera-audio-bridge` and `aera-audio-bootstrap` are not built. The null bridge
logs `AERA audio: using silent fallback`; the UI and browser remain usable.
This is the AERA wiki's supported no-audio path, not a crash. See README *Audio*
and [`BRINGUP.md`](BRINGUP.md) for the evidence and what a future audio bring-up
needs.

## Release-test gaps / next work

1. **Audio bring-up** (optional per AERA wiki): build/package a compatible
   `aera-audio-bridge` + bootstrap, stock MTK audio HAL/mixer paths, policy,
   firmware and amplifier dependencies; test browser/Artillery playback and
   Android audio after leaving recovery.
2. **WiFi hardening:** saved auto-connect, power cycles, MAC stability, Unicode
   credentials, WPA3 research, Android WiFi after recovery.
3. **Slot `_b`:** boot the boot-only image from `boot_b`/`vendor_b`/`system_b`
   and record evidence; only `_a` is hardware-tested.
4. **Settings persistence:** re-test unlock-screen language/theme, early cache
   reload and settings save on a locked PIN user and a no-passcode user.
5. **Optional features:** mobile data requires a matching
   `aera-cellular-provider` and modem stack and is intentionally out of scope
   for this release.
6. **Lane scope:** `boot-4.14.img` is verified on stock MIUI 14 only. On
   LineageOS 24 (a 4.19 vendor) the GPU fails on the DDK version check; use
   `boot.img`. `boot.img` (4.19) is verified on LineageOS 24 only; on stock MIUI
   14 normal boot fails on `checkpoint_merge` and the GPU falls back to CPU
   readback. Other 4.14-vendor custom ROMs were not tested.
7. **`format-data` on MIUI-encrypted `/data`:** fails with `make_f2fs ...
   /dev/block/mmcblk0p53 ... Error: In use by the system!` while MIUI's `dm-8`
   mapping is active; `aera wipe data` fails and `partition /data unmap` is not
   a valid command. Not fixed in this release.
8. **Fresh MIUI `/data`:** let MIUI finish one normal boot before using AERA
   WiFi; after erasing `userdata`/`md_udc`/`metadata` the first normal MIUI boot
   with `boot-4.14.img` fell back to recovery (`BootMonitor`) and the next boot
   succeeded.
9. **Browser limitation:** LineageOS 24 + `boot.img` (release
   `aera-selene-53133729492`) renders the Browser and mobile YouTube on the
   Mali GPU; a touched video plays to ~1:00 then YouTube stops it (server-side
   SABR/PO-token rejection; see `README.md` *Known limitations*). Short clips
   and direct `<video>` work; audio is the silent fallback; Browser is
   untested on the stock MIUI 14 lane.
10. **Stale inline comments:** some older comments in
    `recovery/root/init.recovery.mt6768.rc` and
    `gralloc1_compat/Android.bp` still describe the pre-boot-only blob-store
    path. The functional scripts and this document are authoritative; clean the
    comments in the next device-tree build.

See [`BRINGUP.md`](BRINGUP.md) for the full wiki checklist comparison and
[`KERNEL-4.14.md`](KERNEL-4.14.md) for the 4.14 lane and stock-kernel
limitations.
