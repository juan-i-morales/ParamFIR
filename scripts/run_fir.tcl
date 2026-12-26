# run_fir.tcl - one set of parameters for the whole ParamFIR flow
#
# Author: Juan Ignacio Morales
# Year:   2026
#
# For every configuration the script:
#   1. runs fir_coeff.py to quantize the coefficients and write the test vector,
#   2. writes sim_cfg.vh so that the testbench uses exactly the same parameters,
#   3. simulates the DUT (Vivado xsim, or Icarus Verilog for a quick check),
#   4. runs check_sim.py to compare the simulated output with a bit-exact model.
# Everything is generated inside sim_runs/<config>/, so the sources are never
# modified. No Vivado project is needed: xvlog/xelab/xsim are called directly.
#
# Layout assumed (the Verilog files are located by name under <root>):
#   <root>/scripts/{fir_coeff.py, check_sim.py, run_fir.tcl}
#   <root>/rtl/{fir_param.v, firx2_param.v}
#   <root>/tb/{fir_param_tb.v, firx2_param_tb.v}
#
# Usage
# -----
#   Sweep over the configurations listed in SWEEP below (no arguments, or sweep=1;
#   any other key=value is then applied to every entry of the sweep):
#       vivado -mode batch -nojournal -nolog -source scripts/run_fir.tcl
#       tclsh scripts/run_fir.tcl sweep=1 simulator=iverilog
#   Single configuration, overriding any key of DEFAULTS:
#       vivado -mode batch -nojournal -nolog -source scripts/run_fir.tcl -tclargs dut=firx2_param taps=81 f_cut=4e6
#       tclsh scripts/run_fir.tcl dut=fir_param taps=31 nbits=12 simulator=iverilog
#   Waveform (xsim only), skipping the first 5 us:
#       vivado -mode batch -nojournal -nolog -source scripts/run_fir.tcl -tclargs vcd=1 vcd_skip_us=5
#   In Windows cmd, quote each key=value argument ("taps=14"): '=' is a separator
#   for .bat files and the argument would be split.
#
# Tested: xsim (Vivado 2021.2, Windows) and Icarus Verilog. The VCD dump
# (vcd=1) and the signal names in log_vcd are not verified.

# --------------------------------------------------------------------------
# Configuration
# --------------------------------------------------------------------------
array set DEFAULTS {
    dut         fir_param
    taps        14
    nbits       16
    data_bits   {}
    f_clk       50e6
    f_cut       {}
    f1          2e5
    f2          8e6
    ndata       1000
    coeff_file  {}
    simulator   xsim
    vcd         0
    vcd_skip_us 0
    plots       none
    python      {}
    exit        1
}
# nbits      : coefficient word length (CoeffBits); also DataBits unless data_bits is set
# data_bits  : data word length (DataBits), empty = nbits
# f_cut      : empty = f_clk/25 (fir_param) or f_clk/4 (firx2_param);
#              ignored when coeff_file is given
# For firx2_param the test tones are sampled at f_clk/2 and each sample is held
# for two clock cycles.
# coeff_file : floating-point coefficients (e.g. from MATLAB), empty = design in Python
# plots      : none | save (PNG files in the run directory)
# exit       : 1 = exit with status 1 on failure (use 0 in the Vivado GUI console)

# Configurations run when no key=value is given on the command line.
set SWEEP {
    {dut fir_param   taps 14 nbits 16}
    {dut fir_param   taps 31 nbits 12}
    {dut fir_param   taps 14 nbits 16 data_bits 12}
    {dut firx2_param taps 81 nbits 16 f_cut 12.5e6}
}

# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------
set here [file dirname [file normalize [info script]]]
set root [file dirname $here]

# Vivado sets its own Python variables; they break an external interpreter.
unset -nocomplain env(PYTHONHOME) env(PYTHONPATH)

proc fail {msg} { error "run_fir: $msg" }

# Recursive search by file name, skipping Vivado output folders and sim_runs.
proc find_file {dir name} {
    set hit [glob -nocomplain -types f -directory $dir $name]
    if {[llength $hit]} { return [lindex $hit 0] }
    foreach sub [glob -nocomplain -types d -directory $dir *] {
        set tail [file tail $sub]
        if {[string match .* $tail] || [string match *.runs $tail] || [string match *.cache $tail]
            || [string match *.sim $tail] || [string match *.hw $tail]
            || [string match *.ip_user_files $tail] || $tail eq "sim_runs"} { continue }
        set r [find_file $sub $name]
        if {$r ne ""} { return $r }
    }
    return ""
}

proc require_file {name} {
    global root
    set f [find_file $root $name]
    if {$f eq ""} { fail "$name not found under $root" }
    return $f
}

# Run an external command, append its output to a log file, fail on non-zero exit.
proc run_cmd {logfile args} {
    puts "  \$ [join $args { }]"
    set rc [catch {exec {*}$args 2>@1} out opts]
    set fh [open $logfile a]
    puts $fh "\$ [join $args { }]\n$out\n"
    close $fh
    if {$rc} {
        set code [dict get $opts -errorcode]
        set tail [join [lrange [split $out \n] end-9 end] \n]
        if {[lindex $code 0] eq "CHILDSTATUS"} {
            fail "command failed (exit [lindex $code 2]): [lindex $args 0]\n$tail"
        }
        fail "could not run [lindex $args 0]: $out"
    }
    return $out
}

proc count_values {path} {
    set fh [open $path r]
    set n 0
    foreach line [split [read $fh] \n] { if {[string trim $line] ne ""} { incr n } }
    close $fh
    return $n
}

# --------------------------------------------------------------------------
# One configuration
# --------------------------------------------------------------------------
proc run_one {overrides} {
    global DEFAULTS here root tcl_platform
    array set c [array get DEFAULTS]
    foreach {k v} $overrides {
        if {![info exists DEFAULTS($k)]} { fail "unknown key '$k'" }
        set c($k) $v
    }
    if {$c(dut) ne "fir_param" && $c(dut) ne "firx2_param"} { fail "dut must be fir_param or firx2_param" }
    if {$c(simulator) ne "xsim" && $c(simulator) ne "iverilog"} { fail "simulator must be xsim or iverilog" }
    if {$c(data_bits) eq ""} { set c(data_bits) $c(nbits) }

    set win [expr {$tcl_platform(platform) eq "windows"}]
    set py $c(python)
    if {$py eq ""} { set py [expr {$win ? "python" : "python3"}] }
    set ext [expr {$win ? ".bat" : ""}]

    # Run directory
    set tag "$c(dut)_t$c(taps)_c$c(nbits)_d$c(data_bits)"
    if {$c(coeff_file) ne ""} { set tag "$c(dut)_[file rootname [file tail $c(coeff_file)]]_c$c(nbits)_d$c(data_bits)" }
    set rd [file join $root sim_runs $tag]
    file delete -force $rd
    file mkdir $rd
    set log [file join $rd run.log]
    puts "\n=== $tag ==="

    # 1. Coefficients and test vector
    set args [list --project-root $rd --plots $c(plots) --fig-dir [file join $rd figures] \
                   --nbits $c(nbits) --data-bits $c(data_bits) --f-clk $c(f_clk) \
                   --f1 $c(f1) --f2 $c(f2) --vector-length $c(ndata)]
    if {$c(dut) eq "firx2_param"} {
        lappend args --hold 2
        if {$c(f_cut) eq ""} { set c(f_cut) [expr {$c(f_clk) / 4.0}] }
    }
    if {$c(coeff_file) ne ""} {
        lappend args --coeff-file [file normalize $c(coeff_file)]
    } else {
        lappend args --taps $c(taps)
        if {$c(f_cut) ne ""} { lappend args --f-cut $c(f_cut) }
    }
    run_cmd $log $py [file join $here fir_coeff.py] {*}$args

    set coeff_src [lindex [glob -nocomplain -directory [file join $rd ParamFIR.srcs data_1] M*_coefficients.dat] 0]
    if {$coeff_src eq ""} { fail "fir_coeff.py did not write a coefficient file" }
    set ncoeff [count_values $coeff_src]
    set coeff_name [file tail $coeff_src]
    file copy -force $coeff_src [file join $rd $coeff_name]
    file copy -force [file join $rd ParamFIR.srcs sim_1 data input_signal.dat] [file join $rd input_signal.dat]
    file delete -force [file join $rd ParamFIR.srcs]

    # 2. Configuration shared with the testbench
    set fh [open [file join $rd sim_cfg.vh] w]
    puts $fh "// Generated by run_fir.tcl, do not edit."
    puts $fh "parameter DataBits   = $c(data_bits);"
    puts $fh "parameter CoeffBits  = $c(nbits);"
    puts $fh "parameter NCoeff     = $ncoeff;"
    puts $fh "parameter Coeff_File = \"$coeff_name\";"
    puts $fh "parameter NData      = $c(ndata);"
    close $fh

    # Copy the sources that are simulated, so the run is self-contained
    set tb "$c(dut)_tb"
    file copy -force [require_file $c(dut).v] $rd
    file copy -force [require_file $tb.v] $rd

    # 3. Simulation
    set cwd [pwd]
    cd $rd
    if {[catch {
        if {$c(simulator) eq "iverilog"} {
            run_cmd $log iverilog -g2012 -DSIM_CFG -o sim.vvp $tb.v $c(dut).v
            set simout [run_cmd $log vvp sim.vvp]
        } else {
            set dump [open dump.tcl w]
            if {$c(vcd_skip_us) > 0} { puts $dump "run $c(vcd_skip_us) us" }
            if {$c(vcd)} {
                puts $dump "open_vcd waves.vcd"
                # clk and rst are needed to sample the data at the clock edges.
                # A missing signal only prints a warning in the xsim log.
                puts $dump "foreach s \{clk rst data_in data_out\} \{"
                puts $dump "    if \{\[catch \{log_vcd \[get_objects /$tb/\$s\]\} err\]\} \{ puts \"WARNING: \$s not logged: \$err\" \}"
                puts $dump "\}"
            }
            puts $dump "run all"
            if {$c(vcd)} { puts $dump "flush_vcd\nclose_vcd" }
            puts $dump "quit"
            close $dump
            run_cmd $log xvlog$ext -d SIM_CFG $c(dut).v $tb.v
            set elab [list xelab$ext $tb -s tb_sim]
            if {$c(vcd)} { lappend elab -debug typical }
            run_cmd $log {*}$elab
            set simout [run_cmd $log xsim$ext tb_sim -tclbatch dump.tcl -log xsim.log]
        }
    } err]} {
        cd $cwd
        error $err
    }
    cd $cwd

    # The testbench prints the parameters it really used: catch a stale sim_cfg.vh.
    set want "CFG: DataBits=$c(data_bits) CoeffBits=$c(nbits) NCoeff=$ncoeff NData=$c(ndata) Coeff_File=$coeff_name"
    if {[string first $want $simout] < 0} { fail "the testbench did not use the generated sim_cfg.vh" }

    # 4. Bit-exact check
    set res [run_cmd $log $py [file join $here check_sim.py] --dut $c(dut) \
                 --coeff-file [file join $rd $coeff_name] --signal-file [file join $rd input_signal.dat] \
                 --out [file join $rd out.txt] --data-bits $c(data_bits) --coeff-bits $c(nbits)]
    puts "  [string trim $res]"
    if {$c(vcd) && $c(simulator) eq "xsim"} { puts "  waveform: [file join $rd waves.vcd]" }
    return $c(exit)
}

# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------
set cli {}
set sweep 0
foreach a $argv {
    if {![regexp {^([a-z_0-9]+)=(.*)$} $a -> k v]} { fail "arguments must be key=value, got '$a'" }
    if {$k eq "sweep"} { set sweep $v } else { lappend cli $k $v }
}
if {$sweep || [llength $argv] == 0} {
    # Sweep: command-line keys apply to every entry; the entry's own keys win.
    set configs {}
    foreach entry $SWEEP { lappend configs [concat $cli $entry] }
} else {
    set configs [list $cli]
}

set failures 0
set summary {}
set do_exit 1
foreach cfg $configs {
    set label [join $cfg " "]
    if {[catch {set do_exit [run_one $cfg]} err]} {
        incr failures
        puts "  FAIL: $err"
        lappend summary [list FAIL $label]
    } else {
        lappend summary [list PASS $label]
    }
}

puts "\n--- Summary ---"
foreach s $summary { puts [format "%-5s %s" [lindex $s 0] [lindex $s 1]] }
puts "[expr {[llength $configs] - $failures}] of [llength $configs] configurations passed"

if {$do_exit} { exit [expr {$failures > 0}] }
