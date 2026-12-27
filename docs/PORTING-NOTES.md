# Porting notes — AERA on selene

Current architecture and evidence for the selene port. This replaces the
original bring-up notes; the old notes claimed WLAN was disabled, boot-control
was not started and slot switching might fail — those are no longer true.

## What was adapted

| Source | What it provides |
| --- | --- |
| `AERA-Recovery/android_device_xiaomi_chiron-AERA` | AERA device-tree format, `AERA_*` build flags, product/lunch layout, output naming |
| `PitchBlackRecoveryProject/android_device_xiaomi_selene-pbrp` | selene hardware: kernel/DTB/DTBO base, MTK HALs, fstab, `twrp.flags`, init scripts, crypto properties |

The dieD 4.19.325 kernel, boot-only ROM GPU staging, connsys WLAN bring-up,
boot-control ABI shim, early settings and release CI are selene-specific work
added after the initial port.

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
- Kernel: dieD `4.19.325-cip136-st20-dieD`, with `CONFIG_WLAN_DRV_BUILD_IN=y`
  and Mali `r32p1` (UK 11.38) for the stock `r32p1` userspace.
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
4. `ro.aera.gpu.*` in `device.mk` points AERA's Mali backend at
   `/gpu/stock-vendor` and `/gpu/lib64`.

The rescue-partition blob store is only a fallback. `/sbin/libaera_boot_trim.so`
is the scoped boot-control HAL ABI shim. The gralloc1 shim is built as
`libaera_gralloc1` and must be staged into `recovery/root/sbin/gralloc.mt6768.so`
before packing `boot.img`; CI does this and asserts it is present.

Do not point `ro.aera.gpu.gralloc` at `gralloc.default.so`: selene's stock vendor
ships only gralloc0/4 and the Mali backend needs the gralloc1 shim.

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

`AERA_ENABLE_WLAN := 1`. The dieD kernel has `CONFIG_MTK_COMBO_WIFI=y` and
`CONFIG_WLAN_DRV_BUILD_IN=y`; `wmt_loader`, `wmt_launcher`, the four connsys
firmware/config files and AERA's `wpa_supplicant` are in the ramdisk.
`aera-wlan-up.sh --boot` waits for the launcher's `Calibration end` line before
writing `/dev/wmtWifi`, avoiding the STP assert that the old
`vendor.connsys.driver.ready` check hit. On-demand WLAN start runs the same
script without `--boot`.

Verified during bring-up: `wlan0` up, `wpa_cli ping` → `PONG`, scan, DHCP, ping,
DNS and HTTP through a phone hotspot; 5 GHz channels advertised. Verified on
the 2026-12-27 boot-only image: calibration, `wlan0 registered`,
`wpa_supplicant` running, socket `PONG`, scan returned 6 APs. No saved network
was present, so `wpa_state=DISCONNECTED` was expected.

Still to test on the release build: saved-network auto-connect after reboot,
off/on/off/on, disconnect/reconnect, MAC stability, Unicode/symbol credentials
and Android WiFi after booting out of recovery. WPA3/SAE is untested and not in
the advertised `key_mgmt`; WPA2-PSK is the verified mode.

## Audio

Not implemented in the first release. The kernel sees the ALSA card
(`mt6768-mt6358`), but the ramdisk ships only `aera-audio-null-bridge` and
`aera-artillery-audio`; `aera-audio-bridge` and `aera-audio-bootstrap` are not
built. The null bridge logs `AERA audio: using silent fallback`; the UI and
browser remain usable. This is the AERA wiki's supported no-audio path, not a
crash. See README *Audio* and [`BRINGUP.md`](BRINGUP.md) for the evidence and
what a future audio bring-up needs.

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
6. **Stale inline comments:** some older comments in
   `recovery/root/init.recovery.mt6768.rc` and
   `gralloc1_compat/Android.bp` still describe the pre-boot-only blob-store
   path. The functional scripts and this document are authoritative; clean the
   comments in the next device-tree build.

See [`BRINGUP.md`](BRINGUP.md) for the full wiki checklist comparison and
[`KERNEL-4.14.md`](KERNEL-4.14.md) for the stock-kernel limitations.
