# Adapt only this revision's copy of sys_top. Keep the template gitlink,
# HPS locations, safe terminators and sys.qip file list intact.
proc chip_read_file {name} {
    set f [open $name r]
    set text [read $f]
    close $f
    return $text
}
proc chip_replace {src old new} {
    set n [string first $old $src]
    if {$n < 0 || [string first $old $src [expr {$n+1}]] >= 0} {
        error "Unexpected Chameleon96 template, check hook $old"
    }
    return [string map [list $old $new] $src]
}
proc chip_overlay {} {
    set src [chip_read_file template/sys/sys_top.v]
    set src [chip_replace $src {.ram2_clk(clk_audio)} {.ram2_clk(chip_clk)}]
    foreach pin {address burstcount waitrequest readdata readdatavalid read writedata byteenable write} {
        set src [chip_replace $src ".ram2_${pin}(ram2_$pin)" ".ram2_${pin}(phy_$pin)"]
    }
    set src [chip_replace $src {sysmem_lite sysmem} {`include "rtl/ch96/ram2/port_wiring.vh"
sysmem_lite sysmem}]
    set src [chip_replace $src {.CLK_50M(FPGA_CLK2_50),} {.chip_clk(chip_clk),
    `include "rtl/ch96/ram2/chip_connect.vh"
    .CLK_50M(FPGA_CLK2_50),}]
    chip_write_file sys_top_chip.v $src
    set qip [chip_read_file template/sys/sys.qip]
    set qip [chip_replace $qip {[file join $::quartus(qip_path) sys_top.v ]} sys_top_chip.v]
    chip_write_file sys_chip.qip [string map [list {$::quartus(qip_path)} template/sys/] $qip]
}
proc chip_write_file {dest src} {
    if {![file exists $dest] || [chip_read_file $dest] ne $src} {
        set f [open $dest w]
        puts -nonewline $f $src
        close $f
    }
}
chip_overlay
