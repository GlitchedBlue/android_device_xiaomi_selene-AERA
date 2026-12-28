#!/usr/bin/env python3
"""Build boot-4.14.img: the AERA ramdisk on selene's custom 4.14 kernel.

Selene ships one boot partition and one boot header v2 for both kernels:

    stock MIUI 14 boot (4.14)     AERA release boot (4.19)
    kernel  0x40080000            0x40080000
    ramdisk 0x47c80000            0x47c80000
    tags    0x4bc80000            0x4bc80000
    dtb     0x4bc80000            0x4bf80000
    dtbo    none (offset 0)       278528 bytes @ 66148352

The AERA 4.19 image cannot be reused as the header donor for a 4.14 image:
its dtbo and dtb offsets belong to the 4.19 kernel.  boot-4.14.img therefore
takes the ramdisk from the freshly built AERA boot.img and pairs it with

  * Image.gz built from the LittleSpammyMailman 4.14.357 selene tree
    (prebuilt-414/, split into .00/.01 because of the 8 MB blob limit),
  * the stock MIUI 14 4.14 device tree (prebuilt-414/dtb.img), and
  * the stock 4.14 donor header fields below (no recovery DTBO).

The result is flashed to boot_a like any other boot image.  It is meant for a
phone that still runs the stock 4.14 MIUI 14 vendor/system (the "boot-only"
GPU path reads those from super).  Normal boot hands over to the ROM, recovery
mode boots AERA, exactly as the 4.19 image does.
"""

import argparse
import hashlib
import struct
import sys

BOOT_MAGIC = b"ANDROID!"
HDR_V2_SIZE = 1660
PAGE = 2048

# From the stock MIUI 14 V14.0.7.0.TKUMIXM boot.img header.
KERNEL_ADDR = 0x40080000
RAMDISK_ADDR = 0x47C80000
TAGS_ADDR = 0x4BC80000
DTB_ADDR = 0x4BC80000
OS_VERSION = 402653572  # 0x18000184, from the stock MIUI 14 boot header
CMDLINE = b"bootopt=64S3,32N2,64N2 buildvariant=user"


def align(n, page=PAGE):
    return (n + page - 1) // page * page


def extract_ramdisk(path):
    data = open(path, "rb").read()
    if data[:8] != BOOT_MAGIC:
        raise SystemExit("%s: not an Android boot image" % path)
    (kernel_size, _ka, ramdisk_size, _ra, second_size, _sa, _ta, page_size,
     header_version, _osv) = struct.unpack_from("<10I", data, 8)
    if header_version < 2:
        raise SystemExit("%s: boot header v%d, need v2" % (path, header_version))
    off = page_size + align(kernel_size, page_size)
    ramdisk = data[off:off + ramdisk_size]
    if len(ramdisk) != ramdisk_size or ramdisk[:2] != b"\x1f\x8b":
        raise SystemExit("%s: missing or non-gzip ramdisk" % path)
    return ramdisk


def build(kernel, ramdisk, dtb):
    header = bytearray(HDR_V2_SIZE)
    header[0:8] = BOOT_MAGIC
    struct.pack_into("<10I", header, 8,
                     len(kernel), KERNEL_ADDR,
                     len(ramdisk), RAMDISK_ADDR,
                     0, 0,
                     TAGS_ADDR, PAGE, 2, OS_VERSION)
    header[48:64] = b"aera".ljust(16, b"\x00")
    header[64:576] = CMDLINE[:511].ljust(512, b"\x00")
    digest = hashlib.sha1()
    for blob in (kernel, ramdisk, b"", dtb):
        digest.update(blob)
    # 20-byte SHA-1 digest inside the 32-byte id field.
    header[576:608] = digest.digest().ljust(32, b"\x00")
    struct.pack_into("<I", header, 1632, 0)          # recovery_dtbo_size
    struct.pack_into("<Q", header, 1636, 0)          # recovery_dtbo_offset: none
    struct.pack_into("<I", header, 1644, HDR_V2_SIZE)
    struct.pack_into("<I", header, 1648, len(dtb))
    struct.pack_into("<Q", header, 1652, DTB_ADDR)

    out = bytearray()
    out += bytes(header).ljust(PAGE, b"\x00")
    out += kernel.ljust(align(len(kernel)), b"\x00")
    out += ramdisk.ljust(align(len(ramdisk)), b"\x00")
    out += dtb.ljust(align(len(dtb)), b"\x00")
    return bytes(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--aera", required=True,
                    help="AERA boot.img; only its ramdisk is used")
    ap.add_argument("--kernel", required=True,
                    help="gzipped 4.14 Image.gz")
    ap.add_argument("--dtb", required=True,
                    help="4.14 donor dtb (selene prebuilt-414/dtb.img)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--pad", type=int, default=64 * 1024 * 1024,
                    help="pad the image to this size (selene: 64 MiB)")
    args = ap.parse_args()

    kernel = open(args.kernel, "rb").read()
    if kernel[:2] != b"\x1f\x8b":
        raise SystemExit("%s: kernel is not gzip (expected Image.gz)" % args.kernel)
    dtb = open(args.dtb, "rb").read()
    # The stock 4.14 dtb section is 137447 bytes: a 64-byte MTK prefix followed
    # by the FDT (magic d00dfeed).  Keep the section byte-for-byte; the
    # bootloader expects the prefix too.
    if len(dtb) != 137447 or dtb.find(b"\xd0\x0d\xfe\xed", 0, 0x100) < 0:
        raise SystemExit("%s: not the stock 4.14 dtb section" % args.dtb)
    ramdisk = extract_ramdisk(args.aera)

    out = build(kernel, ramdisk, dtb)
    if args.pad:
        if len(out) > args.pad:
            raise SystemExit("image is %d bytes, larger than --pad %d"
                             % (len(out), args.pad))
        out += b"\x00" * (args.pad - len(out))

    with open(args.out, "wb") as fh:
        fh.write(out)

    print("4.14 kernel.gz %d bytes, md5 %s"
          % (len(kernel), hashlib.md5(kernel).hexdigest()))
    print("aera ramdisk   %d bytes" % len(ramdisk))
    print("4.14 dtb       %d bytes" % len(dtb))
    print("out            %s, %d bytes, sha256 %s"
          % (args.out, len(out), hashlib.sha256(out).hexdigest()))


if __name__ == "__main__":
    main()
