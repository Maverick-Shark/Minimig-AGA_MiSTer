#!/bin/bash
# Test a clean Chameleon96 Main source tree without modifying it.
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd)
repo=${1:?pass the path to a Main_MiSTer_ch96 clone containing d98ab96}
rev=${2:-d98ab96b1fff8da4b526ae099d48f5d1a0ad0b52}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
git -C "$repo" archive "$rev" -- '*.h' '*.hpp' ide.cpp file_io.cpp \
    lib/miniz/miniz.c support/minimig/minimig_fdd.cpp | tar -xf - -C "$work"
cd "$work"
git apply "$H/minimig-short-reads.patch"
gcc -ffunction-sections -fdata-sections -c lib/miniz/miniz.c
g++ -std=gnu++14 -DCHAMELEON96 -ffunction-sections -fdata-sections \
    -I. -Ilib/miniz -Ilib/libchdr/include -Ilib/libco -Ilib/md5 -Ilib/lzma \
    -Ilib/zstd/lib -Ilib/bluetooth -Ilib/serial_server/library \
    "$H/test_reads.cpp" file_io.cpp support/minimig/minimig_fdd.cpp \
    miniz.o -Wl,--gc-sections -o reads
./reads
