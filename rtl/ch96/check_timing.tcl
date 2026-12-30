# Quartus 17 may write either "Setup Summary" or "<corner> Model Setup
# Summary". Check both formats before the reusable workflow publishes.
if {[lindex $quartus(args) 0] ne "compile"} {return}
set project [lindex $quartus(args) 1]
set revision [lindex $quartus(args) 2]

if {[string match "*quartus_sta*" [info nameofexecutable]]} {
    project_open $project -revision $revision
    create_timing_netlist
    read_sdc
    update_timing_netlist
    foreach kind {setup hold} {
        foreach_in_collection p [get_timing_paths -$kind -npaths 12 -nworst 1] {
            set src [get_node_info -name [get_path_info $p -from]]
            set dst [get_node_info -name [get_path_info $p -to]]
            puts "CH96_PATH $kind [get_path_info $p -slack] ns: $src -> $dst"
        }
    }
    delete_timing_netlist
    project_close
    return
}

# A build with a permanently bypassed mirror can still meet timing.
# Require the complete data and tag array in the Quartus RAM summary.
if {$revision eq "Minimig_chip"} {
    set f [open [file join output_files $revision.map.rpt] r]
    set cache_found 0
    while {[gets $f line] >= 0} {
        if {[regexp {ram2_chip:mirror.*lines_rtl.*M10K.*; +18,?944 +;} $line]} {
            set cache_found 1
            break
        }
    }
    close $f
    if {!$cache_found} {error "CH96: missing 256 x 74 RAM2 cache, withholding this RBF"}
    post_message -type info "CH96: verified RAM2 cache in M10K"
}

set f [open [file join output_files $revision.sta.rpt] r]
set errors 0
set check ""
array set seen {Setup 0 Hold 0}
while {[gets $f line] >= 0} {
    if {[regexp {^; (?:.*Model )?(Setup|Hold) Summary +;} $line -> check]} {continue}
    if {[string trim $line] eq ""} {set check ""}
    if {$check eq ""} {continue}
    if {![regexp {^; ([^;]+); +(-?[0-9]+\.[0-9]+) +;} $line -> clock slack]} {continue}
    incr seen($check)
    set minimum 0.0
    # SDC starts in PAL. NTSC shortens periods by about 0.9 percent.
    if {$check eq "Setup" && [regexp {clocks_ch96.*counter\[([023])\]} $clock -> i]} {
        set minimum [lindex {0.066 0 0.082 0.327} $i]
    }
    if {$slack < $minimum} {
        incr errors
        post_message -type warning "CH96: $check [string trim $clock] $slack ns, need $minimum ns"
    }
}
close $f
if {!$seen(Setup) || !$seen(Hold)} {error "CH96: missing setup or hold summary"}
if {$errors} {
    set sta [file join $quartus(binpath) quartus_sta]
    catch {exec $sta -t [info script] {*}$quartus(args) 2>@1} report
    foreach line [split $report "\n"] {
        if {[string match "*CH96_PATH*" $line]} {post_message -type warning $line}
    }
    post_message -type error "CH96: timing check failed, withholding this RBF"
    qexit -error
}
post_message -type info "CH96: checked $seen(Setup) setup and $seen(Hold) hold results"

# Quartus 17 runs only the last POST_FLOW_SCRIPT_FILE assignment.
# Keep the template's pad placement and capture-skew check in the flow.
source [file join template sys psram psram_place_check.tcl]
