# AERA Recovery for Xiaomi Redmi 10 (selene)

An AERA (Android 16) device tree for the **Xiaomi Redmi 10 / Redmi 10 Prime**
(codename `selene` / `selenes`), shipped as a **boot image** — selene has no
recovery partition, so recovery lives in `boot`.

Maintainer: **Blu** (`AERA_MAINTAINER="Blu"` in `vendorsetup.sh`, inside the
selected-device guard).

```
Device      Xiaomi Redmi 10 (selene)
SoC         MediaTek MT6768 / Helio G88
CPU         arm64, 2x Cortex-A75 + 6x Cortex-A55
Display     1080 x 2400, 440 dpi, fbdev (no DRM)
Kernel      4.19.325 (creativchic prebuilt, default boot.img); 4.14.357 (boot-4.14.img, stock MIUI only)
Slots       A/B + virtual A/B
Partitions  dynamic (super: system, vendor, product)
Recovery    recovery-as-boot (no recovery partition; flash boot.img)
Crypto      FBE v2 + metadata encryption (keymaster 4.1 / beanpod)
Vendor      Staged from super — verified on stock MIUI 14 (Android 13) and LineageOS 24 (Android 17)
```

## Status

The selene port (AERA 16, build `R1.0`, **Unofficial / Alpha**) builds in
GitHub Actions and boots from one `boot.img` flash. It is not an officially
supported AERA device: the build status deliberately remains `Unofficial`.

The release carries two boot images:

- `boot.img` — the default **4.19.325** (creativchic prebuilt) image. Use this
  on stock MIUI 14 and on LineageOS 24 (Android 17) or any ROM whose vendor is
  a 4.19 vendor.
- `boot-4.14.img` — the same AERA ramdisk paired with a 4.14.357 kernel, for
  **stock MIUI / 4.14-compatible ROM vendors only**. Do not flash it on
  LineageOS 24: that vendor is a 4.19 vendor and its r32p1 userspace requires a
  kernel with the matching Mali DDK; the 4.14 kernel fails there (see *Kernel
  and vendor*).

Current release: [`aera-selene-52547518639`](https://github.com/GlitchedBlue/android_device_xiaomi_selene-AERA/releases/tag/aera-selene-52547518639)
— `boot.img` `67,108,864` bytes, sha256 `PENDING_BOOT_SHA`; `boot-4.14.img`
`67,108,864` bytes, sha256 `PENDING_414_SHA`.

| Area | State |
| --- | --- |
| Device tree structure | Done |
| BoardConfig / product makefiles | Done |
| Kernel / DTB / DTBO prebuilts | creativchic 4.19.325 + LittleSpammyMailman 4.14.357 (separate `boot-4.14.img`) |
| MTK recovery HALs (keymaster, gatekeeper, TEE) | From the PBRP selene tree |
| Compile | **Works** — GitHub Actions; release `aera-selene-<run id>` |
| Boot / UI / touch | **Works** — tested on `boot_a` |
| FBE decryption | **Works** — verified on PIN-locked stock MIUI and on clean-flashed LineageOS 24 |
| Backup / restore / zip install | **Works** — verified during bring-up |
| GPU acceleration | **Works** — 4.19 on MIUI 14 and LineageOS 24 (zero-copy); 4.14 CPU-readback lane on stock MIUI only |
| MTP | **Works** — FunctionFS (`ffs.mtp`), no kernel `f_mtp` needed |
| exFAT MicroSD | **Works** — kernel `exfat` driver; `exfat-fuse` is broken on this kernel |
| WiFi | **Works** — MTK connsys bring-up + AERA's own `wpa_supplicant`; verified on stock MIUI and clean-flashed LineageOS 24 (scan) and bring-up DHCP/ping/DNS/HTTP |
| Screenshots | **Works** — captured from the HWC2 client target, not the software canvas |
| Dual boot | **Works** — the release `boot.img` boots the system normally and AERA on `adb reboot recovery` |
| Audio | **Not implemented** — AERA's silent fallback only; no audible playback (see *Audio*) |
| Mobile data | **Not enabled** — intentional; WiFi is the only network path |

### Verified on the device

Verified across the bring-up builds, on the 2026-12-27 boot-only image
(`52135854078`), and on the boot-HAL/data fix builds tested on 2026-12-29
(`52519926371` and the release above). Unless a date is named, the item is
prior bring-up evidence and not a fresh re-test of every release artifact.

- **4.19 on clean-flashed LineageOS 24 (Android 17, SDK 37), 2026-12-29:**
  `boot.img` flashed to `boot_a`; kernel `4.19.325-cip136-st20-dieD`;
  ROM vendor/system staged from `super` and the ROM's SDK 37 `libc++.so` kept;
  boot-control HAL `running`; `/data` decrypted and mounted (`dm-6` f2fs 47 GB);
  GPU log `Mali HWC2 GPU ready: Mali-G52 MC2; 2 shared buffers without readback`;
  AERA Home rendered normally (screenshot `exp-419-los24-cleanflash.png`);
- **WiFi on clean-flashed LineageOS 24 with 4.19, 2026-12-29:** `wlan0`
  registered, `wpa_supplicant` running, `/tmp/recovery/sockets/wlan0` answers
  `PONG`, `status` is `DISCONNECTED` (no saved network), `scan` returns `OK` and
  13 APs. The stale socket in `/data/vendor/wifi/wpa/sockets` from Android does
  not affect AERA because its supplicant listens in `/tmp/recovery/sockets`;
- **4.19 and `boot-4.14.img` on stock MIUI 14, 2026-12-29:** both boot, decrypt
  and mount `/data`, run the boot-control HAL, report `Mali HWC2 GPU ready`,
  and bring up `wlan0` with `wpa_cli ping` → `PONG` and `scan` → `OK`. The
  4.14 image uses the CPU-readback GPU path; the 4.19 image uses zero-copy.
  `boot-4.14.img` on LineageOS 24 vendor was also tried and is out of scope:
  the 4.14 kernel boots and mounts `/data`, but the LOS24 r32p1 userspace
  rejects its older Mali DDK (`uku_open ... user 11.31, kernel 11.27`);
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
On clean-flashed LineageOS 24 with the 4.19 image (release `52519926371`) the
same check returned `PONG`, `wpa_state=DISCONNECTED` and 13 APs after
`setprop sys.aera.wlan.up 1`; the socket-directory fix above is the follow-up
for a `/data` that has never been booted by Android. Not yet re-tested on a
release build: saved-network auto-connect after reboot, off/on/off/on,
disconnect/reconnect, MAC stability across boots, Unicode SSIDs and symbol
passwords, and Android WiFi after leaving recovery. Those are listed as
release-test gaps in [`docs/BRINGUP.md`](docs/BRINGUP.md).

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
vendor and stock MIUI):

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
| **GPU** | **no** — Mali r26p0 (UK 11.27) vs the r32p1 (UK 11.31) userspace | **stock MIUI vendor only** — r26p0 matches MIUI's r26p0-era userspace; CPU readback, no zero-copy | **yes on both vendors** — r32p1 (UK 11.38) satisfies both the MIUI and LineageOS 24 userspaces; zero-copy |
| **WiFi** | **no** — no `CONFIG_WLAN_DRV_BUILD_IN`; driver is a module and the ROM has no `.ko` | yes on stock MIUI (in-tree `gen4m`) | yes (in-tree, `CONFIG_WLAN_DRV_BUILD_IN=y`) |
| Lane | reference only | **stock MIUI / 4.14-compatible vendor only** | **default** — stock MIUI and LineageOS 24 (Android 17, SDK 37) |

`boot-4.14.img` is a separate asset for phones whose `vendor`/`system` inside
`super` is a 4.14 ROM (stock MIUI 14 is the verified one). It is **not** for
LineageOS 24 or any 4.19 vendor: on the LOS24 vendor the 4.14.357 kernel boots
and `/data` mounts, but the GPU fails (`eglInitialize failed`, `uku_open: ...
user 11.31, kernel 11.27`) because LOS24 ships the r32p1 userspace and the 4.14
kernel's DDK is r26p0. The 4.14 lane also renders through a CPU readback copy
(one ~10.4 MB copy per frame at 1080×2400) instead of zero-copy; that is why
it is a fallback lane, not the default.

`boot.img` is the default 4.19 image (kernel string
`4.19.325-cip136-st20-dieD`, prebuilt from creativchic) and works on both
verified vendors:
stock MIUI 14 `V14.0.7.0.TKUMIXM` (Android 13) and clean-flashed LineageOS 24
(Android 17, SDK 37). The vendor is not the variable: the GPU path uses the
**phone's own ROM vendor and system files**, byte for byte, and nothing in the
vendor is patched or replaced. A single `boot.img` flash is all that is needed:
at `on post-fs` the boot script reads the LP metadata at the head of `super`,
loop-mounts the `vendor<slot>` and `system<slot>` extents read-only at
`/gpu/stock-vendor` and `/gpu/stock-system`, and links their libraries into
`/gpu/lib64`. The one non-stock file is `gralloc.mt6768.so`, which the vendor
does not ship at all — selene's vendors have gralloc4, not gralloc1 — and it is
the gralloc1 shim, built as `libaera_gralloc1`, embedded in the ramdisk at
`/sbin/gralloc.mt6768.so`, and copied to `/gpu/lib64/hw` at boot. The old
`rescue`-partition blob store is only a fallback if `super` cannot be parsed or
mounted. Verified on 2026-12-27 with the blob store renamed away: the UI came up
on `Mali-G52 MC2` through the ROM loop mounts with nothing loaded from
`/gpu-rescue`.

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

The release image is built this way by default, so it can be flashed as a
drop-in replacement for the stock boot image: boot normally and the ROM comes up,
ask for recovery and AERA does.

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

Sizes are the other constraint. AERA's ramdisk compresses to ~53.4 MB and the
system's to ~38 MB, so the merged image is 63.15 MiB of the 64 MiB partition —
it fits, but a merged AERA + OrangeFox ramdisk does not.

Verified on the device: normal boot reaches `sys.boot_completed=1` on the ROM,
and `adb reboot recovery` comes up with `ro.boot.mode=recovery` and
`init.svc.recovery=running`. AERA keeps its GPU stack, exFAT SD, MTP and WLAN in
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
- **Only boot slot `_a` is tested on hardware.** The boot script derives the
  slot suffix and handles `_b` in code, but `vendor_b`/`system_b` has not been
  booted. Flash `boot_a`, keep a rollback image, and treat `_b` as untested.
- **Boot-only GPU expects the ROM's own vendor/system inside `super`.** It
  parses LP metadata and loop-mounts `vendor<slot>`/`system<slot>` read-only.
  Stock MIUI 14 `V14.0.7.0.TKUMIXM` and clean-flashed LineageOS 24 are verified
  with `boot.img` (4.19). Other custom-ROM `super` layouts are untested. If
  `super` cannot be parsed or those images lack
  `libGLES_mali.so`/`libnativewindow.so`, a clean device has no blob-store
  fallback and AERA stays on the software renderer.
- **The 4.14 lane is stock-MIUI-only.** `boot-4.14.img` is verified on stock
  MIUI 14; on a 4.19 vendor such as LineageOS 24 the GPU fails with the DDK
  version mismatch. Use `boot.img` (4.19) there.
- **WiFi release-test gaps.** WPA3/SAE is untested and absent from the driver's
  advertised `key_mgmt`; WPA3-only networks may fail. WPA2-PSK and
  DHCP/ping/DNS/HTTP were verified on the bring-up build; scan/PONG were
  verified on stock MIUI and clean-flashed LineageOS 24. Saved-network
  auto-connect after reboot, off/on/off/on, disconnect/reconnect, MAC stability,
  Unicode SSIDs/symbol passwords and Android WiFi after leaving recovery are
  not yet re-tested on the release build.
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

### GPU acceleration

This tree uses the **boot-only** GPU path on both kernel lanes (`boot.img`
4.19 and `boot-4.14.img`). The default 4.19 path was verified on 2026-12-27
with run `52135854078` (`bb52160`), and again on 2026-12-29 on stock MIUI 14
and clean-flashed LineageOS 24 with `boot.img` (release `52519926371` and the
current release). The recovery process holds `/dev/mali0` open with Mali
timeline fences, maps the ROM's `libGLES_mali.so` and `hwcomposer.mt6768.so`,
and reports `Mali HWC2 GPU ready: Mali-G52 MC2; 2 shared buffers without
readback; native fence disabled` plus zero-copy EGL/LVGL rendering.

`boot-4.14.img` on stock MIUI 14 uses a CPU-readback path instead:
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

- `boot.img` — the default 4.19 flashable single/boot image;
  `AERA-R1.0-Alpha-Unofficial-selene.img` is the same image under the build
  product name;
- `boot-4.14.img` — the separate 4.14 lane image for stock MIUI / 4.14-compatible
  vendors (same AERA ramdisk, LittleSpammyMailman 4.14.357 kernel and stock MIUI
  14 device tree);
- `AERA-R1.0-Alpha-Unofficial-selene.zip` — AERA's installer ZIP;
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

Flash the release `boot.img` (4.19) to `boot_a` — **one flash is enough**. No
rescue partition, blob store or extra script needs to be flashed for the GPU
path:

```bash
fastboot flash boot_a boot.img
fastboot reboot
```

On **stock MIUI 14 / a 4.14-vendor ROM** you may instead flash `boot-4.14.img`
to `boot_a` with the same commands. Do **not** flash `boot-4.14.img` on
LineageOS 24 or another 4.19 vendor: use `boot.img` there. Flashing the wrong
lane is recoverable by flashing `boot.img`, but the GPU falls back to software
on 4.14 + LOS24.

Boot slot `_a` is the tested slot; `_b` is untested (use `boot_a`). The images
are dual-boot, so `fastboot reboot` brings up the installed ROM. For AERA:
`adb reboot recovery`, `fastboot reboot recovery` (works on this bootloader),
or hold **Volume Up** while powering on (or **Volume Up + Power** from off).

AVB is **not** enforced on this bootloader (`verifiedbootstate=orange`,
`veritymode=disabled`), so the image does not need re-signing. Keep a rollback
copy of your current stock boot image: `fastboot flash boot_a <stock-boot>.img`.
Both images expect the ROM's own `vendor`/`system` inside `super`; stock MIUI 14
and LineageOS 24 are verified with `boot.img` (4.19), other custom layouts are
untested.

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

- **Blu** — selene maintainer; device bring-up, boot-only GPU path and release
  packaging
- AERA Recovery Project — device-tree format and recovery source
- [apkreader](https://github.com/apkreader) — stock-driver Mali GPU backend
  (`mali-testing`)
- [AzzyC](https://github.com/AzzyC) — [Action-OFRP-Builder](https://github.com/AzzyC/Action-OFRP-Builder).
  The runner recipe this workflow is based on, and the ccache setup that takes
  the build step from 2h06m to 1h28m: `ubuntu-24.04` with its 145 GB root disk,
  slimhub, 30 GB swap, and ccache wired in through `CC_WRAPPER`.
- [ILYESwsa](https://github.com/ILYESwsa) — [pbrp_device_oppo_f11](https://github.com/ILYESwsa/pbrp_device_oppo_f11).
  The `.repo` source-cache measurements (18.8 GB restored in 3m39s, sync 3m46s,
  ~12 min saved per attempt) and the `GOGC` / `GOMEMLIMIT` / `GOMAXPROCS` values
  used here — the same manifest on the same runner class.
- PitchBlackRecoveryProject — selene hardware tree (kernel, HALs, fstab, init)
- [creativchic](https://github.com/creativchic) — the 4.19.325 kernel prebuilt.
  It is the only selene kernel with `CONFIG_WLAN_DRV_BUILD_IN` and a Mali DDK
  new enough for the stock r32p1 userspace, so it is what makes both WiFi and
  GPU acceleration possible, and it boots the stock system unchanged.
- LittleSpammyMailman — the 4.14.357 kernel prebuilt used by the separate
  `boot-4.14.img` lane for stock MIUI / 4.14 vendors.
- TeamWin / OrangeFox / LineageOS — upstream recovery work

Current status and evidence are in [`HANDOFF.md`](HANDOFF.md). The AERA wiki
bring-up checklist mapped against this port (including release-test gaps) is in
[`docs/BRINGUP.md`](docs/BRINGUP.md). The long-form history of things learned
the hard way is archived in [`docs/HISTORY.md`](docs/HISTORY.md).
