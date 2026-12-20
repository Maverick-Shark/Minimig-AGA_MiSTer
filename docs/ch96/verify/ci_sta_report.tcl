# Step 1 V2, report-only: run with `quartus_sta -t docs/ch96/verify/ci_sta_report.tcl` after the compile.
# Prints how many registers the key `emu|` SDC patterns match in the Chameleon96 build. At Step 1 the Amiga is
# held in reset and trimmed, so only hps_io is expected to match; the full "every collection is non-empty"
# criterion is enforced from Step 11. Every command is wrapped so that this script can never fail the job.
catch {
    project_open Minimig_ch96 -revision Minimig_ch96
    create_timing_netlist
    read_sdc
    update_timing_netlist
    foreach pat {emu|hps_io|* emu|pll|* emu|minimig|* emu|ram1|* emu|ram2|*} {
        if {[catch {puts "CH96-STA registers matching $pat: [get_collection_size [get_registers -nowarn $pat]]"} err]} {
            puts "CH96-STA pattern $pat: error $err"
        }
    }
    catch {
        foreach_in_collection c [all_clocks] { puts "CH96-STA clock: [get_clock_info -name $c] period [get_clock_info -period $c]" }
    }
    delete_timing_netlist
}
catch { project_close }
puts "CH96-STA done"
