# quartus_sta -t docs/ch96/verify/ci_worst_paths.tcl <project>
# Prints the paths that miss setup or hold timing, for both slow corners (CI log).
set project [lindex $quartus(args) 0]
project_open $project
foreach model {slow_100 slow_m40} temp {100 -40} {
	create_timing_netlist
	set_operating_conditions -model slow -voltage 1100 -temperature $temp
	read_sdc
	update_timing_netlist
	report_clocks -file clocks_$model.txt
	report_timing -setup -npaths 25 -less_than_slack 0.000 -detail summary -file paths_$model.txt
	report_timing -setup -npaths 3 -less_than_slack 0.000 -detail path_only -file worst_$model.txt
	report_timing -hold -npaths 10 -less_than_slack 0.000 -detail summary -file hold_$model.txt
	delete_timing_netlist
}
project_close
