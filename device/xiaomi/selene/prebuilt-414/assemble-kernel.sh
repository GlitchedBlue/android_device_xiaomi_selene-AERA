#!/bin/sh
# Join the 4.14 kernel parts into prebuilt-414/Image.gz.
#
# The kernel is the LittleSpammyMailman 4.14.357 selene build whose in-tree
# gen4m WLAN driver gives working WiFi and whose kbase initialises the stock
# Android 13 mali userspace.  Image.gz is 11,357,896 bytes,
# over the 8 MB ceiling the GitHub contents/blob API enforces for one file, so
# it is stored as Image.gz.00 + Image.gz.01 and joined here.
#
# The size, md5 and sha256 checks are the point: a truncated part produces a
# kernel that links (or does not) and costs a 2.5 hour image build to discover.
set -e

cd "$(dirname "$0")"

EXPECTED_SIZE=11357896
EXPECTED_MD5=96e4558f824889c86118b654303653f4
EXPECTED_SHA256=8f366d9b07e22e92e8eb449c1b4b093c61f12b0ac964c5beafe41711895d01eb

cat Image.gz.00 Image.gz.01 > Image.gz

size=$(wc -c < Image.gz | tr -d ' ')
if [ "${size}" != "${EXPECTED_SIZE}" ]; then
    echo "4.14 Image.gz is ${size} bytes, expected ${EXPECTED_SIZE}" >&2
    exit 1
fi

if command -v md5sum >/dev/null 2>&1; then
    md5=$(md5sum Image.gz | cut -d' ' -f1)
elif command -v md5 >/dev/null 2>&1; then
    md5=$(md5 -q Image.gz)
else
    md5=""
fi

if [ -n "${md5}" ] && [ "${md5}" != "${EXPECTED_MD5}" ]; then
    echo "4.14 Image.gz md5 is ${md5}, expected ${EXPECTED_MD5}" >&2
    exit 1
fi

if command -v sha256sum >/dev/null 2>&1; then
    sha=$(sha256sum Image.gz | cut -d' ' -f1)
    if [ "${sha}" != "${EXPECTED_SHA256}" ]; then
        echo "4.14 Image.gz sha256 is ${sha}, expected ${EXPECTED_SHA256}" >&2
        exit 1
    fi
fi

echo "4.14 Image.gz assembled: ${size} bytes, md5 ${md5:-unknown}"
