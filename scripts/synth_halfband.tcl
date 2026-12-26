# synth_halfband.tcl - out-of-context synthesis, place and route of halfband_x2.
# Run sim_halfband.py first: it writes sim_runs/halfband<stage>/coeff.dat.
# Output: build/halfband<stage>/
#
#   vivado -mode batch -nojournal -log build\hb1.log -source scripts\synth_halfband.tcl -tclargs 1
#
# Author: Juan Ignacio Morales
# Year:   2026

set root [file dirname [file dirname [file normalize [info script]]]]
set stage [expr {[llength $argv] ? [lindex $argv 0] : 1}]
set ncoeff [lindex {19 11 7 7} [expr {$stage - 1}]]
set period 8.138
set part xc7z045ffg900-2

set bd [file join $root build halfband$stage]
file mkdir $bd
# The source and the coefficient file go together, so that $readmemh finds it
file copy -force [file join $root rtl halfband_x2.v] $bd
file copy -force [file join $root sim_runs halfband$stage coeff.dat] $bd
cd $bd

set fh [open clk.xdc w]
puts $fh "create_clock -period $period -name clk \[get_ports clk\]"
close $fh

read_verilog halfband_x2.v
read_mem coeff.dat
read_xdc -mode out_of_context clk.xdc
synth_design -top halfband_x2 -part $part -mode out_of_context -generic NCoeff=$ncoeff
opt_design
place_design
route_design

report_utilization -file impl_utilization.rpt
report_timing_summary -file impl_timing.rpt

set wns [get_property SLACK [get_timing_paths -setup]]
set whs [get_property SLACK [get_timing_paths -hold]]
set dsp [llength [get_cells -hier -filter {REF_NAME == DSP48E1}]]
puts "RESULT HB$stage: DSP=$dsp WNS=$wns WHS=$whs"
