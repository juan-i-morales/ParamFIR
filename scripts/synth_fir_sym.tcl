# synth_fir_sym.tcl - out-of-context synthesis, place and route of fir_sym.
# Run sim_fir_sym.py first: it writes sim_runs/fir_sym_div16/coeff.dat.
# Output: build/fir_sym/
#
#   vivado -mode batch -nojournal -log build\fir_sym.log -source scripts\synth_fir_sym.tcl
#
# Author: Juan Ignacio Morales
# Year:   2026

set root [file dirname [file dirname [file normalize [info script]]]]
set period 8.138
set part xc7z045ffg900-2

set bd [file join $root build fir_sym]
file mkdir $bd
# The source and the coefficient file go together, so that $readmemh finds it
file copy -force [file join $root rtl fir_sym.v] $bd
file copy -force [file join $root sim_runs fir_sym_div16 coeff.dat] $bd
cd $bd

set fh [open clk.xdc w]
puts $fh "create_clock -period $period -name clk \[get_ports clk\]"
close $fh

read_verilog fir_sym.v
read_mem coeff.dat
read_xdc -mode out_of_context clk.xdc
synth_design -top fir_sym -part $part -mode out_of_context
opt_design
place_design
route_design

report_utilization -file impl_utilization.rpt
report_timing_summary -file impl_timing.rpt

set wns [get_property SLACK [get_timing_paths -setup]]
set whs [get_property SLACK [get_timing_paths -hold]]
set dsp [llength [get_cells -hier -filter {REF_NAME == DSP48E1}]]
puts "RESULT fir_sym: DSP=$dsp WNS=$wns WHS=$whs"
