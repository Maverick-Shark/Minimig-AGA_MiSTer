#!/bin/bash
# Compare the template's pad model to an illustrative later SIO launch.
# Both settings are simulations. The loan pins have no output timing model.
set -eu
cd "$(dirname "$0")/../../../template/sys/psram"
out=${OUT:-$(mktemp -d)}
mkdir -p "$out"
for sio in 0.3 2.5; do
    # Keep CE# at the template's 0.3 ns delay relative to SCLK.
    sed -E "/@\\(o(e)?\\)/s/D_FWD \\+ 0\\.3/D_FWD + $sio/" sim/tb_psram_pair.sv > "$out/tb-pair.sv"
    [[ $(grep -E "@\(o(e)?\)" "$out/tb-pair.sv" | grep -Fc "D_FWD + $sio") == 2 ]]
    for pad in 5.0 6.5 8.5; do
        log="$out/pair-$sio-$pad.log"
        iverilog -g2012 -s tb_psram_pair -DD_FWD=$pad -DD_BACK=$pad -o "$out/pair" \
            "$out/tb-pair.sv" sim/aps6404l_model.sv psram.sv psram_pair.sv psram_cal3.sv psram_dps.sv
        vvp "$out/pair" > "$log"
        echo "SIO delay $sio ns, pad delay $pad ns"
        grep -E 'calibration|strobe|CE#|RESULT:' "$log"
        grep -q 'RESULT: PASS' "$log"
        if grep -q 'MODEL: t' "$log"; then
            echo "Signal timing warning in $log"
            grep -m1 'MODEL: t' "$log"
            if [[ $sio == 2.5 ]]; then exit 1; fi
        fi
    done
done
