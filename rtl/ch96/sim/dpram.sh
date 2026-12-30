# Verilator 5.032 cannot parse default values on the simulation model's
# input ports. All users here omit CS/enable (default high). Missing write
# enables default low in Verilator, as they do in the original model.
sed -E "/^\s*input/s/ = (1'b[01]|'0)//; /^assign q_|^\s*if/s/(enable|cs)_[ab]/1'b1/g" \
    sim/system/sim_lib/dpram.sv > "$o/dpram.sv"
