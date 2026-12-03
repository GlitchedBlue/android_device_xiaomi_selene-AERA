#!/usr/bin/env python3
"""
Rebuild boot image with updated init.rc and staging scripts.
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
    out = bytearray()
    for e in entries:
        hdr = build_cpio_header(e["name"], e["ino"], e["mode"], e["uid"], e["gid"],
                                e["nlink"], e["mtime"], len(e["data"]), e["dmaj"], e["dmin"],
                                e["rmaj"], e["rmin"])
        out += hdr
        out += e["data"]
        out += b"\0" * ((-len(e["data"])) % 4)
    out += build_cpio_header("TRAILER!!!", 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0)
    return bytes(out)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", required=True)
    ap.add_argument("--output", required=True)
    ap.add_argument("--init-rc", help="Path to new init.recovery.mt6768.rc")
    ap.add_argument("--launch-sh", help="Path to new selene-gpu-launch.sh")
    ap.add_argument("--setup-sh", help="Path to new selene-gpu-setup.sh")
    ap.add_argument("--libs-sh", help="Path to new selene-gpu-libraries.sh")
    ap.add_argument("--add-file", action="append", default=[],
                    metavar="RAMDISK_PATH=HOST_PATH",
                    help="Add or replace an arbitrary ramdisk file (repeatable)")
    ap.add_argument("--prop-default", action="store_true", help="Also patch GPU properties in prop.default")
    args = ap.parse_args()

    with open(args.input, "rb") as f:
        img = bytearray(f.read())

    h = read_header(img)
    page = h["page_size"]
    
    # Extract ramdisk
    off = page + ((h["kernel_size"] + page - 1) // page) * page
    ramdisk = bytes(img[off:off + h["ramdisk_size"]])
    
    # Decompress ramdisk
    raw = zlib.decompressobj(31).decompress(ramdisk)
    entries, _ = parse_cpio(raw)
    
    # Replace files
    replacements = {}
    if args.init_rc:
        with open(args.init_rc, "rb") as f:
            replacements["init.recovery.mt6768.rc"] = f.read()
    if args.launch_sh:
        with open(args.launch_sh, "rb") as f:
            replacements["system/bin/selene-gpu-launch.sh"] = f.read()
    if args.setup_sh:
        with open(args.setup_sh, "rb") as f:
            replacements["system/bin/selene-gpu-setup.sh"] = f.read()
    if args.libs_sh:
        with open(args.libs_sh, "rb") as f:
            replacements["system/bin/selene-gpu-libraries.sh"] = f.read()

    # Arbitrary extra files, e.g. the recovery-ramdisk copy of the gralloc1
    # shim (system/lib64/libaera_gralloc1.so). RAMDISK_PATH=HOST_PATH.
    extra_files = {}
    for spec in args.add_file:
        name, sep, host = spec.partition("=")
        if not sep or not name or not host:
            raise SystemExit(f"--add-file wants RAMDISK_PATH=HOST_PATH, got {spec!r}")
        with open(host, "rb") as f:
            extra_files[name] = f.read()

    # A file that is new to the ramdisk has to be added, not just replaced.
    new_entries = {}
    if args.setup_sh and "system/bin/selene-gpu-setup.sh" not in replacements:
        pass
    existing_names = {e["name"] for e in entries}
    for name, body in extra_files.items():
        if name in existing_names:
            replacements[name] = body
    for path, name in (
        (args.setup_sh, "system/bin/selene-gpu-setup.sh"),
        (args.launch_sh, "system/bin/selene-gpu-launch.sh"),
        (args.libs_sh, "system/bin/selene-gpu-libraries.sh"),
    ):
        if path and name not in existing_names:
            with open(path, "rb") as f:
                body = f.read()
            # 0755 for a shell script, regular file, same owner as the rest.
            new_entries[name] = dict(ino=0, mode=0o100755, uid=0, gid=0, nlink=1,
                                     mtime=0, filesize=len(body), dmaj=0, dmin=0,
                                     rmaj=0, rmin=0, name=name, data=body,
                                     hdr_pos=0)
    for name, body in extra_files.items():
        if name in existing_names:
            continue
        new_entries[name] = dict(ino=0, mode=0o100644, uid=0, gid=0, nlink=1,
                                 mtime=0, filesize=len(body), dmaj=0, dmin=0,
                                 rmaj=0, rmin=0, name=name, data=body, hdr_pos=0)

    for e in entries:
        if e["name"] in replacements:
            e["data"] = replacements[e["name"]]
            print(f"Replaced {e['name']} -> {len(e['data'])} bytes")

    # Append entries that did not exist in the original ramdisk. Their inode
    # numbers must be unique, so continue from the highest one in use.
    if new_entries:
        max_ino = max((e["ino"] for e in entries), default=1)
        for name, entry in new_entries.items():
            max_ino += 1
            entry["ino"] = max_ino
            entries.append(entry)
            print(f"Added {name} -> {len(entry['data'])} bytes")
    
    # Patch prop.default GPU properties
    if args.prop_default:
        for e in entries:
            if e["name"] == "prop.default":
                content = e["data"].decode("utf-8", "replace")
                # Replace GPU properties
                lines = content.split('\n')
                new_lines = []
                i = 0
                while i < len(lines):
                    if lines[i].strip() == "# from variable PRODUCT_DEFAULT_PROPERTY_OVERRIDES":
                        new_lines.append(lines[i])
                        i += 1
                        if i < len(lines) and lines[i].startswith("####################################"):
                            new_lines.append(lines[i])
                            i += 1
                        new_gpu = """ro.aera.gpu.mali_driver=/vendor/lib64/egl/libGLES_mali.so
ro.aera.gpu.mali_libraries=/gpu/lib64:/vendor/lib64:/system/lib64
ro.aera.gpu.gralloc=/gpu/lib64/hw/gralloc.mt6768.so
ro.aera.gpu.hwcomposer=/vendor/lib64/hw/hwcomposer.mt6768.so
ro.aera.gpu.mali_permitted_paths=/gpu:/gpu-rescue:/vendor:/system
ro.aera.gpu.hwc_acquire_fence_ownership=composer"""
                        new_lines.append(new_gpu)
                        while i < len(lines) and not (lines[i].startswith("####################################") and "from variable" in lines[i] and "PRODUCT_DEFAULT_PROPERTY_OVERRIDES" not in lines[i]):
                            i += 1
                        continue
                    new_lines.append(lines[i])
                    i += 1
                e["data"] = '\n'.join(new_lines).encode('utf-8')
                print(f"Patched prop.default -> {len(e['data'])} bytes")
                break
    
    # Rebuild cpio
    new_raw = build_cpio(entries)
    new_ramdisk = gzip.compress(new_raw, compresslevel=9, mtime=0)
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
    
    # Pad to 64MB
    PART = 67108864
    if len(new_img) < PART:
        new_img += b"\0" * (PART - len(new_img))
    
    with open(args.output, "wb") as f:
        f.write(new_img)
    print(f"Wrote {args.output} ({len(new_img)} bytes)")

if __name__ == "__main__":
    main()
