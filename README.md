# AERA Recovery for Xiaomi Redmi 10 (selene)

An AERA (Android 16) device tree for the **Xiaomi Redmi 10 / Redmi 10 Prime**
(codename `selene` / `selenes`), shipped as a **boot image** — selene has no
recovery partition, so recovery lives in `boot`.

Maintainer: **Blu** (`@realblu`; `AERA_MAINTAINER="Blu"` in `vendorsetup.sh`,
inside the selected-device guard).

```
Device      Xiaomi Redmi 10 (selene)
SoC         MediaTek MT6768 / Helio G88
CPU         arm64, 2x Cortex-A75 + 6x Cortex-A55
Display     1080 x 2400, 440 dpi, fbdev (no DRM)
Kernel      4.19.325 (creativchic prebuilt, boot.img, LineageOS 24 only); 4.14.357 (boot-4.14.img, stock MIUI 14 only)
Slots       A/B + virtual A/B
Partitions  dynamic (super: system, vendor, product)
Recovery    recovery-as-boot (no recovery partition; flash the boot image)
Crypto      FBE v2 + metadata encryption (keymaster 4.1 / beanpod)
Vendor      Staged from super — verified on LineageOS 24 (Android 17) with boot.img and stock MIUI 14 (Android 13) with boot-4.14.img
```

## Status

The selene port (AERA 16, build `R1.0`, **Unofficial / Alpha**) builds in
GitHub Actions and boots from one boot-image flash (the image matching your
ROM's lane). It is not an officially supported AERA device: the build status
deliberately remains `Unofficial`.

The release carries one boot image per verified ROM lane:

- `boot.img` — the **4.19.325** (creativchic prebuilt) image for **LineageOS 24**
  (Android 17, SDK 37) and other 4.19-vendor ROMs. Do not use it on stock
  MIUI 14: that lane is `boot-4.14.img` (see *Kernel and vendor*).
- `boot-4.14.img` — the same AERA ramdisk paired with a 4.14.357 kernel
  (LittleSpammyMailman prebuilt) and the stock MIUI 14 device tree, for
  **stock MIUI 14 only**. Do not flash it on LineageOS 24: that vendor is a
  4.19 vendor and its r32p1 userspace rejects the 4.14 kernel's older Mali DDK
  (`user 11.31, kernel 11.27`).

Current release: [`aera-selene-53133729492`](https://github.com/GlitchedBlue/android_device_xiaomi_selene-AERA/releases/tag/aera-selene-53133729492)
— `boot.img` `67,108,864` bytes, sha256 `3ce834276dc7d58a8accb6fd9fcfc75eaaacef3b3d3e6ca2f2135043ce6be5f8`; `boot-4.14.img`
`67,108,864` bytes, sha256 `0a49ade6068f90015e4b727f32b263fbfe21bbc9da5eaa280a74fea72f92a45d`;
`AERA-R1.0-Alpha-Unofficial-selene.zip` `56,778,778` bytes, sha256
`625a303ce936496ae82b0d35580b6600f6b30c9fea55226f1f993782e88a40fc`.
The community announcement lists these assets as `boot-4.19.img` (release
asset `boot.img`), `boot-4.14.img`, and `recovery.zip` (release asset
`AERA-R1.0-Alpha-Unofficial-selene.zip`).

This release ships the runtime compression from `a5493b4` (2026-12-30), which
leaves headroom for AnyKernel3 kernels (see *Runtime compression and
AnyKernel3 kernels*), and the Mali Browser backend (see *Browser Mali
integration*). The previous release `aera-selene-52770356540` predates the
Browser Mali backend. Earlier releases remain untouched.

| Area | State |
| --- | --- |
| Device tree structure | Done |
| BoardConfig / product makefiles | Done |
| Kernel / DTB / DTBO prebuilts | creativchic 4.19.325 (LineageOS 24 lane, `boot.img`) + LittleSpammyMailman 4.14.357 (MIUI 14 lane, `boot-4.14.img`) |
| MTK recovery HALs (keymaster, gatekeeper, TEE) | From the PBRP selene tree |
| Compile | **Works** — GitHub Actions; release `aera-selene-<run id>` |
| Boot / UI / touch | **Works** — tested on `boot_a` |
| FBE decryption | **Works** — verified on clean-flashed LineageOS 24 with `boot.img` and on stock MIUI 14 with `boot-4.14.img`; PIN unlock verified on stock MIUI during bring-up |
| Backup / restore / zip install | **Works** — verified during bring-up; release ZIP install re-verified on LineageOS 24 (release `aera-selene-52770356540`) |
| GPU acceleration | **Works on both 4.19 and 4.14 (Mali-G52 MC2 / HWC2)** — zero-copy on LineageOS 24 with `boot.img` (4.19); CPU-readback fallback on stock MIUI 14 with `boot-4.14.img` (4.14) |
| MTP | **Works** — FunctionFS (`ffs.mtp`), no kernel `f_mtp` needed |
| exFAT MicroSD | **Works** — kernel `exfat` driver; `exfat-fuse` is broken on this kernel |
| WiFi | **Works — scan + supplicant verified on both kernels** — MTK connsys bring-up + AERA's own `wpa_supplicant`; LineageOS 24 with `boot.img` (`wpa_cli` PONG/scan) and stock MIUI 14 with `boot-4.14.img` (AERA WiFi RPC/UI: enabled, scanned networks); bring-up DHCP/ping/DNS/HTTP; full release connection matrix still open |
| Screenshots | **Works** — captured from the HWC2 client target, not the software canvas |
| Dual boot | **Works** — the lane image boots the ROM normally and AERA on recovery request: LineageOS 24 with `boot.img`; stock MIUI 14 with `boot-4.14.img` (first boot after a fresh MIUI data wipe may need a second boot) |
| Audio | **Not implemented** — AERA's silent fallback only; no audible playback (see *Audio*) |
| Mobile data | **Not enabled** — intentional; WiFi is the only network path |
| Browser | **Works via Mali GPU; long-form YouTube limited** — release `aera-selene-53133729492` on LineageOS 24 + `boot.img`: fresh runtime on relaunch, clean jail, `m.youtube.com` rendered with `WPEWebProcess` using the phone's `libGLES_mali.so`/`/dev/mali0`; a touched video played to ~1:00, then YouTube stopped it with "Something went wrong" (server-side ~60 s SABR/PO-token rejection, see *Known limitations*). Short clips and direct `<video>` work; audio is the silent fallback; Browser untested on the stock MIUI 14 lane |

### Verified on the device

Verified across the bring-up builds, on the 2026-12-27 boot-only image
(`52135854078`), on the 2026-12-29 boot-HAL/data fix builds (`52519926371`),
on releases `aera-selene-52547518639` and `aera-selene-52770356540`, and on
the current release `aera-selene-53133729492` (`boot.img` on LineageOS 24;
the current `boot-4.14.img` and installer ZIP were not re-flashed in that
pass). Unless a date is named, the item is prior bring-up evidence and not a
fresh re-test of every release artifact.

- **LineageOS 24 (Android 17, SDK 37) with `boot.img` (4.19), 2026-12-29:**
  flashed `boot.img` to `boot_a` and booted Android normally; `adb reboot
  recovery` / `fastboot reboot recovery` enters AERA. Kernel
  `4.19.325-cip136-st20-dieD`; ROM vendor/system staged from `super` (1311
  libs) and the ROM's SDK 37 `libc++.so` kept; boot-control HAL `running`;
  `/data` decrypted and mounted (`dm-6` f2fs 47 GB); GPU log
  `Mali HWC2 GPU ready: Mali-G52 MC2; 2 shared buffers without readback; native
  fence disabled`; AERA Home rendered (screenshot
  `exp-419-los24-52547518639.png`).
- **Release ZIP installer on LineageOS 24, 2026-12-29:**
  `AERA-R1.0-Alpha-Unofficial-selene.zip` installed on-device with `aera flash`
  (`Finished installing AERA!`, exit 0), patched `boot_a`/`boot_b`, and booted
  AERA with the same kernel, boot HAL and zero-copy GPU.
- **Release `aera-selene-53133729492` (Mali Browser backend), 2027-01-01:**
  `boot.img` (`3ce83427…`) flashed to `boot_a` on LineageOS 24 (rollback
  backup matched pre-flash `boot_a`; readback matched) and booted AERA
  (`ro.build.date.utc_aera=1798807540`). Mali Browser properties,
  `/gpu/browser-lib64/libGLES_mali.so`, `/sbin/aera-browser-mali`, `/dev/mali0`,
  `/dev/ion` and `/system/bin/aera-browser-jail` (`fd6143e3…`) verified. After
  clearing recents and relaunching AERA Browser, a fresh `/tmp/aera-web-*`
  runtime extracted (clean worker `192d4c85…`), `https://m.youtube.com/`
  rendered, and `WPEWebProcess` mapped the runtime's `libGLES_mali.so`,
  `/usr/lib/mali/libEGL.so.1.0.0` and `/dev/mali0` (Mali GPU rendering). With a
  touch, "Crab Rave" (3:13) played and rendered frames to about 1:00, then
  stopped with YouTube's "Something went wrong" message (the long-form
  limitation below). The release `boot-4.14.img` and installer ZIP were not
  re-flashed during this pass; earlier releases were left untouched.
- **Release `aera-selene-52770356540` (runtime compression), 2026-12-30:**
  `boot.img` (`42279d49…`) booted AERA on dieD `4.19.325` over LineageOS 24
  (`AERA runtime: unpacked successfully in 4190 ms`), zero-copy GPU, `/data`
  `dm-6` f2fs, ADB, stock `dtbo_a`; normal LineageOS 24 boot worked.
  `boot-4.14.img` (`0876f8fb…`) booted AERA on
  `4.14.357+17-LittleSpammyMailman-2026.8.30-r #26` with runtime unpacked in
  2540 ms, `/data` mounted and ADB, plus the expected LineageOS 24 GPU DDK
  mismatch (`user 11.31, kernel 11.27`); the stock MIUI 14 lane was not
  re-tested with this exact CI artifact. The release ZIP
  (`15fe1d29…`) installed on-device with `aera --timeout 300 flash`
  (`Finished installing AERA!`, exit 0), patched `boot_a`/`boot_b`, left
  `dtbo_a` stock, and booted AERA (runtime 4180 ms, zero-copy GPU, `/data`,
  ADB). The LittleSpammyMailman 4.19.325 AK3 ZIP (`c2eae50c…`, kernel only, no
  `dtbo`) flashed through AERA on the release `boot.img` repacked `boot_a` to
  `96bcb3e2…` (kernel 13,906,430, ramdisk 43,730,504, recovery_dtbo 278,528,
  dtb 145,796; 58,066,944 bytes / 55.38 MiB, 8.62 MiB free), left `dtbo_a`
  unchanged, and booted AERA on `4.19.325-cip136-st20-LittleSpammyMailman-2026.11-l24
  #8` (runtime 4910 ms, zero-copy GPU, `/data` `dm-6` f2fs, ADB).
- **Runtime compression local test images, 2026-12-30 (`a5493b4`):**
  packed 4.19 test image (`5095c8c8…`, dieD 4.19.325) booted on LineageOS 24:
  `AERA runtime: unpacked successfully in 4720 ms`, `/data` `dm-6` f2fs 47 GB,
  zero-copy GPU, ADB. Packed 4.14 test image (`8ee2acb4…`) booted on stock
  MIUI 14 with ADB, runtime unpacked and storage mounted. The LittleSpammyMailman
  4.19.325 AK3 ZIP (`c2eae50c…`, kernel only, no `dtbo`) flashed through AERA
  on the packed 4.19 image repacked `boot_a` to `c65a5626…` (kernel 13,906,430,
  ramdisk 43,730,223, recovery_dtbo 278,528, dtb 145,796; 58,066,944 bytes /
  55.38 MiB, 8.62 MiB free), left `dtbo_a` unchanged, and booted AERA on
  `4.19.325-cip136-st20-LittleSpammyMailman-2026.11-l24 #8` with runtime
  unpacked in 3360 ms, zero-copy GPU, `/data` `dm-6` f2fs and ADB; normal
  LineageOS 24 boot also worked.
- **WiFi on LineageOS 24 with `boot.img`, 2026-12-29:** `wlan0` registered,
  `wpa_supplicant` running, `/tmp/recovery/sockets/wlan0` answers `PONG`,
  `status` is `DISCONNECTED` (no saved network), `scan` returns `OK` and APs.
  The stale socket in `/data/vendor/wifi/wpa/sockets` from Android does not
  affect AERA because its supplicant listens in `/tmp/recovery/sockets`.
- **Stock MIUI 14 (`V14.0.7.0.TKUMIXM`, Android 13, SDK 33) with
  `boot-4.14.img` (4.14), 2026-12-29:** flashed to `boot_a`; kernel
  `4.14.357+17-LittleSpammyMailman-2026.8.30-r`, boot-control HAL `running`,
  `/data` decrypted and mounted (`dm-8` f2fs, `checkpoint_merge`), ROM staged
  1341 libs, GPU CPU-readback (`Mali HWC2 GPU ready (CPU readback): Mali-G52;
  2 scanout buffers, 1080x2400, EGL 1.4`), audio silent fallback only, AERA Home
  rendered (screenshot `exp-414-miui-52547518639.png`). Normal MIUI boot works
  on initialized `/data` (host enumerated MTP at ~80 s, stable past 150 s; USB
  debugging was off so no ADB). On freshly wiped data the first normal boot
  fell back to recovery (`keystore2 generateKey ... -67`, `BootMonitor`) while
  MIUI created its encryption metadata; the next boot reached MIUI.
- **WiFi on stock MIUI 14 with `boot-4.14.img`, 2026-12-29:** `wlan0`
  registered, `wpa_supplicant` running, `/tmp/recovery/sockets/wlan0` present,
  fresh-`/data` socket dirs created (`wifi:wifi`, `0770`), and AERA's WiFi
  RPC/UI reports `enabled yes`, `state enabled` and scanned networks
  (`aera wifi status`). Manual `wpa_cli ping` is not the verified MIUI path (it
  returned `Permission denied` on MIUI in testing); use the UI/RPC.
- **Lane mismatches (not supported):** `boot.img` (4.19) on stock MIUI 14 —
  normal MIUI boot fails because MIUI's fstab passes `checkpoint_merge`, which
  4.19.325 rejects (`F2FS-fs ... Unrecognized mount option "checkpoint_merge"`),
  vold cannot mount `/data` and the boot falls to Rescue Party/recovery; use
  `boot-4.14.img` on MIUI 14. `boot-4.14.img` on LineageOS 24 — the kernel
  boots and `/data` mounts, but GPU init fails (`uku_open ... user 11.31,
  kernel 11.27`); use `boot.img` there.
- boots straight to the AERA UI; touch, terminal and file manager work;
- `/data` decrypts with the PIN (`I:Is encrypted, do decrypt page first` →
  decrypt page → PIN accepted → `/data` mounted rw); `/data/recovery/AERA`
  exists and early settings use `/data/recovery` as their root;
- backup produces a real `boot.emmc.win` (64 MB) plus `.sha2` and
  `recovery.log`; zip install returns `{"code":0}` and the zip's own success
  marker;
- the MTK boot-control HAL stays up (`init.svc.boot-hal-1-2` → `running`), so
  slot and wipe operations work;
- the UI is composited on the Mali GPU: `/dev/mali0` open in the recovery
  process, `libGLES_mali.so` mapped, composer in-process, 12-24 fps while
  touching the screen;
- **boot-only GPU, 2026-12-27:** with `/gpu-rescue/aera-gpu` renamed away and
  the device cold-rebooted, the recovery process loaded the ROM's vendor and
  system through loop mounts, reported `Mali HWC2 GPU ready` and zero-copy
  EGL/LVGL, and had zero `/gpu-rescue` mappings (details below);
- battery charging, input events and `/data` (dm-6 f2fs, 47 GB with ~23 GB
  free) were checked on the 2026-12-27 boot-only image;
- MTP enumerates as `USB\VID_2717&PID_FF48` (WPD device "Redmi 10"); Explorer
  shows *Internal Storage* and *MicroSD*, and a file copied from Windows landed
  in `/data/media/0` with matching contents;
- the MicroSD card mounts with the kernel exFAT driver (`/sdcard1` is
  `type exfat`, not `fuseblk`) and reads a 2.2 MB JPEG at ~12 MB/s;
- USB mass storage works.

### MTP and exFAT

Both problems looked like kernel gaps and neither was one.

**MTP** is FunctionFS, not the kernel `f_mtp` function. Neither the stock 4.14
nor the dieD 4.19 kernel has `CONFIG_USB_F_MTP`, but both have
`CONFIG_USB_CONFIGFS_F_FS`, and AERA's MTP server already prefers
`/dev/usb-ffs/mtp/ep0` over `/dev/mtp_usb`. `init.recovery.usb.rc` therefore
mounts a `functionfs` instance named `mtp`, links `ffs.mtp` into
`configs/b.1/f1`, and advertises the Xiaomi VID/PID `0x2717`/`0xff48`. No kernel
change was needed; the 4.14 idea was a dead end.

**exFAT** was the opposite: the kernel driver works and the userspace one does
not. `exfat-fuse` mounts and lists directories, but every read returns zero
bytes on this kernel (`head -c 64 | wc -c` → 33, `dd` → 0 bytes), so Windows
MTP copies of card files failed with `0x80040005`. `CONFIG_EXFAT_FS` is built
into the dieD kernel, and `mount -t exfat` reads and writes correctly, so the
tree sets `TW_NO_EXFAT_FUSE := true` and `partition.cpp` calls `mount(2)`
directly. Note that `AERA_INCLUDE_FUSE_EXFAT` is a **no-op** — nothing in the
AERA 16 recovery tree reads it; `TW_NO_EXFAT_FUSE` is the real switch.

### WiFi

WiFi is the MediaTek connsys combo, and the kernel already has it: the dieD
4.19 kernel sets `CONFIG_MTK_COMBO_WIFI=y` and `CONFIG_WLAN_DRV_BUILD_IN=y`, the
platform device `18000000.wifi` is in the DTB, and the driver binds as soon as
the connectivity SoC is powered. What was missing was the userspace power
sequence, which nothing in recovery runs:

```
wmt_loader     powers the connectivity SoC, creates /dev/stpwmt
wmt_launcher   downloads the ROM patch, runs calibration, keeps STP alive
/dev/wmtWifi   writing 1 makes the WLAN driver register wlan0
```

`system/bin/aera-wlan-up.sh` runs that once at boot as a background oneshot, so
a tap on *Start WLAN* only has to do `ifconfig wlan0 up` and start
`wpa_supplicant` inside `wlan.cpp`'s 20 s window.

Four defects, each of which failed silently:

1. **Missing connsys firmware.** The ramdisk only had the WIFI and patch-MCU
   blobs. Without `soc1_0_ram_bt_1a_1_hdr.bin` and
   `soc1_0_ram_mcu_1a_1_hdr.bin` (and `BT_FW.cfg` / `wifi.cfg`, which the
   launcher reads next to them) the patch download never completes: the SoC
   stays at `CPUPCR 0x00000000` and every STP receive times out. All four are
   copied from the stock vendor's `/firmware`, unmodified.
2. **Wrong readiness signal.** `vendor.connsys.driver.ready` is already `yes` at
   boot, so powering WLAN on at that point injects a WMT command into the STP
   stream `wmt_launcher` is still using. The core asserts
   (`wmt_core_trigger_assert: Send Assert command !`) and every later
   `WIFI_write` fails with `WMT turn on WIFI fail!` until reboot. The script
   waits for the launcher's own `Calibration end` line in dmesg instead.
3. **`wpa_supplicant` pointed at a file that does not exist.** The service used
   `/vendor/bin/hw/wpa_supplicant`; AERA builds its own into `/system/bin`.
   `wlan.cpp` waits for `/tmp/recovery/sockets/wlan0` and a PING/PONG, which is
   exactly where `ctrl_interface=wlan0` puts the socket once `-O` points there.
4. **Fresh `/data` had no client socket directory.** `wpa_cli`/`wpa_ctrl`
   clients bind their own local control socket under
   `/data/vendor/wifi/wpa/sockets`. On a freshly formatted `/data` that
   directory does not exist until Android has booted once, so the client failed
   with `Failed to connect to non-global ctrl_ifname: wlan0 error: No such file
   or directory` even though the supplicant was listening in
   `/tmp/recovery/sockets/wlan0`. `aera-wlan-up.sh` now creates
   `/data/vendor/wifi/wpa/sockets` and `/data/misc/wifi/sockets`
   (`wifi:wifi`, `0770`) before starting `wpa_supplicant`.

Verified on the device: `wlan0` UP, `wpa_cli ping` → `PONG`, scan returns APs,
DHCP lease, `ping 8.8.8.8`, DNS resolution and an HTTP fetch through a phone
hotspot (bring-up build). 5 GHz is supported (25 channels advertised).
WPA3/SAE is untested and not in the driver's advertised `key_mgmt` list, so
WPA3-only networks may fail; WPA2-PSK works.

On the 2026-12-27 boot-only image the connection state was checked with no
saved networks: calibration completed, `wlan0` registered, `wpa_supplicant` was
running, the control socket answered `PONG`, and `wpa_cli scan` returned 6 APs.
On clean-flashed LineageOS 24 with the 4.19 image (releases `52519926371` and
`aera-selene-52547518639`) the same check returned `PONG`,
`wpa_state=DISCONNECTED` and scan results after `setprop sys.aera.wlan.up 1`.
On stock MIUI 14 with `boot-4.14.img` (release `52547518639`) AERA's WiFi
RPC/UI is the verified path: after bringing `wlan0` up, `aera wifi status`
reports `enabled yes`, `state enabled` and the scanned networks, the fresh-data
socket directories are created automatically, and `wpa_supplicant` is running
with `/tmp/recovery/sockets/wlan0` present. Manual `wpa_cli ping` returned
`Permission denied` on MIUI and `aera wifi scan` printed nothing there (the
status output still listed networks); do not use `wpa_cli` as the MIUI test.
Not yet re-tested on a release build: saved-network auto-connect after reboot,
manual join, off/on/off/on, disconnect/reconnect, MAC stability across boots,
Unicode SSIDs and symbol passwords, and Android WiFi after leaving recovery.
Those are listed as release-test gaps in [`docs/BRINGUP.md`](docs/BRINGUP.md).

Mobile data does not work: there is no RIL/netd/telephony stack in recovery, so
the `ccmni*` interfaces cannot be dialled. This is deliberate — the tree leaves
`AERA_ENABLE_MOBILE_DATA` unset and ships no `aera-cellular-provider`.

### Audio

**This release has no audible audio.** That is AERA's supported optional
no-audio path, not a crash, and the UI/browser remain usable through the silent
bridge. AERA's wiki explicitly treats sound as an optional bring-up milestone;
a device without working sound must not lose browsing because the audio stack
is missing.

Checked on the device on 2026-12-27 and rechecked on 2026-12-29 (LineageOS 24
with `boot.img` and stock MIUI 14 with `boot-4.14.img`):

- the kernel exposes an ALSA card: `/proc/asound/cards` shows `mt6768-mt6358`,
  with `/dev/snd/controlC0` and `pcmC0D*` present;
- the ramdisk ships only `aera-audio-null-bridge` and `aera-artillery-audio`;
  `aera-audio-bridge` and `aera-audio-bootstrap` are **not** built or shipped;
- starting `aera-audio-null-bridge --browser-audio` logs
  `AERA audio: using silent fallback` and opens only its socket; the volume
  file defaults to `30`;
- `aera-artillery-audio` exits 0 because the device bridge is absent;
- the stock vendor has the 32-bit `audio.primary.mt6768.so`, the 64-bit
  `audio.primary.default.so` and `libtinyalsa.so`, but no AERA bridge, mixer
  path or policy integration was built for selene.

Enabling sound later needs a compatible AERA audio bridge/bootstrap, vendor
audio HAL mixer paths and policy/firmware dependencies, plus playback tests in
the browser and Artillery and a normal Android audio check after leaving
recovery.

### Kernel and vendor: what is actually required

AERA itself is kernel-agnostic, but GPU acceleration and WiFi depend on what
the kernel provides. Measured from the kernels and configs, not from
documentation:

| | stock 4.14.186 | `boot-4.14.img` (4.14.357) | `boot.img` (4.19.325) |
| --- | --- | --- | --- |
| AERA boots | yes | yes | yes |
| MTP / exFAT SD / screenshots | yes | yes | yes |
| **GPU** | **no** — Mali r26p0 (UK 11.27) vs the r32p1 (UK 11.31) userspace | **stock MIUI 14 only** — r26p0 matches MIUI's r26p0-era userspace; CPU-readback fallback, no zero-copy | **LineageOS 24 only** — r32p1 (UK 11.38) matches the LineageOS 24 r32p1 (UK 11.31) userspace; zero-copy. Not supported on stock MIUI 14 |
| **WiFi** | **no** — no `CONFIG_WLAN_DRV_BUILD_IN`; driver is a module and the ROM has no `.ko` | yes on stock MIUI 14 (in-tree `gen4m`; verified via AERA WiFi RPC/UI) | yes on LineageOS 24 (in-tree, `CONFIG_WLAN_DRV_BUILD_IN=y`; verified via `wpa_cli`) |
| Lane | reference only | **stock MIUI 14 only** | **LineageOS 24 / 4.19 vendors** |

`boot-4.14.img` is the **stock MIUI 14 lane** (LittleSpammyMailman 4.14.357
kernel + stock MIUI 14 device tree). Verified on stock MIUI 14
`V14.0.7.0.TKUMIXM` (Android 13): AERA recovery, `/data` (`dm-8` f2fs with
`checkpoint_merge`), boot HAL, WiFi RPC/UI, CPU-readback GPU, and normal MIUI
boot on initialized data. It is **not** for LineageOS 24 or any 4.19 vendor: on
the LOS24 vendor the 4.14.357 kernel boots and `/data` mounts, but the GPU
fails (`eglInitialize failed`, `uku_open: ... user 11.31, kernel 11.27`)
because LOS24 ships the r32p1 userspace and the 4.14 kernel's DDK is r26p0.
The 4.14 lane renders through a CPU readback copy (one ~10.4 MB copy per frame
at 1080×2400) instead of zero-copy. On freshly wiped `/data`, the first normal
MIUI boot with this image fell back to recovery (`keystore2 generateKey ...
-67`, `BootMonitor`) while MIUI created its encryption metadata; the next boot
succeeded.

`boot.img` is the **LineageOS 24 lane** (kernel string
`4.19.325-cip136-st20-dieD`, prebuilt from creativchic) and works on
clean-flashed LineageOS 24 (Android 17, SDK 37). **Do not use it on stock
MIUI 14**: MIUI's `fstab.mt6768` mounts `/data` with `checkpoint_merge`, which
4.19.325 rejects (`F2FS-fs (dm-36): Unrecognized mount option
"checkpoint_merge" or missing value`), so vold cannot mount `/data`, the boot
falls to Rescue Party/recovery, and the GPU falls back to CPU readback; the
MIUI 14 lane is `boot-4.14.img`. The vendor is not the variable: the GPU path
uses the **phone's own ROM vendor and system files**, byte for byte, and
nothing in the vendor is patched or replaced. A single boot-image flash is all
that is needed: at `on post-fs` the boot script reads the LP metadata at the
head of `super`, loop-mounts the `vendor<slot>` and `system<slot>` extents
read-only at `/gpu/stock-vendor` and `/gpu/stock-system`, and links their
libraries into `/gpu/lib64`. The one non-stock file is `gralloc.mt6768.so`,
which the vendor does not ship at all — selene's vendors have gralloc4, not
gralloc1 — and it is the gralloc1 shim, built as `libaera_gralloc1`, embedded
in the ramdisk at `/sbin/gralloc.mt6768.so`, and copied to `/gpu/lib64/hw` at
boot. The old `rescue`-partition blob store is only a fallback if `super`
cannot be parsed or mounted. Verified on 2026-12-27 with the blob store renamed
away: the UI came up on `Mali-G52 MC2` through the ROM loop mounts with nothing
loaded from `/gpu-rescue`.

Newer ROM vendors need three extra pieces, all handled by the tree: the ROM's
`libc++.so` is kept when the ROM's SDK is newer than AERA's (SDK 37 > 36); a
ROM that lacks `android.hardware.boot@1.0-impl-1.2-mtkimpl.so` under
`/vendor/lib64/hw` gets AERA's staged there via `/gpu/lib64/hw`, with the boot
HAL `.rc` resolving `/system/lib64` before `/vendor/lib64`; and `/metadata` is
mounted from the real `md_udc` partition. The HIDL boot-service wait is bounded
so a missing boot HAL cannot wedge the `/data` mount.

The earlier stock-4.14 analysis (why the stock kernel cannot do GPU/WiFi, and
what a 4.14 port would need) is in [`docs/KERNEL-4.14.md`](docs/KERNEL-4.14.md).

### Dual boot: AERA and the system from one image

Both release images are built this way, so each lane image can be flashed as a
drop-in replacement for the ROM's boot image: boot normally and the ROM comes
up, ask for recovery and AERA does.

One boot image holds both. `boot_a` carries the system's kernel and a hybrid
ramdisk: AERA's recovery ramdisk at the root, and the system's
`/first_stage_ramdisk` (fstab plus `e2fsck`) alongside it.

The handoff is stock AOSP behaviour, not a patch. When the bootloader is **not**
asking for recovery, init bind-mounts `/first_stage_ramdisk` over `/`, mounts
the real `/system` from there, and execs the system's own `/system/bin/init`
second stage — so the ROM runs with its own init, its own rc files and its own
properties. When the bootloader *is* asking for recovery
(`androidboot.mode=recovery`, set by `adb reboot recovery`,
`fastboot reboot recovery`, or the key combo), no bind mount happens and AERA
runs from the ramdisk root as usual. `fastboot reboot recovery` does work on
this bootloader.

Two things decide whether this works, and both cost a bootloop to learn:

1. **The first-stage fstab must be the system's, not AERA's.** AERA's fstab is a
   recovery fstab: `avb=vbmeta_system`, `avb_keys=/avb/q-g`, ext4 only. The
   system's is hand-tuned for selene — erofs first, ext4 second, no AVB — which
   is what lets first-stage fs_mgr mount HyperOS (erofs) and MIUI (ext4) alike.
2. **A boot v2 header stores no DTB offset.** The DTB always follows the second
   stage and the recovery DTBO, each page aligned. Deriving it from
   `recovery_dtbo_offset` is wrong whenever that field is 0 — which it is for the
   system's image, since it has no recovery DTBO. The result is the boot header
   itself (magic `414e4452`, "ANDR") written into the DTB slot, and then nothing
   boots at all: no system, no recovery, just a loop. Assert the DTB magic
   (`d00dfeed`) when repacking.

### Runtime compression and AnyKernel3 kernels

Sizes are the other constraint. The recovery runtime is packed into
`aera-runtime.tar.xz` (`AERA_USE_EXTREME_COMPRESSION := 1`) and unpacked from
early-init by the static BusyBox, while the bootstrap closure (init, recovery,
ADB, linker libraries, BusyBox) stays directly in the outer ramdisk. The outer
ramdisk remains gzip because the stock 4.14 kernel only has `CONFIG_RD_GZIP`,
so the xz payload is unpacked by userspace, not the kernel.

The published release ramdisk shrank from 53,771,036 to 43,869,695 bytes
(-9,901,341 bytes / 9.44 MiB); the local packed test ramdisk was 43,727,094
bytes (-10,043,942 bytes / 9.58 MiB). In release `aera-selene-52770356540`,
image content is 56,682,496 bytes (54.06 MiB, 9.94 MiB free) for the 4.19
`boot.img` and 55,369,728 bytes (52.80 MiB, 11.20 MiB free) for the 4.14
`boot-4.14.img`, leaving room for kernels up to about 21.75 MiB (4.19) /
22.03 MiB (4.14). The tested LittleSpammyMailman 4.19 AnyKernel3 ZIP repacked
the release `boot_a` to 58,066,944 bytes (55.38 MiB, 8.62 MiB free). Unpacking
adds about 2.5–4.9 s to early boot (`AERA runtime: unpacked successfully in ...
ms`).

AnyKernel3 packages that include a `dtbo` file overwrite `dtbo_a`. Only flash
a package whose `dtbo` matches your phone's stock `dtbo`; otherwise use a
kernel-only package, or restore the stock `dtbo` image if the phone does not
boot.

Verified on the device: on LineageOS 24 with `boot.img` normal boot reaches the
ROM and `adb reboot recovery` / `fastboot reboot recovery` comes up with
`ro.boot.mode=recovery` and `init.svc.recovery=running`. On stock MIUI 14 with
`boot-4.14.img` normal boot reaches MIUI on initialized `/data`; after a clean
wipe of `userdata`/`md_udc`/`metadata` the first normal boot fell back to
recovery (`BootMonitor`) while MIUI created its encryption metadata, and the
next boot reached MIUI. AERA keeps its GPU stack, exFAT SD, MTP and WLAN in
the hybrid.

One diagnostic that does **not** work on this kernel: pstore. The ramoops
console region is full (262132 of 262144 bytes) and this kernel's ramoops has no
erase support, so `rm /sys/fs/pstore/*` only removes the entries — the region is
never zeroed and the same old record is re-exported on every boot. A failed boot
leaves no new log there. Reproduce failures by eye, or add your own logging.

### Known limitations

- **No audio.** Only AERA's silent fallback is shipped and `aera-audio-bridge`
  is not built. See *Audio* above.
- **Mobile data is not implemented.** The `ccmni*` interfaces exist, but there
  is no RIL, netd, telephony stack or `aera-cellular-provider`. WiFi is the only
  network path. `AERA_ENABLE_MOBILE_DATA` is deliberately left unset.
- **Browser: Mali rendering and short video work; long-form YouTube stops
  after ~60 s.** Verified on LineageOS 24 + `boot.img` (release
  `aera-selene-53133729492`): the Browser UI and mobile YouTube render on the
  Mali GPU, and a touched video plays and renders frames to about 1:00 (Crab
  Rave, 3:13) before YouTube stops it with "Something went wrong". Captured
  `videoplayback` SABR traffic shows `STREAM_PROTECTION_STATUS` status 3 after
  roughly 5–6 MB and ~145-byte rejections while the PO token
  (`streamerContext` field 2) rotates per request; headed Edge receives a
  stable token and plays on, while headless Edge (with or without GPU)
  behaves like WPE. The runtime has no WebGL context backend (enabling the
  WebGL setting still yields no context); disabling MSE and a Safari user
  agent did not change it. Audio is the silent fallback. The stock MIUI 14
  lane has not been Browser-tested.
- **Only boot slot `_a` is tested on hardware.** The boot script derives the
  slot suffix and handles `_b` in code, but `vendor_b`/`system_b` has not been
  booted. Flash `boot_a`, keep a rollback image, and treat `_b` as untested.
- **Boot-only GPU expects the ROM's own vendor/system inside `super`.** It
  parses LP metadata and loop-mounts `vendor<slot>`/`system<slot>` read-only.
  Clean-flashed LineageOS 24 with `boot.img` (4.19) and stock MIUI 14
  `V14.0.7.0.TKUMIXM` with `boot-4.14.img` (4.14) are verified. Other
  custom-ROM `super` layouts are untested. If `super` cannot be parsed or those
  images lack `libGLES_mali.so`/`libnativewindow.so`, a clean device has no
  blob-store fallback and AERA stays on the software renderer.
- **Lane mismatch is unsupported.** `boot.img` (4.19) is for LineageOS 24 /
  4.19 vendors only; on stock MIUI 14 normal boot fails (`checkpoint_merge`
  rejected by 4.19.325) and the GPU falls back to CPU readback. `boot-4.14.img`
  is for stock MIUI 14 only; on LineageOS 24 the GPU fails with the DDK version
  mismatch (`user 11.31, kernel 11.27`).
- **AnyKernel3 packages with a `dtbo` can break boot.** A package's `dtbo`
  overwrites `dtbo_a`; if it does not match the phone's stock `dtbo`, the phone
  can hang with no USB/ADB. Keep the stock `dtbo` image from the matching ROM
  and restore it via `fastboot flash dtbo_a` (or mtkclient) if needed.
  Kernel-only packages leave `dtbo_a` untouched.
- **Runtime unpack adds ~3.4–4.8 s** to recovery early boot (`AERA runtime:
  unpacked successfully in ... ms`); the payload is unpacked from
  `/aera-runtime.tar.xz` on every recovery boot.
- **WiFi release-test gaps.** WPA3/SAE is untested and absent from the driver's
  advertised `key_mgmt`; WPA3-only networks may fail. WPA2-PSK and
  DHCP/ping/DNS/HTTP were verified on the bring-up build; `wpa_cli` scan/PONG
  were verified on clean-flashed LineageOS 24 with `boot.img`; on stock MIUI 14
  with `boot-4.14.img` the AERA WiFi RPC/UI (`aera wifi status`) was verified
  and manual `wpa_cli ping` is not a working MIUI path. Saved-network
  auto-connect after reboot, manual join, off/on/off/on, disconnect/reconnect,
  MAC stability, Unicode SSIDs/symbol passwords and Android WiFi after leaving
  recovery are not yet re-tested on the release build.
- **`format-data` fails on MIUI-encrypted `/data`.** `aera format-data --confirm`
  ends with `make_f2fs ... /dev/block/mmcblk0p53 ... Error: In use by the
  system!` while MIUI's `dm-8` mapping is active; `aera wipe data` fails and
  `partition /data unmap` is not a valid command. Not fixed in this release.
- **Fresh MIUI `/data` needs a normal boot first.** On freshly wiped data, let
  MIUI complete one normal boot before using AERA WiFi; the first normal boot
  with `boot-4.14.img` may fall back to recovery (`BootMonitor`) while MIUI
  creates its encryption metadata, and the next boot succeeds.
- **`/sdcard` is empty before user unlock.** While user 0 is encrypted, the
  early settings root is `/data/recovery` (`AERA_SETTINGS_ROOT_DIRECTORY`) and
  `/data/recovery/AERA` exists; the normal shared storage appears after unlock.
  Pre-unlock settings persistence has not been re-verified in the current
  locked-user session.
- **Do not re-enable `exfat-fuse`.** It silently returns zero bytes for every
  read on this kernel, which breaks MTP copies and zip installs from the card.
  The build must keep `TW_NO_EXFAT_FUSE := true`.
- **`aera backup --parts` needs TWRP-style mount points**: `--parts boot` fails
  silently, `--parts /boot` works. The GUI is unaffected.
- **Display metrics are adaptive, not native 1:1.** `BoardConfig.mk` sets
  `AERA_UI_ADAPTIVE_RESOLUTION := true`, `AERA_SCREEN_H := 2400` and
  `AERA_STATUS_H := 100`. AERA converts the 1080-wide theme height to a
  1440×3200 logical canvas and renders it to the physical 1080×2400 panel; the
  `engine initialized at logical 1440x3200 on physical 1080x2400` line is
  expected AERA behaviour, not a driver defect.

### Browser Mali integration

The Browser (signed AERA Browser plugin runtime v1.5.6, unchanged) uses
selene's stock Mali driver through an offscreen EGL bridge instead of software
rendering. CI checks out `apkreader/android_bootable_recovery` branch
`mali-testing` and applies `patches/**` (patch 0006 sets
`WPE_SHELL_MEDIA_DISK_CACHE_PATH=/tmp/cache` in the browser jail).
`.github/workflows/mali-bridge-test.yml` / `tools/build-mali-bridge.sh` build
the pinned offscreen libhybris EGL bridge and the main workflow stages it at
`/sbin/aera-browser-mali`. `device.mk` sets
`ro.aera.browser.mali_libraries=/gpu/browser-lib64`,
`ro.aera.browser.android_sdk=33` and
`ro.aera.browser.mali_bridge=/sbin/aera-browser-mali`, and
`selene-gpu-libraries.sh` stages the ROM's graphics closure as real files in
`/gpu/browser-lib64`.

Verified on release `aera-selene-53133729492` (`boot.img`, LineageOS 24,
2027-01-01): after clearing AERA Browser from recents and relaunching it, a
fresh `/tmp/aera-web-*` runtime was extracted (the jail's clean hash
`fd6143e3ea8419d304db00944f102782c165b6a2e7bb4df621f11a00e7a1f654` was
restored before the test), the mobile YouTube home page rendered, and
`WPEWebProcess` mapped `/gpu/browser-lib64/libGLES_mali.so`,
`/usr/lib/mali/libEGL.so.1.0.0` and `/dev/mali0`. Touching "Crab Rave" (3:13)
on the mobile YouTube page played and rendered video to about 1:00, then
stopped with "Something went wrong. Refresh or try again later."

Audio remains the silent fallback. Long-form YouTube playback is limited by
YouTube's server-side SABR/PO-token check (see *Known limitations*). The stock
MIUI 14 lane (`boot-4.14.img`) has not been Browser-tested.

### GPU acceleration

This tree uses the **boot-only** GPU path on both kernel lanes (`boot.img`
4.19 for LineageOS 24 and `boot-4.14.img` 4.14 for stock MIUI 14). The 4.19
path was verified on 2026-12-27 with run `52135854078` (`bb52160`), and again
on 2026-12-29 on clean-flashed LineageOS 24 with `boot.img` (releases
`52519926371`, `52547518639` and `52770356540`). The recovery process holds `/dev/mali0`
open with Mali timeline fences, maps the ROM's `libGLES_mali.so` and
`hwcomposer.mt6768.so`, and reports `Mali HWC2 GPU ready: Mali-G52 MC2; 2
shared buffers without readback; native fence disabled` plus zero-copy
EGL/LVGL rendering. Zero-copy is verified only on the LineageOS 24 + `boot.img`
lane.

`boot-4.14.img` on stock MIUI 14 uses a CPU-readback path instead (the MIUI 14
lane; 4.19 on MIUI is unsupported and also falls back to readback):
`eglInitialize` works (EGL 1.4) but the 4.14 kernel rejects the dma-buf import
(`dma-buf import 0 failed: 0x300c ... using readback`), so the backend renders
to an offscreen FBO, reads the pixels back and copies the rows into the
mmap'd scanout buffer. On-device log: `Mali HWC2 GPU ready (CPU readback):
Mali-G52; 2 scanout buffers, 1080x2400, EGL 1.4`. `ro.aera.gpu.readback=1`
forces the same path on 4.19 for debugging; do not set it on normal boot.

At `on post-fs`, before the recovery service starts, `selene-gpu-launch.sh`:

1. reads the LP metadata from `/dev/block/by-name/super` and resolves the
   `vendor<slot>`/`system<slot>` linear extents;
2. switches SELinux to Permissive (loop reads under Enforcing fail with
   `I/O error, dev loop0`), then attaches read-only loop devices with
   `losetup -o OFFSET -S SIZE -r` and mounts them at `/gpu/stock-vendor` and
   `/gpu/stock-system`;
3. runs `selene-gpu-libraries.sh` to link the ROM libraries into `/gpu/lib64`
   (1308 entries) and copies the embedded gralloc1 shim from
   `/sbin/gralloc.mt6768.so` to `/gpu/lib64/hw/`.

No blob store, rescue flash or script is needed for this path. The rescue
partition is mounted only as a fallback when `super` parsing/mounting fails. To
prove independence, the blob store was renamed away and the device cold-booted:
`/proc/<recovery>/maps` had zero `/gpu-rescue` entries, and the GPU/Mali messages
were identical. Slot `_a` was tested; see limitations for `_b`.

`device/xiaomi/selene/gralloc1_compat/` supplies the gralloc1 module the Mali
backend calls `gralloc1_open()` for — selene's Android 13 vendor ships only
gralloc4 — by `dlsym`ing MediaTek's exported
`mali_gralloc_buffer_allocate`/`_free`. It is 64-bit only: the 32-bit build
cannot see the 64-bit allocator. The release also contains
`gralloc.mt6768.so` for the rescue-blob-store fallback.

Three older AERA-side defects were fixed in patches and are asserted by the
workflow, because each failed silently: the job never checked out this
repository's patches; HWC display 0 was never connected because the hotplug
callback was lost; and recovery `dlclose()`d the composer after init. Scanout
buffers are imported as dma-bufs (`EGL_EXT_image_dma_buf_import`, fourcc `AB24`)
instead of copied.

If the blob-store fallback is used, its vendor `libc++.so` must be new enough
for vendor `libpower.so` (`_ZNSt3__113__hash_memoryEPKvm`); the older snapshot
lacked it and failed `hwcomposer.mt6768.so` at `RTLD_NOW`. The full chronology is
in [`docs/HISTORY.md`](docs/HISTORY.md). Current status and evidence live in
[`HANDOFF.md`](HANDOFF.md).

## Build

### GitHub Actions (how images are actually produced)

The workflow in [`.github/workflows/build-aera.yml`](.github/workflows/build-aera.yml)
builds on `ubuntu-24.04` with 30 GB of swap and publishes a GitHub release
tagged `aera-selene-<run id>`. Trigger it from *Actions → Build AERA Recovery
(selene) → Run workflow*, target `bootimage`, or push to `aera-16.0` with a
change under `device/**` or the workflow itself (a scheduled run also continues
the chain).

A successful release carries:

- `boot.img` — the 4.19 image for LineageOS 24 / 4.19 vendors (listed as
  `boot-4.19.img` in the community announcement);
  `AERA-R1.0-Alpha-Unofficial-selene.img` is the same image under the build
  product name;
- `boot-4.14.img` — the 4.14 image for stock MIUI 14 only (same AERA ramdisk,
  LittleSpammyMailman (`@sabrinum0`) 4.14.357 kernel and stock MIUI 14 device
  tree);
- `AERA-R1.0-Alpha-Unofficial-selene.zip` — AERA's installer ZIP (listed as
  `recovery.zip` in the community announcement);
- `gralloc.mt6768.so` — the gralloc1 shim for the rescue-blob-store fallback.

`AERA_MAINTAINER="Blu"`, build status, build type and the other shell exports
live in [`device/xiaomi/selene/vendorsetup.sh`](device/xiaomi/selene/vendorsetup.sh)
inside the selected-device guard. Changing it rebuilds the image so the new
maintainer value is compiled into the recovery binary. Documentation-only
commits should include `[skip ci]` in the subject so they do not start another
build.

The repository **must stay public**: a private repo gets a 2 vCPU / 8 GB runner
and Soong is OOM-killed about 48 minutes in.

#### Build cache and runner recipe

None of this is invented here — it is the recipe from two other AERA device
trees, measured on the same manifest and the same runner class (see
[Credits](#credits)):

| piece | what it buys | why it is set this way |
| --- | --- | --- |
| **ccache** | build step 2h06m → 1h28m | Soong on android16 ignores `USE_CCACHE`; the wrapper comes from `CC_WRAPPER` in the environment, which the Build step exports explicitly. Measured **17520/17522 hits (99.99%)** when the sources did not change, 1.1 GB of a 4 GB cap, 1.05 GB archive. The ccache save runs `if: always()` and the source-cache *save* is disabled so the two never fight over the 10 GB free-tier budget |
| **`.repo` source cache** | ~12 min per attempt | restore 18.8 GB in 3m39s + sync 3m46s ≈ 7m30s, against ~20 min cold. It is an 18.8 GB entry and still restores fine — do not "fix" it by trimming the path |
| **zram + 30 GB swapfile** | keeps Soong alive | Soong analysis peaks at ~30 GB live on a 16 GB runner. zram (lz4, ~2.5×) is swapon'd at priority 100 so it fills first and the swapfile only catches what will not compress. The 30 GB swap is what actually survives; `GOMEMLIMIT` does not |
| `GOGC=40` / `GOMEMLIMIT=11GiB` / `GOMAXPROCS=2` | bounds Soong's Go heap | 14 GiB was tried and made no difference — the working set is genuinely ~30 GB |
| `ubuntu-24.04` + slimhub | 145 GB root disk | 22.04 with `easimon/maximize-build-space` pooled down to 84 GB, i.e. it cost space |

Retry comes from outside the job (`schedule:` cron + a `gate` job), because a
failed job cannot restart itself.

### Locally

Inside an AERA Android 16 checkout (~300 GB free, 16–32 GB RAM):

```bash
./build-aera-selene.sh
```

or manually in a fresh shell (set `AERA_BUILD_DEVICE` before sourcing
`envsetup.sh`, as the AERA wiki requires):

```bash
export AERA_BUILD_DEVICE=selene
source build/envsetup.sh
lunch twrp_selene-bp2a-eng

# Join the split kernel prebuilts once (the scripts check size and digests).
device/xiaomi/selene/prebuilt/assemble-kernel.sh
device/xiaomi/selene/prebuilt-414/assemble-kernel.sh

# Build both shims and stage them into recovery/root/sbin before packing,
# exactly as CI does. Without them the boot HAL and GPU shim are missing.
m libaera_boot_trim libaera_gralloc1
# ...copy libaera_boot_trim.so -> recovery/root/sbin/ and the 64-bit
# libaera_gralloc1.so -> recovery/root/sbin/gralloc.mt6768.so (see docs/BUILDING.md)

mka adbd bootimage -j$(nproc --all)
```

`twrp_selene` is the product name inherited from the reference tree; the UI is
AERA. See [`docs/BUILDING.md`](docs/BUILDING.md).

## Flash

Flash the image for your ROM to `boot_a` — **one flash is enough**. No rescue
partition, blob store or extra script needs to be flashed for the GPU path:

```bash
# LineageOS 24 / 4.19-vendor ROMs:
fastboot flash boot_a boot.img
fastboot reboot

# Stock MIUI 14 only:
fastboot flash boot_a boot-4.14.img
fastboot reboot
```

Do **not** flash `boot.img` on stock MIUI 14 (normal boot fails on
`checkpoint_merge`) and do **not** flash `boot-4.14.img` on LineageOS 24 (GPU
fails with the Mali DDK mismatch). Flashing the wrong lane is recoverable by
flashing the right one from fastboot.

Boot slot `_a` is the tested slot; `_b` is untested (use `boot_a`). Both lane
images are dual-boot, so `fastboot reboot` brings up the installed ROM
(LineageOS 24 + `boot.img`; stock MIUI 14 + `boot-4.14.img` on initialized
data — the first boot after a fresh MIUI wipe may land in recovery once, then
boot again). For AERA: `adb reboot recovery`, `fastboot reboot recovery` (works
on this bootloader), or hold **Volume Up** while powering on (or **Volume Up +
Power** from off).

AVB is **not** enforced on this bootloader (`verifiedbootstate=orange`,
`veritymode=disabled`), so the image does not need re-signing. Keep a rollback
copy of your current stock boot image: `fastboot flash boot_a <stock-boot>.img`.
Both images expect the ROM's own `vendor`/`system` inside `super`; LineageOS 24
with `boot.img` and stock MIUI 14 with `boot-4.14.img` are verified, other
custom layouts are untested.

See [`docs/FLASHING.md`](docs/FLASHING.md).

## Three non-obvious fixes this port needs

All are committed and asserted by the workflow, because each one silently
produces a broken image:

1. **ABI shim for the boot-control HAL.** The prebuilt
   `android.hardware.boot@1.0-impl-1.2-mtkimpl.so` imports
   `android::base::Trim(std::string const&)`, which no longer exists in
   Android 16's `libbase`. `bootctl_compat/trim_shim.cpp` provides it as
   `libaera_boot_trim.so`, preloaded **only** into `boot-hal-1-2` from `/sbin`
   (a global `LD_PRELOAD`, or a `/system` path, breaks `getprop`/`sh` as soon as
   a zip mounts `/system`).
2. **VINTF manifest.** The HAL registers 1.0, 1.1 and 1.2, and
   `hwservicemanager` refuses any fqname the vendor manifest does not declare.
   The overlay manifest declares all three; without `@1.2` the HAL is rejected,
   exits, and recovery blocks forever in `IBootControl::getService()`.
3. **The build has to check this repository out.** The GPU patches in
   `patches/bootable/recovery/` are applied to the AERA tree at build time, so
   the job needs a checkout to read them from. It did not have one: the glob was
   empty, `globstar nullglob` made the loop a no-op, and the job reported
   success while shipping a recovery binary with no patches in it — a black
   screen that looked like a driver bug for days. The patch step now hard-fails
   on a missing directory, an empty glob or a count mismatch, and the compiled
   binary is grepped for the patch markers after the build.

## Layout

```
device/xiaomi/selene/
├── Android.bp / Android.mk / AndroidProducts.mk
├── BoardConfig.mk          # MTK, A/B, dynamic partitions, AERA_* flags
├── device.mk               # virtual A/B, VNDK, namespaces, ro.aera.gpu.*
├── twrp_selene.mk          # product definition (twrp_selene)
├── aera_selene.mk          # AERA UI/device options
├── system.prop             # MTK crypto properties
├── vendorsetup.sh          # AERA build environment
├── bootctl_compat/         # the libbase Trim shim
├── gralloc1_compat/        # gralloc1-on-mali_gralloc shim + gralloc1-probe
├── prebuilt/               # Image.gz (shipped split as .00/.01), dtb.img,
│                           # dtbo.img, assemble-kernel.sh
└── recovery/root/          # fstab, twrp.flags, MTK init/HALs, vintf,
                            # scoped boot-HAL .rc, GPU staging scripts
```

## Credits

- **Blu** (`@realblu`) — selene maintainer; device bring-up, boot-only GPU path
  and release packaging
- AERA Recovery Project — device-tree format and recovery source
- [apkreader](https://github.com/apkreader) — stock-driver Mali GPU backend
  (`mali-testing`)
- [AzzyC](https://github.com/AzzyC) (`@invisibazinga`) — [Action-OFRP-Builder](https://github.com/AzzyC/Action-OFRP-Builder).
  The runner recipe this workflow is based on, and the ccache setup that takes
  the build step from 2h06m to 1h28m: `ubuntu-24.04` with its 145 GB root disk,
  slimhub, 30 GB swap, and ccache wired in through `CC_WRAPPER`.
- [ILYESwsa](https://github.com/ILYESwsa) (`@ilyesch_0`) — [pbrp_device_oppo_f11](https://github.com/ILYESwsa/pbrp_device_oppo_f11).
  The `.repo` source-cache measurements (18.8 GB restored in 3m39s, sync 3m46s,
  ~12 min saved per attempt) and the `GOGC` / `GOMEMLIMIT` / `GOMAXPROCS` values
  used here — the same manifest on the same runner class.
- PitchBlackRecoveryProject — selene hardware tree (kernel, HALs, fstab, init)
- [creativchic](https://github.com/creativchic) (`@irealvrdons`) — vendor and the
  4.19.325 kernel prebuilt used by `boot.img` for the LineageOS 24 lane. It is
  the selene kernel with `CONFIG_WLAN_DRV_BUILD_IN` and a Mali DDK new enough
  for the LineageOS 24 r32p1 userspace, which is what makes WiFi and zero-copy
  GPU acceleration possible on that lane.
- LittleSpammyMailman (`@sabrinum0`) — the 4.14.357 kernel prebuilt used by
  `boot-4.14.img`, the stock MIUI 14 lane.
- `@thedadunknown`, `@zelesta7`, `@Fah4d979` and the whole selene community —
  support and feedback
- TeamWin / OrangeFox / LineageOS — upstream recovery work

Current status and evidence are in [`HANDOFF.md`](HANDOFF.md). The AERA wiki
bring-up checklist mapped against this port (including release-test gaps) is in
[`docs/BRINGUP.md`](docs/BRINGUP.md). The long-form history of things learned
the hard way is archived in [`docs/HISTORY.md`](docs/HISTORY.md).
