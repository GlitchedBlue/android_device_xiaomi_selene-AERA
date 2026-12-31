#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Build the temporary arm64 musl crash reporter used for selene browser debugging."""
import io
import os
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import urllib.request
import zlib

VERSION = "v3.22"
ARCH = "aarch64"
PACKAGES = ["musl", "musl-dev", "linux-headers"]


def main():
    out = Path(sys.argv[1]).resolve()
    work = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else out / "work"
    here = Path(__file__).resolve().parent
    out.mkdir(parents=True, exist_ok=True)
    work.mkdir(parents=True, exist_ok=True)
    sysroot = work / "sysroot"
    apks = work / "apks"
    if sysroot.exists():
        import shutil
        shutil.rmtree(sysroot)
    apks.mkdir(exist_ok=True)
    sysroot.mkdir(exist_ok=True)

    base = f"https://dl-cdn.alpinelinux.org/alpine/{VERSION}/main/{ARCH}/"
    index_data = urllib.request.urlopen(base + "APKINDEX.tar.gz", timeout=60).read()
    with tarfile.open(fileobj=io.BytesIO(index_data), mode="r:gz") as archive:
        index = archive.extractfile("APKINDEX").read().decode()
    entries = {}
    for match in re.finditer(r"(?:^|\n)P:(\S+)\n(.*?)(?:\n\n|\Z)", index, re.S):
        name, body = match.group(1), match.group(2)
        def field(key):
            found = re.search(r"(?:^|\n)%s:(\S+)" % key, body)
            return found.group(1) if found else None
        entries[name] = (field("V"), field("S"))
    for package in PACKAGES:
        version, size = entries[package]
        filename = f"{package}-{version}.apk"
        data = urllib.request.urlopen(base + filename, timeout=120).read()
        if size is not None and len(data) != int(size):
            raise SystemExit(f"size mismatch for {filename}")
        rest = data
        member_index = 0
        while rest:
            decompressor = zlib.decompressobj(16 + zlib.MAX_WBITS)
            raw = decompressor.decompress(rest) + decompressor.flush()
            rest = decompressor.unused_data
            if member_index == 2:
                with tarfile.open(fileobj=io.BytesIO(raw), mode="r:") as payload:
                    payload.extractall(sysroot, filter="tar")
            member_index += 1
        print("extracted", filename, len(data))

    host_clang = os.environ.get("CLANG", "clang")
    cmd = [
        host_clang, "--target=aarch64-alpine-linux-musl", f"--sysroot={sysroot}",
        f"--gcc-toolchain={sysroot / 'usr'}", "-fuse-ld=lld", "-nostdlib",
        "-shared", "-fPIC", "-Os", "-fno-stack-protector", "-fno-builtin",
        "-Wl,-z,noexecstack", "-Wl,-z,norelro",
        str(here / "diag-crashdump.c"), "-o", str(out / "libcrashdump.so"),
    ]
    print("+", " ".join(cmd))
    subprocess.run(cmd, check=True)
    print("built", out / "libcrashdump.so", (out / "libcrashdump.so").stat().st_size)


if __name__ == "__main__":
    main()
