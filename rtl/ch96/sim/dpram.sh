# Verilator 5.032 cannot parse default values on the simulation model's
# input ports. Clock enables and CS are high when not connected (tri1).
# Missing write enables default low in Verilator, as they do in the original model.
sed -E "/^\s*input/{s/ = 1'b1//; t e; s/ = (1'b0|'0)//; b; :e; s/input /input tri1 /}" \
    sim/system/sim_lib/dpram.sv > "$o/dpram.sv"
