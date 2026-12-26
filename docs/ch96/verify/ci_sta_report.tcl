# Step 1 V2, report-only: run with `quartus_sta -t docs/ch96/verify/ci_sta_report.tcl` after the compile.
# Prints how many registers the key `emu|` SDC patterns match in the Chameleon96 build. At Step 1 the Amiga is
# held in reset and trimmed, so only hps_io is expected to match; the full "every collection is non-empty"
# criterion is enforced from Step 11. Every command is wrapped so that this script can never fail the job.
catch {
    project_open Minimig_ch96 -revision Minimig_ch96
    create_timing_netlist
    read_sdc
    update_timing_netlist
    foreach pat {emu|hps_io|* emu|pll|* emu|minimig|* emu|ram1|* emu|ram2|* emu|ch96_diag|* emu|ch96_pll_ctrl|* emu|ch96_diag|det emu|ch96_diag|rgb_q* emu|ch96_diag|hex_overlay|*} {
        if {[catch {puts "CH96-STA registers matching $pat: [get_collection_size [get_registers -nowarn $pat]]"} err]} {
            puts "CH96-STA pattern $pat: error $err"
        }
    }
    catch {
        foreach_in_collection c [all_clocks] { puts "CH96-STA clock: [get_clock_info -name $c] period [get_clock_info -period $c]" }
    }
    # Step 2 V2: the clock uncertainty TimeQuest derives for each emu PLL output
    foreach i {0 1 2 3} {
        if {[catch {
            report_timing -setup -npaths 1 -detail full_path -file ch96_unc_$i.rpt \
                -to_clock [get_clocks "*pll_inst|altera_pll_i|*\[$i\]*|divclk"]
            set f [open ch96_unc_$i.rpt]
            foreach line [split [read $f] \n] {
                if {[regexp -nocase {uncertainty|latch clock|; slack } $line]} { puts "CH96-STA outclk$i: $line" }
            }
            close $f
        } err]} { puts "CH96-STA uncertainty outclk$i: error $err" }
    }
    delete_timing_netlist
}
catch { project_close }
puts "CH96-STA done"
