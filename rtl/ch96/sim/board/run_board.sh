#!/bin/bash
# Makes boardtest.rom, the test for the real board: a file that Main loads in place of a Kickstart.
#   run_board.sh OUT.rom
# The simulation runs a short version for both CPU classes with 2, 4 and 8 MB and notes what the random programs leave
# behind. These results go into the ROM. Then every CPU type runs it once more and has to show no error.
# OUT=<dir>   where to build            JOBS=<n>  runs at the same time (default 4)
set -eo pipefail
H=$(cd "$(dirname "$0")" && pwd)
ROM=$(realpath -m "${1:?usage: run_board.sh OUT.rom}")
O=${OUT:-$(mktemp -d)}
mkdir -p "$O"
export O=$(cd "$O" && pwd)
OUT=$O bash "$H/../system/build.sh"
one() {                              # Main's CPU byte:MB  ->  the lines the ROM sends to the serial port
    IFS=: read -r rom cpu mb <<< "$1"
    mem=0x33; [ "$mb" = 4 ] && mem=0x23; [ "$mb" = 2 ] && mem=0x13
    ms=150; [ "$cpu" = 0x23 ] && ms=200                 # one pass and a little more, the 68EC020 is slow
    cd "$O" && obj_system/Vtb_top --rom "$rom" --cpu "$cpu" --mem $mem --ms $ms --frame "$O/$cpu-$mb.ppm" +hwquiet=1 2>&1 |
        grep -v '^- ' > "$O/$cpu-$mb.txt" || true
    grep -q '^PASS 0*1 ' "$O/$cpu-$mb.txt" || echo "cpu $cpu, $mb MB: no complete pass" >&2
}
export -f one
all() { for x in "${@:2}"; do echo "$1:$x"; done | xargs -P "${JOBS:-4}" -I{} bash -c 'one {}'; }
B="python3 -IB $H/boardtest.py"

if [ ! -f "$O/results.txt" ]; then
    $B "$O/short.rom" --quick
    all "$O/short.rom" 0x03:2 0x03:4 0x03:8 0x02:2 0x02:4 0x02:8
    cat "$O"/0x0[23]-[248].txt | grep '^SIG' | sort -u > "$O/results.txt"
    n=$(cut -d' ' -f2,3 "$O/results.txt" | sort | uniq -d | wc -l)
    [ "$n" = 0 ] || { echo "$n programs gave two different results"; exit 1; }
fi
$B "$O/short2.rom" --quick --results "$O/results.txt"
$B "$ROM" --results "$O/results.txt"
all "$O/short2.rom" 0x03:2 0x03:4 0x03:8 0x23:8 0x02:4 0x02:8 0x22:8 0x22:2
bad=0
for x in 0x03-2 0x03-4 0x03-8 0x23-8 0x02-4 0x02-8 0x22-8 0x22-2; do
    r=$(grep -m1 '^PASS 0*1 ' "$O/$x.txt" || echo "none")
    echo "$x MB: $r"
    [ "$r" = "PASS 00000001 00000000 " ] || bad=1
done
exit $bad
