# AERA bring-up checklist vs. selene

This maps the AERA wiki's **Device bring-up** page
(<https://aera-recovery.com/wiki/#bringup>) against the Xiaomi Redmi 10
(`selene`) port at release `aera-selene-53133729492` (AERA 16, `R1.0`,
Unofficial/Alpha). The wiki is the checklist; this page records status, the
evidence behind it, and what is still open. Nothing below is claimed without a
pointer to evidence or an explicit "not tested" label.

## Summary

| Wiki section | Status on selene | Notes |
| --- | --- | --- |
| Starting point | done | TWRP/PBRP tree used only as hardware base; AERA format taken from chiron-AERA |
| Build configuration | done | `AERA_BUILD_DEVICE` before `envsetup`; flags checked against their consumers |
| Partitions / size | done, one gap | `boot.img` / `boot-4.14.img` 64 MiB budget; slot `_b` untested; stock MIUI 14 and LineageOS 24 `super` verified, other custom-ROM `super` untested |
| Decryption | done, partial re-test | FBE v2 + metadata verified during bring-up and on clean-flashed LineageOS 24 (boot HAL/data fixes); locked/no-passcode paths open on release build |
| Graphics & touch | done | `boot.img` (4.19) boot-only ROM GPU path (zero-copy) verified on clean-flashed LineageOS 24 (2026-12-29); `boot-4.14.img` on stock MIUI 14 uses CPU readback; 4.19 on MIUI is unsupported (fails normal boot on `checkpoint_merge`, GPU falls back to readback); adaptive UI; touch works |
| Wi-Fi | partial | LineageOS 24 + `boot.img`: supplicant/`wpa_cli` PONG/scan verified on the release; stock MIUI 14 + `boot-4.14.img`: AERA WiFi RPC/UI verified (enabled, scanned networks; manual `wpa_cli ping` is `Permission denied` on MIUI); fresh-`/data` socket-dir fix verified; full release connection matrix open |
| Mobile data | **not implemented** | intentional; WiFi-only, no `aera-cellular-provider` |
| Audio | **not implemented** (optional) | silent fallback only; kernel ALSA card present but no AERA bridge |
| Browser | **Mali GPU works, long-form YouTube limited** | release `aera-selene-53133729492` on LineageOS 24 + `boot.img`: fresh runtime on relaunch, clean jail, mobile YouTube rendered with `WPEWebProcess` on the phone's `libGLES_mali.so`; touched video played to ~1:00 then hit YouTube's server-side ~60 s SABR/PO-token rejection. Short clips work; audio silent fallback; stock MIUI 14 lane not Browser-tested |
| USB & PC | done, fastbootd re-test open | MTP, exFAT, USB init verified; fastbootd actual slot/partition state not re-tested in this pass |
| Settings | done, persistence re-test open | early caches at `/data/recovery`; locked-user persistence not re-verified |
| Release checks | in progress / honest | status Unofficial, limitations published, CI builds real artifacts |
| Evidence / logs | done | procedures below follow the wiki's collection commands |

## Starting point

- Installed firmware recorded: stock MIUI 14 `V14.0.7.0.TKUMIXM` (Android 13),
  vendor tree Android 11 under an Android 16 recovery, stock test package
  `selene_global_images_V12.5.20.0.RKUMIXM`. Also tested with clean-flashed
  LineageOS 24 (Android 17, SDK 37, 4.19 vendor).
- Kernels: `boot.img` = dieD `4.19.325-cip136-st20-dieD` with the matching
  DTBO/DTB for **LineageOS 24** (4.19 vendor) only; separate `boot-4.14.img` =
  LittleSpammyMailman `4.14.357+17` with the stock MIUI 14 device tree (no
  recovery DTBO, stock 4.14 load addresses) for **stock MIUI 14 only**. The
  4.14 lane's GPU fails the DDK version check on LineageOS 24 (4.19 vendor),
  and `boot.img` (4.19) fails normal MIUI boot because MIUI's fstab passes
  `checkpoint_merge`, which 4.19.325 rejects. The stock 4.14.186 kernel is
  reference material in [`KERNEL-4.14.md`](KERNEL-4.14.md).
- Partitions: A/B (`_a` tested, `_b` untested), virtual A/B, dynamic `super`
  (9,126,805,504 B) holding `system`, `vendor`, `product`.
- Recovery lives in `boot` (`BOARD_USES_RECOVERY_AS_BOOT := true`). No
  `recovery` partition exists.
- Hardware adaptation stays in the device tree (`device/xiaomi/selene`), not in
  shared recovery code, except for the carrier-agnostic recovery patches already
  tracked under `patches/` and asserted by CI.
- Rollback: keep the stock image from the running ROM
  (`md5 65275652ea012c5b04f85207c4d23627` for the MIUI 14 package boot image);
  the known-good dual-boot rollback is `AERA-selene-dualboot-dieD419.img`
  (`sha256 9BFE2A9C27424BEEEF7D21D52BCFF0416AFA49101E3F0AE21C859F626C04B467`).

## Build configuration and clean environment

- `AERA_BUILD_DEVICE=selene` is exported before `source build/envsetup.sh`.
  `export` in the calling shell, not inside the guard. Product/lunch name is
  `twrp_selene-bp2a-eng` (inherited prefix; UI is AERA).
- Flags live where their consumers read them: hardware/early build flags in
  `BoardConfig.mk`, product behaviour in `aera_selene.mk` / `device.mk`,
  environment exports in `vendorsetup.sh` inside the selected-device guard.
- `AERA_MAINTAINER="Blu"`, `AERA_BUILD_STATUS=Unofficial`,
  `AERA_BUILD_TYPE=Alpha`, `AERA_NO_TREBLE_COMPATIBILITY_CHECK=1`,
  `AERA_VANILLA_BUILD=1`, `AERA_ENABLE_ROOT_MANAGER=0`.
- Value types checked against consumers: `AERA_ENABLE_WLAN := 1` (make var
  compared to `"1"`), `AERA_UI_ADAPTIVE_RESOLUTION := true`,
  `AERA_EDIT_FSTAB` / `TW_NO_EXFAT_FUSE := true`, numeric
  `AERA_USE_FSCRYPT_POLICY := 2`.
- CI is the canonical build (`.github/workflows/build-aera.yml`): fresh
  `ubuntu-24.04` runner, `AERA_BUILD_DEVICE=selene` before `envsetup`, both
  shims built and staged into `recovery/root/sbin` before packing, `boot.img`
  built, `boot-4.14.img` built from the same ramdisk via
  `tools/build-414-boot.py`, artifact and binary assertions, then a release
  tagged `aera-selene-<run id>`.
- Local build parity: `build-aera-selene.sh` now runs the same
  `m libaera_boot_trim libaera_gralloc1` + staging step before
  `mka adbd bootimage`.

## Boot image, partitions and size

- Recovery-as-boot, boot header v2, kernel base `0x40078000`, page size 2048,
  ramdisk offset `0x07c08000`, tags offset `0x0bc08000`.
- Physical budget is 64 MiB; the released `boot.img` and `boot-4.14.img` are
  each 67,108,864 bytes. The dual-boot ramdisk content is roughly 63.15 MiB,
  leaving little headroom. The tree drops `rclone` (`SELENE_RCLONE_OUT` trim
  rule) to stay inside it. Do not raise the configured size to hide growth.
- Fstab: recovery `recovery.fstab` plus vendor `fstab.mt6768` for decryption;
  `TARGET_RECOVERY_FSTAB` points at the tree's file. `total` logical partition
  entries use the real block paths and slot suffixes.
- Multi-slot: boot logic derives the slot suffix (`vendor<slot>`,
  `system<slot>`) from `ro.boot.slot_suffix`. **Only `_a` has been booted on
  hardware.** `_b` is untested; do not assume parity.
- `fastbootd` is built in (`AERA_INCLUDE_FASTBOOTD := true`,
  `librecovery_fastboot`), but its actual slot/partition operations were not
  re-tested in this release pass. Bootloader `fastboot` flashing of `boot_a` was
  tested. No destructive partition tests were run.
- Verified ROM `super` layouts: clean-flashed LineageOS 24 with `boot.img`
  (4.19) and stock MIUI 14 `V14.0.7.0.TKUMIXM` with `boot-4.14.img` (4.14).
  Other custom-ROM layouts (different dynamic group layout, other vendors) are
  **untested** for the boot-only GPU parser.

## Decryption and service ordering

- `AERA_INCLUDE_CRYPTO`, `AERA_INCLUDE_FBE`, `AERA_INCLUDE_FBE_METADATA_DECRYPT`
  are enabled; `AERA_USE_FSCRYPT_POLICY := 2` matches the installed vendor fstab
  and Android 13 policy.
- Keymaster 4.1 (`beanpod`), gatekeeper 1.0 and MicroTrust TEE are staged from
  the PBRP tree. `init.recovery.mt6768.rc` starts `teei_daemon` and waits for
  `vendor.sys.listener.registered` before `beanpod`.
- Boot-control HAL: prebuilt Android 11 `android.hardware.boot@1.0-impl-1.2-mtkimpl.so`
  imports `android::base::Trim(std::string const&)`, which Android 16 `libbase`
  no longer exports. `libaera_boot_trim` re-exports that one symbol and is
  `LD_PRELOAD`ed **only** into the `boot-hal-1-2` service from `/sbin` (the
  global preload broke every dynamic binary once a zip mounted `/system`). The
  VINTF manifest declares 1.0/1.1/1.2; `init.svc.boot-hal-1-2` was verified
  `running` and slot/wipe operations worked during bring-up.
- Boot HAL is lazy-started; it is not listed in `init.recovery.mt6768.rc` as a
  `start` line. That is expected with the `<interface>` declarations.
- Verified during bring-up: PIN-locked `/data` decrypts and mounts; FBE v2 +
  metadata. Verified 2026-12-29 on the release `52547518639`: clean-flashed
  LineageOS 24 with `boot.img` (4.19) mounts `/data` (`dm-6` f2fs) with the boot
  HAL running (the fixes in `1ab0e9f`); stock MIUI 14 with `boot-4.14.img`
  mounts `/data` (`dm-8` f2fs with `checkpoint_merge`) with the boot HAL
  running. Release-build gaps: re-test a locked PIN/pattern device and a
  no-passcode device, skipping unlock, failed unlock, successful unlock and a
  secondary Android user. Never write vendor keys, `persist` or encryption
  metadata as a speculative fix.
- Newer-vendor fixes (`1ab0e9f`): `boot@1.2-service.rc` resolves
  `/system/lib64` before `/vendor/lib64`; staging keeps the ROM's `libc++.so`
  when the ROM SDK is newer than AERA's (SDK 37 > 36); the staged MTK boot HAL
  is exposed under `/vendor/lib64/hw` when the ROM lacks one; `recovery.fstab`
  mounts `/metadata` from `md_udc`; the HIDL service wait is bounded to 5 s.
  CI asserts all of these in the staged root.
- Wrong-credential handling and KeyMint keyblob upgrades were not exercised
  further in this pass.

## Graphics, panel and touch

- Native GPU path: MediaTek `r32p1` (UK 11.38 kernel, 11.31 userspace), Mali
  HWC2 composer in-process, zero-copy EGL/LVGL, gralloc1 shim
  (`gralloc1_compat/`, built as `libaera_gralloc1`) on top of MediaTek's
  allocator. `gralloc.default.so` is not used.
- **Boot-only path verified 2026-12-27** (run `52135854078`, commit `bb52160`):
  `selene-gpu-launch.sh` at `on post-fs` parses LP metadata from `super`,
  loop-mounts `vendor<slot>`/`system<slot>` read-only at `/gpu/stock-vendor` and
  `/gpu/stock-system`, stages the ROM's own libraries (1308 entries) into
  `/gpu/lib64`, and copies the ramdisk-embedded gralloc shim. No blob store or
  rescue flash is required. Proof: blob store renamed away, cold boot, zero
  `/gpu-rescue` mappings in `/proc/<recovery>/maps`, `Mali HWC2 GPU ready:
  Mali-G52 MC2`, and `engine initialized ... with zero-copy EGL/LVGL rendering`.
  The renderer line confirms the native GPU path, not just a visible UI.
- Rescue-partition blob store (`/gpu-rescue/aera-gpu`) remains only as a
  fallback when super parsing/mounting fails. Its vendor `libc++.so` must be
  new enough for `libpower.so` (`_ZNSt3__113__hash_memoryEPKvm`); the older
  snapshot lacked it. The release publishes `gralloc.mt6768.so` for that
  fallback.
- Display geometry: `AERA_UI_ADAPTIVE_RESOLUTION := true`, `AERA_SCREEN_H := 2400`,
  `AERA_STATUS_H := 100` (and insets in `BoardConfig.mk`). AERA converts the
  1080-wide theme reference to a 1440×3200 logical canvas rendered to the
  1080×2400 physical panel. The `logical 1440x3200 on physical 1080x2400` line
  is expected, not a defect. Panel brightness node:
  `/sys/class/leds/lcd-backlight/brightness`. Actual brightness range and clock/
  battery/recording-indicator placement against cutouts were not exhaustively
  tested; the status height/insets match the 1080×2400 layout.
- Touch: stock MTK touch firmware/nodes staged from vendor; `hbtp_vm`
  blacklisted so the active driver binds. Verified: touch coordinates, list
  scrolling, taps, long-press and edge gestures work in the UI. Held keys and
  every gesture were not separately instrumented. Cold boot re-test: the
  2026-12-27 boot-only proof was a cold boot after renaming the blob store;
  touch was exercised then.
- **2026-12-29 verification (release `52547518639`):**
  - `boot.img` (4.19) on clean-flashed LineageOS 24 (Android 17, SDK 37):
    zero-copy (`Mali HWC2 GPU ready: Mali-G52 MC2; 2 shared buffers without
    readback; native fence disabled`); AERA Home rendered
    (`exp-419-los24-52547518639.png`).
  - `boot-4.14.img` on stock MIUI 14 (Android 13, SDK 33): the kernel's r26p0
    (UK 11.27) DDK matches MIUI's r26p0-era userspace, `eglInitialize` succeeds
    (EGL 1.4), dma-buf import is rejected (`dma-buf import 0 failed: 0x300c ...
    using readback`), and the backend renders through the CPU-readback path:
    `Mali HWC2 GPU ready (CPU readback): Mali-G52; 2 scanout buffers, 1080x2400,
    EGL 1.4` (`exp-414-miui-52547518639.png`).
  - **Lane mismatches (not supported):** `boot.img` (4.19) on stock MIUI 14
    runs AERA but its GPU falls back to CPU readback (`ion_alloc_fd failed
    (-19)`, `dma-buf import 0 failed: 0x300c ... using readback`), and normal
    MIUI boot fails: MIUI's fstab passes `checkpoint_merge`, rejected by
    4.19.325 (`F2FS-fs (dm-36): Unrecognized mount option "checkpoint_merge"`),
    so `/data` does not mount and boot falls to Rescue Party/recovery.
    `boot-4.14.img` on LineageOS 24 vendor: the kernel boots and `/data`
    mounts, but the r32p1 (UK 11.31) userspace rejects the r26p0 kernel
    (`eglInitialize failed`, `uku_open ... (user 11.31, kernel 11.27)`). Use
    `boot.img` on LOS24 and `boot-4.14.img` on stock MIUI 14.
  - **Normal boot:** LineageOS 24 + `boot.img` boots Android normally;
    stock MIUI 14 + `boot-4.14.img` boots MIUI normally on initialized `/data`.
    On freshly wiped data the first normal MIUI boot fell back to recovery
    (`keystore2 generateKey ... -67`, `BootMonitor`) and the next boot reached
    MIUI; let MIUI finish one normal boot before using AERA WiFi on fresh data.
- Kernel limitation: the stock 4.14.186 kernel has no in-tree WiFi and its
  r26p0 DDK rejects the LineageOS 24 r32p1 userspace; the 4.14 release lane is
  `boot-4.14.img` for stock MIUI 14 only. See [`KERNEL-4.14.md`](KERNEL-4.14.md).

## Wi-Fi

- `AERA_ENABLE_WLAN := 1` in `aera_selene.mk`. Kernels: dieD 4.19 (`boot.img`)
  with `CONFIG_MTK_COMBO_WIFI=y` and `CONFIG_WLAN_DRV_BUILD_IN=y`; the 4.14
  lane (`boot-4.14.img`) has in-tree `gen4m`. Both are in-tree, so no
  recovery-side module load is needed on the shipped kernels.
- Ramdisk ships `wmt_loader`, `wmt_launcher`, the connsys firmware/config files
  and AERA's `wpa_supplicant`/`wpa_cli`/`dhcptool`.
  `init.recovery.wifi.rc` runs `aera-wlan-up.sh --boot`, which waits for the
  launcher's `Calibration end` line before writing `/dev/wmtWifi` (writing early
  triggers a WMT assert and `WMT turn on WIFI fail!` until reboot). No WLAN
  module is loaded before decryption because none is needed; the script's
  optional `insmod` fallback is only for kernels that ship the driver as
  modules and is not part of the verified path.
- Verified during bring-up: `wlan0` up, `wpa_cli ping` → `PONG`, scan, DHCP,
  `ping 8.8.8.8`, DNS and HTTP fetch through a phone hotspot; 5 GHz channels
  advertised (25). WPA2-PSK works.
- Verified on the 2026-12-27 boot-only image: calibration completed, `wlan0`
  registered, `wpa_supplicant` running, control socket `PONG`, `wpa_cli scan`
  returned 6 APs. No saved network was present, so `wpa_state=DISCONNECTED` was
  expected.
- Verified 2026-12-29 on release `52547518639`: clean-flashed LineageOS 24 with
  `boot.img` (4.19): `wpa_cli -p /tmp/recovery/sockets -i wlan0 ping` → `PONG`,
  `status` → `DISCONNECTED`, `scan` → `OK` with APs after bringing `wlan0` up.
  Stock MIUI 14 with `boot-4.14.img`: `wlan0` registered, `wpa_supplicant`
  running, `/tmp/recovery/sockets/wlan0` present, fresh-`/data` socket dirs
  created, and AERA's WiFi RPC/UI (`aera wifi status`) reports `enabled yes`,
  `state enabled` and scanned networks (5–8 observed). Manual `wpa_cli -p
  /tmp/recovery/sockets -i wlan0 ping` returned `Permission denied` on MIUI (not
  the MIUI verification path) and `aera wifi scan` printed empty stdout while
  `aera wifi status` listed networks. The AERA RPC/UI is the verified MIUI
  path.
- Fresh-`/data` socket-dir fix (`6ced88e`): on clean-flashed LineageOS 24 the
  control-socket client initially failed with `No such file or directory`
  because `/data/vendor/wifi/wpa/sockets` did not exist until Android had booted
  once. `aera-wlan-up.sh` now waits up to 5 s for `/data` and creates
  `/data/vendor/wifi/wpa/sockets` and `/data/misc/wifi/sockets` (`wifi:wifi`,
  `0770`) before starting `wpa_supplicant`. Releases from `52547518639` carry
  the fix. `wpa_cli -i wlan0` without `-p` is not AERA's path and may hit a stale
  socket from Android's supplicant.
- **Open release-test matrix** (wiki requires these explicitly):
  - saved-network auto-connect after reboot;
  - manual connection on the release build;
  - Wi-Fi off/on/off/on without reboot;
  - disconnect/reconnect;
  - MAC address stability across recovery boots (repeated random MACs exhaust
    DHCP leases);
  - Unicode SSIDs and passwords containing symbols;
  - firmware/config lookup paths and module state (in-tree, no module);
  - boot Android after recovery and confirm Wi-Fi still works with no leftover
    incompatible configuration.
- WPA3/SAE: untested and not in the driver's advertised `key_mgmt`; treat
  WPA3-only networks as unsupported. Keep shared logs free of credentials.

## Mobile data

- **Not implemented and intentional.** `AERA_ENABLE_MOBILE_DATA` is unset in
  `vendorsetup.sh`; the tree ships no `aera-cellular-provider` and no modem/
  telephony bring-up. `ccmni*` interfaces exist on the kernel side but cannot
  be dialled. WiFi is the only network path. No EFS/NV/calibration partitions
  were written.
- Adding it later needs the cellular provider package plus modem transport,
  firmware and startup sequences matched to the installed ROM. SIM selection,
  APN, PIN, signal/network-type reporting, real DNS/internet, fallback to WiFi,
  reconnect and post-recovery Android connectivity would all need testing.

## Audio

- **Not implemented; AERA's optional no-audio path is used.** Wiki: audio is
  optional, and a device without working sound must not lose browsing because
  the stack is missing.
- Device evidence (2026-12-27, rechecked 2026-12-29 on LineageOS 24 and stock
  MIUI): `/proc/asound/cards` shows `mt6768-mt6358`;
  `/dev/snd/controlC0` and `pcmC0D*` exist. The ramdisk ships only
  `aera-audio-null-bridge` and `aera-artillery-audio`. `aera-audio-bridge` and
  `aera-audio-bootstrap` are not built or shipped. Starting the null bridge
  logs `AERA audio: using silent fallback`; the volume file defaults to `30`;
  `aera-artillery-audio` exits 0 with no bridge. The stock vendor has the
  32-bit `audio.primary.mt6768.so`, the 64-bit `audio.primary.default.so` and
  `libtinyalsa.so`, but no AERA audio integration was written.
- Result: **no audible sound is possible on this release.** UI and browsing
  remain usable via the null bridge. This is not presented as working audio.
- Future work: compatible `aera-audio-bridge`/bootstrap, vendor audio HAL
  package and mixer paths, audio policy/configuration, firmware and amplifier
  dependencies, volume/rate/channel handling, browser and Artillery playback,
  pause/resume and video sync, and Android audio after leaving recovery. Never
  copy another device's speaker configuration.

## USB, PC Connection and fastbootd

- `AERA_EXCLUDE_DEFAULT_USB_INIT := true` with the tree's own
  `init.recovery.usb.rc`; MTK `musb-hdrc` + configfs. ADB verified before and
  after decryption (a brief reconnect around USB reconfiguration is expected).
- MTP over FunctionFS (`ffs.mtp`): enumerates as `USB\VID_2717&PID_FF48` (WPD
  "Redmi 10"); Explorer shows Internal Storage and MicroSD; a copied file landed
  in `/data/media/0` with matching contents. No kernel `f_mtp` needed.
- exFAT MicroSD uses the kernel `exfat` driver (`TW_NO_EXFAT_FUSE := true`);
  `exfat-fuse` silently returned zero bytes and is disabled. Read a 2.2 MB JPEG
  at ~12 MB/s. USB mass storage works.
- fastbootd is compiled in and the bootloader path was verified; **fastbootd
  actual slot/partition state was not re-tested in this pass**. No destructive
  slot tests were run.
- Sideload: not re-tested in this pass; ZIP install from storage returns
  `{"code":0}` with the ZIP's own success marker. A harmless sideload package
  check is still open.
- PC Connection (the recovery-side app) was not exercised on this release; it
  starts only after unlock, consistent with AERA's design, and no desktop-side
  test was run.

## Settings before unlock and install protection

- `AERA_ALLOW_EARLY_SETTINGS_LOAD := 1`,
  `AERA_SETTINGS_ROOT_DIRECTORY := /data/recovery`,
  `AERA_MISCELLANEOUS_ROOT_DIRECTORY := /sdcard`.
- Verified on device: `/data/recovery/AERA` exists and early settings use
  `/data/recovery` as root. The early UI cache is
  `<root>/AERA/early-ui.conf` (appearance, language, clock, install protection
  and saved Developer Settings overrides; no WLAN passwords). Early Wi-Fi, when
  present, uses `<root>/AERA/early-wifi.json`.
- Open: on a locked PIN user, re-verify early cache reload and save path,
  unlock-screen language/theme, missing/unreadable early storage falling back to
  defaults without blocking recovery, and Volume Down skipping saved Developer
  Settings tuning. `AERA_ENABLE_ABL_PRESERVATION` is not enabled (unverified on
  this device). Root Manager is disabled (`AERA_ENABLE_ROOT_MANAGER=0`), so no
  `ksud`/root assets are shipped.
- Install protection paths and manual partition flashing remain distinct; no
  boot-chain partitions were changed as a test.

## Release checks and packaging

- Build status `Unofficial`, build type `Alpha`, maintainer `Blu`. A public
  repository does not make the device officially supported; the README says so.
- CI publishes per-run artifacts from the finished build: `boot.img` (4.19
  default), `boot-4.14.img` (4.14 lane, stock MIUI only),
  `AERA-R1.0-Alpha-Unofficial-selene.img` (same image as `boot.img` under the
  product name), `AERA-R1.0-Alpha-Unofficial-selene.zip` and
  `gralloc.mt6768.so`. SHA-256 is computed from the actual files; the ZIP's own
  artifact hash is not copied from an earlier build. The release tag is
  `aera-selene-<run id>`.
- CI asserts the built recovery root carries both shims, the gralloc shim
  exports `HMI`, the boot HAL `.rc` preloads `/sbin/libaera_boot_trim.so`, the
  GPU patch markers are in the binary and the manifest has `@1.2`; the release
  step fails loudly on missing artifacts.
- Verified during bring-up: fresh boot, UI/touch, decryption, backup/restore
  (`boot.emmc.win` 64 MB + `.sha2` + `recovery.log`), zip install, screenshot
  from the HWC2 client target, MTP, exFAT card, USB mass storage, slot/wipe
  operations with boot HAL running.
- Tested on 2026-12-27 boot-only image: one-`boot.img` flash to `boot_a`,
  recovery boot, boot-only GPU with blob store removed, battery charging, input
  events, `/data` (dm-6 f2fs, 47 GB with ~23 GB free), Wi-Fi scan and supplicant
  socket.
- Tested on 2026-12-29 on the release `52547518639`:
  - `boot.img` (4.19) on clean-flashed LineageOS 24: normal Android boot,
    `fastboot reboot recovery`, AERA recovery, boot HAL, `/data` (`dm-6`),
    zero-copy GPU, `wpa_cli` PONG + scan, silent audio, screenshot; release ZIP
    installed on-device via `aera flash` (exit 0, patches `boot_a`/`boot_b`) and
    booted AERA.
  - `boot-4.14.img` (4.14) on stock MIUI 14 `V14.0.7.0.TKUMIXM`: AERA recovery,
    boot HAL, `/data` (`dm-8` f2fs with `checkpoint_merge`), CPU-readback GPU,
    WiFi via AERA RPC/UI (`aera wifi status` enabled + scanned networks),
    silent audio, screenshot; normal MIUI boot on initialized data.
  - Out of lane: `boot.img` (4.19) on stock MIUI 14 — normal boot fails
    (`checkpoint_merge` rejected → Rescue Party/recovery), GPU CPU-readback;
    unsupported. `boot-4.14.img` on LOS24 vendor — GPU DDK mismatch.
- Tested on 2027-01-01 on the release `53133729492` (`boot.img`, LineageOS 24,
  phone `boot_a`): flashed the release asset (readback matched; rollback backup
  matched the old `boot_a`), booted AERA (`ro.build.date.utc_aera=1798807540`),
  Mali browser properties, `/gpu/browser-lib64/libGLES_mali.so`,
  `/sbin/aera-browser-mali`, `/dev/mali0`, `/dev/ion`, clean
  `/system/bin/aera-browser-jail` (`fd6143e3…`). After clearing AERA Browser
  from recents and relaunching it, a fresh runtime extracted, `m.youtube.com`
  rendered, and `WPEWebProcess` mapped the runtime's `libGLES_mali.so`,
  `/usr/lib/mali/libEGL.so.1.0.0` and `/dev/mali0`; a touched video played and
  rendered to ~1:00 then stopped with YouTube's "Something went wrong"
  (server-side SABR/PO-token rejection; see README *Known limitations*).
  `boot-4.14.img` and the installer ZIP from this run were not re-flashed;
  earlier releases were left untouched.
- Still open on the release artifact: full Wi-Fi matrix above, slot `_b`,
  fastbootd state, sideload smoke test, secondary user, no-passcode/locked-user
  settings, non-MIUI 4.14 vendors, Browser on the stock MIUI 14 lane, and audio
  (not implemented). `format-data`
  was attempted and **fails** while MIUI's `dm-8` mapping is active (`make_f2fs
  ... /dev/block/mmcblk0p53 ... Error: In use by the system!`; `aera wipe data`
  fails; `partition /data unmap` is not a valid command) — not fixed in this
  release.
- Other plugins (Telegram, SysInfo, RetroArch), update detection, root target
  inspection and PC Connection were not exercised; Root Manager is off.

## Logs and evidence collection

Use the wiki's commands when reproducing a failure:

```bash
adb devices
adb pull /tmp/recovery.log recovery.log
adb logcat -d -b all > logcat.txt
adb shell dmesg > dmesg.txt
adb shell getprop > properties.txt
```

Record device, firmware, AERA build, whether userdata is unlocked, and exact
reproduction steps. Check shared logs for credentials, serial numbers and
personal information before posting. The main `logcat` ring buffer is only
256 KiB and the GPU-DVFS chatter fills it within minutes, so the reliable GPU
witnesses are `/proc/<recovery>/maps`, open `malitl_*` fence fds
`/proc/<recovery>/fd`, `/tmp/aera-gpu-boot.log` and `/tmp/gralloc1.log`.
Missing `logcat` output can mean `logd` was not packaged; check
`AERA_INCLUDE_LOGCAT` / `TARGET_USES_LOGD` before changing the kernel.

## What to do next (in order)

1. Run the release Wi-Fi matrix and record pass/fail per item.
2. Wi-Fi on the fresh-`/data` fix was verified on LineageOS 24 (`wpa_cli`
   PONG) and the socket dirs were verified on stock MIUI 14 (`aera wifi
   status` enabled + scanned networks). Re-run the full Wi-Fi matrix above on
   both lanes; on MIUI use the AERA RPC/UI rather than `wpa_cli`.
3. Test slot `_b` only if you are prepared to recover `boot_b`; otherwise keep
   `_a` as the documented supported slot.
4. Re-test locked-PIN, no-passcode and early-settings persistence on the release
   build.
5. Optional audio bring-up: package a compatible AERA bridge/bootstrap and
   vendor MTK audio HAL policy, then run playback tests and an Android audio
   check after leaving recovery.
6. Fastbootd slot/partition state and a harmless sideload test.
7. Mobile data remains a separate, larger optional effort requiring a cellular
   provider.
8. Fix `format-data` on MIUI-encrypted `/data`: `aera format-data --confirm`
   fails with `make_f2fs ... /dev/block/mmcblk0p53 ... Error: In use by the
   system!` while MIUI's `dm-8` mapping is active; `aera wipe data` fails and
   `partition /data unmap` is not a valid command.
9. Browser: LineageOS 24 + `boot.img` is verified on release
   `aera-selene-53133729492` (Mali GPU, fresh runtime, YouTube home, touched
   playback to ~1:00 then server-side stop). Still open: Browser on stock
   MIUI 14 + `boot-4.14.img`; long-form YouTube beyond ~60 s (SABR/PO-token
   rejection, not fixed); audible audio.

See [`../HANDOFF.md`](../HANDOFF.md) for the current release record and
[`HISTORY.md`](HISTORY.md) for the detailed bring-up log.
