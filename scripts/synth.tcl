# synth.tcl - out-of-context synthesis, no Vivado project.
# Measures resources and timing of the filter alone (no pins, no bitstream).
# Output: build/<config>/ synth.dcp, synth_utilization.rpt, synth_timing.rpt
#
#   vivado -mode batch -nojournal -nolog -source scripts/synth.tcl
#   vivado -mode batch -nojournal -nolog -source scripts/synth.tcl -tclargs dut=firx2_param taps=81 f_cut=4e6

source [file join [file dirname [file normalize [info script]]] common.tcl]

proc run_synth {cfg} {
    global root
    array set c $cfg
    if {![llength [info commands synth_design]]} { fail "run synth.tcl with vivado -mode batch -source" }

    set tag [run_tag $cfg]
    set rd [file join $root build $tag]
    file delete -force $rd
    file mkdir $rd
    puts "\n=== synthesis: $tag ($c(part)) ==="
    lassign [make_coeffs $cfg $rd [file join $rd run.log]] coeff_name ncoeff

    # Clock constraint from f_clk (period in ns)
    set period [format %.3f [expr {1e9 / $c(f_clk)}]]
    set xdc [file join $rd clk.xdc]
    set fh [open $xdc w]
    puts $fh "create_clock -period $period -name clk \[get_ports clk\]"
    puts $fh "set_property HD.CLK_SRC BUFGCTRL_X0Y0 \[get_ports clk\]"
    close $fh

    set cwd [pwd]
    cd $rd
    set rc [catch {
        create_project -in_memory -part $c(part)
        read_verilog [require_file rtl/$c(dut).v]
        read_mem [file join $rd $coeff_name]
        read_xdc -mode out_of_context $xdc
        synth_design -top $c(dut) -part $c(part) -mode out_of_context \
            -generic DataBits=$c(data_bits) -generic CoeffBits=$c(nbits) \
            -generic NCoeff=$ncoeff -generic "Coeff_File=\"$coeff_name\""
        write_checkpoint -force synth.dcp
        report_utilization -file synth_utilization.rpt
        report_timing_summary -file synth_timing.rpt
        report_results $rd
    } err]
    catch {close_project}
    cd $cwd
    if {$rc} { fail $err }
}

# Short summary on the console
proc report_results {rd} {
    set dsp [llength [get_cells -hierarchical -filter {REF_NAME =~ DSP48*}]]
    set lut [llength [get_cells -hierarchical -filter {REF_NAME =~ LUT*}]]
    set ff  [llength [get_cells -hierarchical -filter {REF_NAME =~ FD*}]]
    set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
    puts "  DSP48: $dsp  LUT cells: $lut  FF: $ff  WNS (ns): $wns"
    if {$dsp == 0 && $lut == 0} {
        puts "  WARNING: empty logic, check in the log that the coefficient file was read"
    }
    puts "  reports: $rd"
}

run_all run_synth
