#!/usr/bin/env python3
"""
Patch the ro.aera.gpu.* properties in a boot image's ramdisk.
This replaces the prop.default file in the cpio with updated GPU properties.
"""

import argparse
import gzip
import os
import struct
import zlib

PAGE_SIZE = 2048
BOOT_MAGIC = b"ANDROID!"

def read_header(data):
    if data[:8] != BOOT_MAGIC:
        raise SystemExit("Not an Android boot image (bad magic)")
    h = {}
    (h["kernel_size"], h["kernel_addr"], h["ramdisk_size"], h["ramdisk_addr"],
     h["second_size"], h["second_addr"], h["tags_addr"], h["page_size"],
     h["header_version"], h["os_version"]) = struct.unpack_from("<10I", data, 8)
    h["page_size"] = h["page_size"] or PAGE_SIZE
    return h

def parse_cpio(data):
    """Parse cpio archive, return list of entries."""
    entries = []
    pos = 0
    while pos + 110 <= len(data) and data[pos:pos+6] in (b"070701", b"070702"):
        hdr = data[pos:pos+110]
        f = [int(hdr[6+i*8:6+(i+1)*8], 16) for i in range(13)]
        (ino, mode, uid, gid, nlink, mtime, filesize, dmaj, dmin, rmaj, rmin, namesize, check) = f
        name = data[pos+110:pos+110+namesize-1].decode("utf-8", "replace")
        p = pos + 110 + namesize
        p = (p + 3) & ~3
        body = data[p:p+filesize]
        p += filesize
        p = (p + 3) & ~3
        if name == "TRAILER!!!":
            break
        entries.append(dict(ino=ino, mode=mode, uid=uid, gid=gid, nlink=nlink, mtime=mtime,
                            filesize=filesize, dmaj=dmaj, dmin=dmin, rmaj=rmaj, rmin=rmin,
                            name=name, data=body, hdr_pos=pos))
        pos = p
    return entries, pos

def build_cpio_header(name, ino, mode, uid, gid, nlink, mtime, filesize, dmaj, dmin, rmaj, rmin):
    namesize = len(name.encode()) + 1
    fields = [ino, mode, uid, gid, nlink, mtime, filesize, dmaj, dmin, rmaj, rmin, namesize, 0]
    s = b"070701" + b"".join(b"%08X" % x for x in fields) + name.encode() + b"\0"
    s += b"\0" * ((-len(s)) % 4)
    return s

def build_cpio(entries):
    """Build cpio from entries."""
    out = bytearray()
    for e in entries:
        hdr = build_cpio_header(e["name"], e["ino"], e["mode"], e["uid"], e["gid"],
                                e["nlink"], e["mtime"], len(e["data"]), e["dmaj"], e["dmin"],
                                e["rmaj"], e["rmin"])
        out += hdr
        out += e["data"]
        out += b"\0" * ((-len(e["data"])) % 4)
    # Trailer
    out += build_cpio_header("TRAILER!!!", 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0)
    return bytes(out)

def patch_ramdisk(ramdisk_data):
    """Patch the prop.default in the ramdisk."""
    raw = zlib.decompressobj(31).decompress(ramdisk_data)
    entries, _ = parse_cpio(raw)
    
    # New GPU properties
    new_gpu_props = """####################################
# from variable PRODUCT_DEFAULT_PROPERTY_OVERRIDES
####################################
ro.aera.gpu.mali_driver=/vendor/lib64/egl/libGLES_mali.so
ro.aera.gpu.mali_libraries=/gpu/lib64:/vendor/lib64:/system/lib64
ro.aera.gpu.gralloc=/gpu-rescue/aera-gpu/vendor/lib64/hw/gralloc.mt6768.so
ro.aera.gpu.hwcomposer=/vendor/lib64/hw/hwcomposer.mt6768.so
ro.aera.gpu.mali_permitted_paths=/gpu:/gpu-rescue:/vendor:/system
ro.aera.gpu.hwc_acquire_fence_ownership=composer
"""
    
    # Find and replace prop.default
    for e in entries:
        if e["name"] == "prop.default":
            content = e["data"].decode("utf-8", "replace")
            # Replace the PRODUCT_DEFAULT_PROPERTY_OVERRIDES section
            lines = content.split('\n')
            new_lines = []
            i = 0
            while i < len(lines):
                if lines[i].strip() == "# from variable PRODUCT_DEFAULT_PROPERTY_OVERRIDES":
                    new_lines.append(lines[i])
                    i += 1
                    # Skip the #################################### line
                    if i < len(lines) and lines[i].startswith("####################################"):
                        new_lines.append(lines[i])
                        i += 1
                    # Add new properties
                    new_lines.append(new_gpu_props.strip())
                    # Skip until next #################################### section
                    while i < len(lines) and not (lines[i].startswith("####################################") and "from variable" in lines[i] and "PRODUCT_DEFAULT_PROPERTY_OVERRIDES" not in lines[i]):
                        i += 1
                    continue
                new_lines.append(lines[i])
                i += 1
            e["data"] = '\n'.join(new_lines).encode('utf-8')
            print(f"Patched prop.default: {len(e['data'])} bytes")
            break
    
    # Rebuild cpio
    new_raw = build_cpio(entries)
    # Recompress
    new_ramdisk = gzip.compress(new_raw, compresslevel=9, mtime=0)
    return new_ramdisk

def main():
    ap = argparse.ArgumentParser(description="Patch GPU properties in boot image")
    ap.add_argument("--input", required=True, help="Input boot.img")
    ap.add_argument("--output", required=True, help="Output boot.img")
    args = ap.parse_args()

    with open(args.input, "rb") as f:
        img = bytearray(f.read())

    h = read_header(img)
    page = h["page_size"]
    
    # Extract ramdisk
    off = page + ((h["kernel_size"] + page - 1) // page) * page
    ramdisk = bytes(img[off:off + h["ramdisk_size"]])
    
    # Patch ramdisk
    new_ramdisk = patch_ramdisk(ramdisk)
    print(f"Ramdisk: {len(ramdisk)} -> {len(new_ramdisk)} bytes")
    
    # Rebuild header
    new_hdr = bytearray(img[:page])
    struct.pack_into("<I", new_hdr, 16, len(new_ramdisk))
    
    # Rebuild image
    new_img = bytearray()
    new_img += new_hdr
    new_img += b"\0" * (page - len(new_hdr))
    new_img += img[page:page + h["kernel_size"]]
    new_img += b"\0" * (((h["kernel_size"] + page - 1) // page) * page - h["kernel_size"])
    new_img += new_ramdisk
    new_img += b"\0" * (((len(new_ramdisk) + page - 1) // page) * page - len(new_ramdisk))
    
    # Copy rest (recdtbo, dtb, vbmeta)
    rest_off = page + ((h["kernel_size"] + page - 1) // page) * page + ((h["ramdisk_size"] + page - 1) // page) * page
    new_img += img[rest_off:]
    
    # Pad to partition size (64MB for selene)
    PART = 67108864
    if len(new_img) < PART:
        new_img += b"\0" * (PART - len(new_img))
    
    with open(args.output, "wb") as f:
        f.write(new_img)
    print(f"Wrote {args.output} ({len(new_img)} bytes)")

if __name__ == "__main__":
    main()
