# Running AERA on selene's 4.14 kernels

> **Current scope.** The release `boot.img` ships the dieD 4.19.325 kernel for
> **LineageOS 24** (Android 17, SDK 37) and 4.19-vendor ROMs only. It is **not
> supported on stock MIUI 14**: MIUI's fstab passes `checkpoint_merge`, which
> 4.19.325 rejects, so normal boot fails and falls to recovery, and the GPU
> falls back to CPU readback there. The release also ships a separate
> **`boot-4.14.img`** lane for **stock MIUI 14 only**: AERA's ramdisk on the
> LittleSpammyMailman 4.14.357 kernel with the stock MIUI 14 device tree. It is
> verified on stock MIUI 14 (in-tree WLAN, CPU-readback GPU, `/data`, normal
> MIUI boot on initialized data). **Do not flash `boot-4.14.img` on LineageOS
> 24**: that is a 4.19 vendor, its r32p1 (UK 11.31) userspace rejects the 4.14
> kernel's r26p0 (UK 11.27) DDK, and a 4.19 vendor ROM does not boot on a 4.14
> kernel anyway. The rest of this page keeps the evidence about the stock 4.14
> kernel and the 4.14 lane.

AERA boots and works on both kernels selene has. Two kernel capabilities were
missing on the original stock 4.14 kernel, and both are kernel-side: WiFi and
GPU acceleration. This note is the exact evidence, so someone with the stock
4.14 tree can answer without re-deriving it.

## The shipped 4.14 lane (`boot-4.14.img`)

CI builds `boot-4.14.img` with `tools/build-414-boot.py` from the split
`prebuilt-414/` kernel and DTB:

```
Linux version 4.14.357+17-LittleSpammyMailman-2026.8.30-r
#26 SMP PREEMPT Sun Aug 30 17:37:30 +03 2026 aarch64
```

- The stock MIUI 14 device tree is used (no recovery DTBO, stock 4.14 load
  addresses and cmdline); the 4.19 `boot.img` is unchanged.
- **WiFi:** in-tree `gen4m`; `wlan0` registers, `wpa_supplicant` runs and
  AERA's own WiFi RPC/UI (`aera wifi status`) reports `enabled yes`,
  `state enabled` and scanned networks on stock MIUI 14 (release `52547518639`).
  Manual `wpa_cli ping` is not a working MIUI path (`Permission denied` in
  testing); use the UI/RPC. Fresh-`/data` socket directories are created by
  `aera-wlan-up.sh`. The script's `insmod` tries against
  `/gpu/stock-vendor/lib/modules/*.ko` fail with `Exec format error` (MIUI's
  modules are built for a different kernel), which is harmless because the
  driver is already in-tree.
- **GPU on stock MIUI 14:** the kernel's DDK is r26p0 (UK 11.27) and the MIUI
  14 vendor userspace is r26p0, so `eglInitialize` succeeds (EGL 1.4). The 4.14
  kernel rejects scanout dma-buf import (`dma-buf import 0 failed: 0x300c ...
  using readback`), so the backend renders to an offscreen FBO, reads the pixels
  back and copies rows into the mmap'd scanout buffer: `Mali HWC2 GPU ready (CPU
  readback): Mali-G52; 2 scanout buffers, 1080x2400, EGL 1.4`. Verified with
  `/data` decrypted/mounted, boot HAL `running`, and AERA Home rendered.
- **GPU on LineageOS 24 vendor (out of scope):** the kernel boots and `/data`
  mounts, but the LOS24 r32p1 userspace (UK 11.31) fails with
  `eglInitialize failed` / `uku_open: file /dev/mali0 is not of a compatible
  version (user 11.31, kernel 11.27)`. Use `boot.img` (4.19) on LOS24.
- **Normal MIUI boot:** works on initialized `/data`. After erasing
  `userdata`/`md_udc`/`metadata`, the first normal boot fell back to recovery
  (`keystore2 generateKey ... -67`, `BootMonitor`) while MIUI created its
  encryption metadata; the next boot succeeded. Let MIUI complete one normal
  boot before using AERA WiFi on fresh data.
- **`format-data` defect:** `aera format-data --confirm` fails while MIUI's
  `dm-8` mapping is active (`make_f2fs ... /dev/block/mmcblk0p53 ... Error: In
  use by the system!`); not fixed in this release.

`784280d` added the CPU-readback fallback, `047fec4` removed the extra vertical
flip in it, and `f4fa5ec` kept 4.19 on its zero-copy heap while retrying the
allocation without `CLIENT_TARGET` for 4.14.

## Stock 4.14.186 (the original blocker)

Kernel under discussion, extracted from the MIUI 14 stock boot image
(`V14.0.7.0.TKUMIXM`, Android 13):

```
Linux version 4.14.186-perf-gd9116d4b45d4
#1 SMP PREEMPT Mon Mar 20 17:07:34 CST 2023
Image.gz: 10658470 bytes, md5 89b6c5e0ac6110b032d679b68dc5ec2a
```

The working kernel, for comparison:

```
Linux version 4.19.325-cip136-st20-dieD
#2 SMP PREEMPT Fri Nov 13 15:12:12 MSK 2026
Image.gz: 12384187 bytes, md5 83b5653e0017301f84b441e600e8851d
```

Both configs are embedded (`IKCFG_ST`/`IKCFG_ED`, gzip) and were read from the
binaries, not from documentation.

## What already works on 4.14

| | |
| --- | --- |
| AERA boots, UI, touch | yes |
| MTP | yes — `CONFIG_USB_CONFIGFS_F_FS=y` |
| exFAT MicroSD | yes — `CONFIG_EXFAT_FS=y` (kernel driver; `exfat-fuse` is broken here) |
| Screenshots | yes (software canvas) |
| FBE decryption | yes (keymaster userspace, kernel-agnostic) |
| Dual boot with the ROM | yes (ramdisk construction, kernel-agnostic) |

Only the two items below are missing.

## 1. WiFi: the WLAN driver is not in the kernel image

The combo stack is otherwise configured:

```
CONFIG_MTK_COMBO=y
CONFIG_MTK_COMBO_CHIP_CONSYS_6768=y
CONFIG_MTK_COMBO_WIFI=y
CONFIG_CFG80211=y
# CONFIG_MTK_COMBO_COMM is not set
```

The 4.19 kernel differs in exactly one relevant line:

```
CONFIG_WLAN_DRV_BUILD_IN=y
```

That symbol does not appear in the 4.14 config **at all** (not even as
`# ... is not set`), so either it does not exist in that tree or it has no
prompt and the driver is forced to `obj-m`. Consequence: the 4.14 `vmlinux`
contains no WLAN driver and registers no `wlan0`. There is no `wmt_core` or
`stpwmt` string in it either; the only `mtk_wcn_*` strings are the
`mtk_wcn_cmb_stub_*` glue.

This is fine on MIUI, which loads the driver as a module from its own vendor
partition. It is not fine for us: the ROM we run ships no `.ko` built for
4.14, and a module built against a different tree fails `insmod` on vermagic.

Note `CONFIG_MTK_COMBO_COMM` is unset on **both** kernels, including the 4.19
one where WiFi works, so it is not the differentiator.

### What we need

Either:

- **A.** the WLAN driver linked in: build 4.14 with the driver as `obj-y`
  (`CONFIG_WLAN_DRV_BUILD_IN=y` if the symbol exists, otherwise the Makefile
  edit), or
- **B.** `wlan_drv_gen4m*.ko` built from the *same* tree and config as
  `4.14.186-perf-gd9116d4b45d4`, with its dependency list, so we can `insmod`
  it from the recovery ramdisk. This also covers MIUI users, whose
  `/vendor/lib/modules` already has the matching module.

Questions:

1. Does your 4.14 tree have `WLAN_DRV_BUILD_IN`? If yes, where, and does
   `=y` link the driver in cleanly, or does the Kconfig need a change?
2. If it has to stay a module: what is the module called on 6768, what does
   `modinfo -F vermagic` / `-F depends` say, and does it need anything else
   (`MTK_COMBO_COMM`, `MTK_WLAN_*`, a DTB node, a firmware path)?
3. Is there any reason a driver built as a module would not bind to
   `18000000.wifi` when insmod'd at recovery boot, before `/vendor` is
   mounted? (Firmware comes from `/vendor/firmware`, which we stage.)

## 2. GPU: kernel DDK is older than the userspace

The vendor's graphics userspace depends on the ROM inside `super`:

| Vendor | Mali userspace | UK version |
| --- | --- | --- |
| Stock MIUI 14 (`V14.0.7.0.TKUMIXM`, Android 13) | r26p0 | 11.27 |
| LineageOS 24 (Android 17, SDK 37) | r32p1 | 11.31 |

The stock 4.14.186 kernel's kbase reports:

```
r26p0-01eac0 (UK version 11.27)
```

built from `mediatek/gpu/gpu_mali/mali_bifrost/mali-r25p0/drivers/gpu/arm/midgard/`
(the config string still says `CONFIG_MTK_GPU_VERSION="mali bifrost r25p0"`,
the binary is r26p0). The shipped 4.14.357 lane kernel reports the same r26p0
(UK 11.27) DDK.

The 4.19 kernel that works reports:

```
r32p1-00bet5 (UK version 11.38)
```

built from `drivers/gpu/mediatek/gpu_mali/mali_valhall/mali-r32p1/...`, with
`CONFIG_MTK_GPU_VERSION="mali valhall r32p1"`.

At the DDK level, 11.38 works with both userspaces and 11.27 works with the MIUI
r26p0 userspace (and with the CPU-readback backend, because 4.14 rejects dma-buf
import), while 11.27 does **not** work with the LineageOS 24 r32p1 (11.31)
userspace: the kernel DDK must be at least the userspace's UK version. (The
release lane split is stricter than the DDK check: `boot.img` 4.19 is only
supported on LineageOS 24 because stock MIUI 14 normal boot fails on
`checkpoint_merge`.) The failure is the kbase version check — `Kernel DDK
version %s` is printed once (that string is in the 4.14 `vmlinux`), the ioctl
returns `EINVAL` / `uku_open ... not of a compatible version`, and
`libGLES_mali.so` fails to initialise. The gralloc1 shim targets MediaTek's
allocator and works with both vendors once the DDK check passes.

### What we need

For a LineageOS 24 / r32p1 (UK 11.31) vendor, a kbase on 4.14 whose UK version
is >= 11.31, i.e. `r32p1` or newer, plus its MTK platform glue (GED/DVFS,
`kbase_platform_*`, `mtk_gpufreq`) building on 4.14.186. (For stock MIUI 14's
r26p0 userspace the existing r26p0 DDK matches; `boot-4.14.img` is the lane
for that ROM and is not intended for LOS24.)

Questions:

1. Which MTK 4.14 branch for mt6768 carries `mali_valhall/mali-r32p1` (or
   `mali_bifrost` r32p1)? Android 12/13 mt6768 trees should have it. A
   pointer to the branch is enough; we can do the merge.
2. If none exists: what is the smallest backport from r32p1 to 4.14.186 —
   which kbase files need 4.19-only APIs (`dma_fence`, `dma_buf`,
   `sync_file`, mm/ktime changes), and did anyone do it for another MTK
   4.14 device?
3. Is there a `r26p0` userspace (`libGLES_mali.so` + matching gralloc) for
   selene's vendor instead? We would rather not — the vendor is r32p1 and the
   gralloc1 shim targets it — but it is the other direction if r32p1 on 4.14
   is not realistic.

## Reproducing the measurements

Kernel and config, from any boot image:

```sh
python3 - <<'PY'
import struct, zlib, re
d = open("boot.img", "rb").read()
ks, ka, rs, ra, ss, sa, ta, pg = struct.unpack_from("<8I", d, 8)  # boot header v2
k = d[pg:pg + ks]                    # kernel is gzipped at page_size
open("Image.gz", "wb").write(k)
raw = zlib.decompressobj(31).decompress(k)
open("Image", "wb").write(raw)
print(re.search(rb"Linux version [^\x00\n ]+", raw).group(0).decode())
s, e = raw.find(b"IKCFG_ST"), raw.find(b"IKCFG_ED")
cfg = zlib.decompressobj(31).decompress(raw[s + 8:e])
open("config.txt", "wb").write(cfg)
PY
grep -E 'WLAN_DRV_BUILD_IN|MTK_COMBO_WIFI|MTK_GPU_VERSION' config.txt
```

Mali versions, from the kernel (the uncompressed `Image`):

```sh
grep -a -o 'r[0-9]*p[0-9]*-[0-9a-f]* (UK version [0-9.]*)' Image
```

and from the vendor userspace:

```sh
grep -a -o 'r[0-9]*p[0-9]*-[0-9a-f]* (UK version [0-9.]*)' \
  /vendor/lib64/egl/libGLES_mali.so
```
