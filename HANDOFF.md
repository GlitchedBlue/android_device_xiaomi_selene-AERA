# Handoff / current status

First public release of the selene (Xiaomi Redmi 10) port of AERA Recovery
(Android 16, `R1.0`, **Unofficial / Alpha**). Maintainer: **Blu**
(`AERA_MAINTAINER="Blu"` in `device/xiaomi/selene/vendorsetup.sh`, inside the
selected-device guard).

The long-form bring-up log is in [`docs/HISTORY.md`](docs/HISTORY.md). The AERA
wiki bring-up checklist mapped item by item against this port, with evidence and
open release-test gaps, is in [`docs/BRINGUP.md`](docs/BRINGUP.md).

## Current release

| | |
| --- | --- |
| Build command | CI: `.github/workflows/build-aera.yml` (canonical). Local: `./build-aera-selene.sh` |
| Release tag | `aera-selene-52169419138` — CI success, published 2026-12-27T21:53:27Z |
| `boot.img` | `67,108,864` bytes, sha256 `148ec6ffece9a47d40b96263d95b44ee5b2ec36e84ed08ba2567832707551004` |
| Other assets | `AERA-R1.0-Alpha-Unofficial-selene.img` (same image), `AERA-R1.0-Alpha-Unofficial-selene.zip`, `gralloc.mt6768.so` (fallback only) |
| Tested slot | `boot_a` (`/dev/block/mmcblk0p27`); `boot_b` (`mmcblk0p43`) untested |

Flash **one image** to `boot_a`:

```bash
fastboot flash boot_a boot.img
```

No rescue partition, blob store or extra script needs to be flashed for the GPU
path. Keep a backup of the stock boot image from the running ROM as rollback.

## What works (verified on device)

| Area | State | Evidence / note |
| --- | --- | --- |
| Single `boot.img` dual-boot | works | hybrid ramdisk boots the ROM normally and AERA on recovery request (`ro.boot.mode=recovery`) |
| UI / touch / battery | works | cold boot to UI, touch events, charging; `/data` dm-6 f2fs mounts after unlock |
| Boot-only GPU | works | ROM `vendor<slot>`/`system<slot>` loop-mounted ro from `super` by `selene-gpu-launch.sh` at `on post-fs`; blob store renamed away and cold boot still reports `Mali HWC2 GPU ready` with zero `/gpu-rescue` mappings |
| FBE v2 + metadata decryption | works | PIN-locked `/data` decrypts; keymaster 4.1 / beanpod, gatekeeper, TEE, fscrypt policy 2 |
| Boot-control HAL | works | `libaera_boot_trim` at `/sbin`, preloaded only into `boot-hal-1-2`; VINTF 1.0/1.1/1.2 |
| Backup / restore / ZIP install | works (bring-up) | `boot.emmc.win` 64 MB + `.sha2`; ZIP returns `{"code":0}` |
| MTP / exFAT / USB mass storage | works (bring-up) | FunctionFS `ffs.mtp`; kernel `exfat` driver; `exfat-fuse` disabled |
| WiFi | works, release matrix open | bring-up: `wlan0`, `PONG`, scan, DHCP, ping, DNS, HTTP; 2026-12-27 boot-only: calibration, `wlan0`, scan 6 APs (no saved network, so disconnected) |
| Adaptive UI | expected | logical 1440×3200 rendered to 1080×2400; `AERA_UI_ADAPTIVE_RESOLUTION := true` |
| Audio | **not implemented** | silent fallback only (`aera-audio-null-bridge`); `aera-audio-bridge` not built; kernel ALSA card `mt6768-mt6358` present but no AERA integration. Optional per AERA wiki |
| Mobile data | **not implemented** | intentional; `AERA_ENABLE_MOBILE_DATA` unset, no `aera-cellular-provider`; WiFi only |

## Boot-only GPU path (2026-12-27)

Commit `bb52160`, CI run `52135854078`, release `aera-selene-52135854078`.
`boot.img` 67,108,864 B, sha256
`5C99AE611028D10AED520C9DB4E4476AB43C3CE7A47346884E5EBC5CD95E8BAA`.
Flashed to `boot_a` and booted.

At `on post-fs`, before the recovery service, `selene-gpu-launch.sh` parses the
LP metadata from `/dev/block/by-name/super`, computes the `vendor<slot>` and
`system<slot>` extents (awk for >2 GiB offsets), switches SELinux to Permissive
(loop reads under Enforcing fail with `I/O error, dev loop0`), and loop-mounts
them read-only at `/gpu/stock-vendor` and `/gpu/stock-system`.
`selene-gpu-libraries.sh` links the ROM's libraries into `/gpu/lib64` (1308
entries) and copies the ramdisk-embedded `/sbin/gralloc.mt6768.so` (built as
`libaera_gralloc1`) to `/gpu/lib64/hw/`. The rescue blob store is only a
fallback when super parsing/mounting fails.

`/tmp/aera-gpu-boot.log` from the device:

```
mounted rescue -> /gpu-rescue
slot suffix: _a
SELinux: Enforcing -> Permissive (loop mounts need Permissive)
super LP _a: vendor off=3413114880 size=723021824; system off=1569718272 size=1254248448
mounted /gpu/stock-vendor from /dev/block/loop0 (ext4, offset 3413114880, size 723021824)
mounted /gpu/stock-system from /dev/block/loop1 (ext4, offset 1569718272, size 1254248448)
using ROM vendor (/gpu/stock-vendor) and ROM system (/gpu/stock-system/system)
staged: 1308 libraries in /gpu/lib64
done
```

With `/gpu-rescue/aera-gpu` renamed away and the device cold-rebooted:

- `/tmp/gralloc1.log`: `using /gpu/lib64/hw/android.hardware.graphics.allocator@4.0-impl-mediatek.so`.
- `/proc/<recovery>/maps`: zero `/gpu-rescue` paths; mapped
  `/gpu/lib64/hw/gralloc.mt6768.so`,
  `/gpu/stock-vendor/lib64/egl/libGLES_mali.so`,
  `/gpu/stock-vendor/lib64/hw/hwcomposer.mt6768.so`,
  `/gpu/stock-vendor/lib64/hw/android.hardware.graphics.allocator@4.0-impl-mediatek.so`.
- `logcat`: `Mali HWC2 GPU ready: Mali-G52 MC2; 2 shared buffers without readback; native fence disabled`
  and `engine initialized at logical 1440x3200 on physical 1080x2400 with zero-copy EGL/LVGL rendering (17.58 MiB); 120 Hz scheduler`.

The blob store was renamed back and the rescue partition remounted read-only.
The shim still lists blob-store directories before `/gpu/lib64/hw`; on a clean
device it resolves `/gpu/lib64/hw` into `/gpu/stock-vendor`. Slot `_b` has not
been tested on hardware.

## Audio check (2026-12-27)

On the boot-only image: `/proc/asound/cards` shows `mt6768-mt6358`; `/dev/snd/controlC0`
and `pcmC0D*` exist. `/system/bin` contains only `aera-audio-null-bridge` and
`aera-artillery-audio`; there is no `aera-audio-bridge` or
`aera-audio-bootstrap`. The null bridge logs `AERA audio: using silent fallback`
and defaults the volume file to `30`; artillery exits 0 with no bridge. The
vendor has 32-bit `audio.primary.mt6768.so`, 64-bit `audio.primary.default.so`
and `libtinyalsa.so`, but no AERA mixer/policy integration was built. **No
audible sound is possible; this is AERA's intended silent-fallback state.**

## Maintainer change

`c31517d selene: set AERA_MAINTAINER to Blu` changes `vendorsetup.sh` line 27
from the previous value to `"Blu"`, inside the selected-device guard. CI run
`52158025366` was triggered to rebuild the image with the new value compiled in
(see the top of this file for the release record). `AERA_MAINTAINER_PATCH_VERSION`
is left unset.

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
4. fastbootd actual slot/partition state; harmless sideload test; format-data on
   a sacrificial setup; secondary Android user; PC Connection/plugins.
5. Audio: not implemented; needs compatible bridge/bootstrap, vendor audio HAL
   and policy/mixer paths, playback tests and Android audio check after leaving
   recovery.
6. Mobile data: not implemented; needs a cellular provider and tested modem
   stack.
7. Custom-ROM `super` layouts untested for the boot-only GPU parser.
8. Stale inline comments in `recovery/root/init.recovery.mt6768.rc` and
   `gralloc1_compat/Android.bp` still describe the old blob-store path;
   functional scripts and docs are authoritative. Clean them in the next
   device-tree build (a `device/**` change triggers CI).

## Rollback and rescue state

- Stock boot image from MIUI 14 `V14.0.7.0.TKUMIXM`, md5
  `65275652ea012c5b04f85207c4d23627`.
- Known-good dual-boot rollback `AERA-selene-dualboot-dieD419.img`, sha256
  `9BFE2A9C27424BEEEF7D21D52BCFF0416AFA49101E3F0AE21C859F626C04B467`.
- Rescue blob store present at `/gpu-rescue/aera-gpu` (not needed for the
  boot-only path); raw backup in the local temp workspace
  `known-good/rescue_blobstore.img`.
- Device serial `55ec505f0603`; adb at `C:\platform-tools\adb.exe`.

## Documentation map

| Page | Contents |
| --- | --- |
| [`README.md`](README.md) | Overview, verified status, GPU/WiFi/audio evidence, flash and build quickstart |
| [`docs/FLASHING.md`](docs/FLASHING.md) | Single-`boot.img` flashing, dual-boot explanation, rollback, troubleshooting |
| [`docs/BUILDING.md`](docs/BUILDING.md) | Host setup, local build with shim staging, CI/release behavior, maintainer location |
| [`docs/BRINGUP.md`](docs/BRINGUP.md) | Wiki bring-up checklist vs selene, evidence and release-test gaps |
| [`docs/PORTING-NOTES.md`](docs/PORTING-NOTES.md) | Current flag/export mapping and hardware details |
| [`docs/ANY-KERNEL.md`](docs/ANY-KERNEL.md) | Repacking onto other kernels, requirements and verified combinations |
| [`docs/KERNEL-4.14.md`](docs/KERNEL-4.14.md) | Why stock 4.14 lacks WiFi/GPU and what a fix needs |
| [`docs/HISTORY.md`](docs/HISTORY.md) | Archived long-form bring-up log |
