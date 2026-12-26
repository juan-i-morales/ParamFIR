# synth_chain.tcl - out-of-context synthesis, place and route of chain_x16.
# Run sim_chain.py first: it writes the coefficient files in sim_runs/chain_x16.
# Output: build/chain_x16/
#
#   vivado -mode batch -nojournal -log build\chain.log -source scripts\synth_chain.tcl
#
# Author: Juan Ignacio Morales
# Year:   2026

set root [file dirname [file dirname [file normalize [info script]]]]
set period 8.138
set part xc7z045ffg900-2
set rtl {chain_x16.v fir_sym.v halfband_x2.v}
set mem {coeff_ch.dat coeff_hb1.dat coeff_hb2.dat coeff_hb3.dat coeff_hb4.dat}

set bd [file join $root build chain_x16]
file mkdir $bd
# Sources and coefficient files go together, so that $readmemh finds them
foreach f $rtl { file copy -force [file join $root rtl $f] $bd }
foreach f $mem { file copy -force [file join $root sim_runs chain_x16 $f] $bd }
cd $bd

set fh [open clk.xdc w]
puts $fh "create_clock -period $period -name clk \[get_ports clk\]"
close $fh

read_verilog $rtl
read_mem $mem
read_xdc -mode out_of_context clk.xdc
synth_design -top chain_x16 -part $part -mode out_of_context
opt_design
place_design
route_design

report_utilization -file impl_utilization.rpt
report_timing_summary -file impl_timing.rpt

set wns [get_property SLACK [get_timing_paths -setup]]
set whs [get_property SLACK [get_timing_paths -hold]]
set dsp [llength [get_cells -hier -filter {REF_NAME == DSP48E1}]]
puts "RESULT chain_x16: DSP=$dsp WNS=$wns WHS=$whs"
