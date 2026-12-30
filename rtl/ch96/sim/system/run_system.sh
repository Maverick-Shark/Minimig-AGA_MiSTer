#!/bin/bash
# The whole core against random programs with the chipset at work, and hard disk transfers at full CPU speed.
#   run_system.sh                  every CPU type with 2, 4 and 8 MB, then the disk
#   run_system.sh 0x03:8:81 ...    only these random programs, Main's CPU byte:mb:seed
# OUT=<dir>  where to build          JOBS=<n>  runs at the same time (default 4)
# MS=<n>     simulated time of a random program          REALPS=1  with the real PSRAM controller
set -eo pipefail
H=$(cd "$(dirname "$0")" && pwd)
O=${OUT:-$(mktemp -d)}
mkdir -p "$O/prog"
O=$(cd "$O" && pwd)
export O
OUT=$O bash "$H/build.sh"
gen() { python3 -IB "$H/../prog68k.py" "$@"; }

runs=("$@")
if [ $# = 0 ]; then
    runs=(0x03:8:81 0x03:4:41 0x03:2:21 0x23:8:82 0x23:4:42 0x23:2:22 0x22:8:83 0x62:4:43 0xA2:2:23 0x02:8:84 0x42:4:44 0x82:2:24)
fi
list=()
for x in "${runs[@]}"; do
    IFS=: read -r cpu mb seed <<< "$x"
    m=020; [ $((cpu & 3)) = 2 ] && m=030
    f="$O/prog/sys-$seed-$m-$mb"
    [ -f "$f.fast" ] || gen random "$f" --system --cpu $m --mb "$mb" --seed "$seed"
    mem=0x33; [ "$mb" = 4 ] && mem=0x23; [ "$mb" = 2 ] && mem=0x13
    list+=("--img $f --cpu $cpu --mem $mem --ms ${MS:-20} +lat=$((14 + seed % 20)) +latr=$((seed % 7 * 5))")
done
if [ $# = 0 ]; then
    gen hdf "$O/prog/disk.hdf"
    for m in 020 030; do
        for k in l w r q; do
            gen disk-read "$O/prog/read-$k-$m" --cpu $m --kinds $k
            gen disk-write "$O/prog/write-$k-$m" --cpu $m --kinds $k
        done
    done
    # what the CPU finds: all data there, DRQ first with the data at different speeds, long pauses in it
    for c in 020:0x03 020:0x23 030:0x02 030:0x22; do
        m=${c%:*}
        for k in l w r q; do
            list+=("--img $O/prog/read-$k-$m --cpu ${c#*:} --hdf $O/prog/disk.hdf --ms 60 --ide-fast --ide-pace 8 --ide-gap 400")
            [ $k = r ] || [ $k = q ] && list+=("--img $O/prog/read-$k-$m --cpu ${c#*:} --hdf $O/prog/disk.hdf --ms 60")
            [ $c = 020:0x23 ] || list+=("--img $O/prog/write-$k-$m --cpu ${c#*:} --hdf $O/prog/disk.hdf --ms 60")
        done
    done
fi
one() { cd "$O" && obj_system/Vtb_top $1 +hwquiet=1 2>&1 | grep -v '^- '; }
export -f one
printf '%s\n' "${list[@]}" | xargs -P "${JOBS:-4}" -I{} bash -c 'one "{}"' | tee "$O/result.txt" || true
n=$(grep -c '^PASS' "$O/result.txt" || true)
echo "$n of ${#list[@]} runs pass"
[ "$n" = "${#list[@]}" ] && ! grep -q '^FAIL\|MISMATCH\|wrong [1-9]\|end [1-9]' "$O/result.txt"
