# common.tcl - configuration and helpers shared by the ParamFIR scripts.
# It is sourced by sim.tcl, synth.tcl, impl.tcl and matlab.tcl; do not run it.
#
# Author: Juan Ignacio Morales
# Year:   2026
#
# Arguments of every script are key=value pairs. With no arguments (or sweep=1)
# the script runs all the configurations in SWEEP. In Windows cmd, quote each
# argument ("taps=14").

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
    part        xc7z045ffg900-2
    docs        0
    stim        tones
    exit        1
}
# nbits      : coefficient word length (CoeffBits); also DataBits unless data_bits is set
# data_bits  : data word length (DataBits), empty = nbits
# f_cut      : empty = f_clk/25 (fir_param) or f_clk/4 (firx2_param);
#              ignored when coeff_file is given
# For firx2_param the test tones are sampled at f_clk/2 and each sample is held
# for two clock cycles.
# coeff_file : floating-point coefficients (e.g. from MATLAB), empty = design in Python
# part       : FPGA part for synth.tcl and impl.tcl (default: ZC706 board)
# docs       : matlab.tcl only, 1 = copy the figures to docs/figures
# plots      : none | save (PNG files in the run directory)
# exit       : 1 = exit with status 1 on failure (use 0 in the Vivado GUI console)

# Configurations run when no key=value is given on the command line.
set SWEEP {
    {dut fir_param   taps 14 nbits 16}
    {dut fir_param   taps 31 nbits 12}
    {dut fir_param   taps 14 nbits 16 data_bits 12}
    {dut firx2_param taps 81 nbits 16 f_cut 4e6}
}

set here [file dirname [file normalize [info script]]]
set root [file dirname $here]

# Vivado sets its own Python variables; they break an external interpreter.
unset -nocomplain env(PYTHONHOME) env(PYTHONPATH)

proc fail {msg} { error "ParamFIR: $msg" }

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

# Full configuration: DEFAULTS plus the given key/value pairs.
proc make_config {overrides} {
    global DEFAULTS tcl_platform
    array set c [array get DEFAULTS]
    foreach {k v} $overrides {
        if {![info exists DEFAULTS($k)]} { fail "unknown key '$k'" }
        set c($k) $v
    }
    if {$c(dut) ne "fir_param" && $c(dut) ne "firx2_param"} { fail "dut must be fir_param or firx2_param" }
    if {$c(simulator) ne "xsim" && $c(simulator) ne "iverilog"} { fail "simulator must be xsim or iverilog" }
    if {$c(data_bits) eq ""} { set c(data_bits) $c(nbits) }
    if {$c(stim) ne "tones" && $c(stim) ne "noise"} { fail "stim must be tones or noise" }
    if {$c(stim) eq "noise" && $c(dut) ne "fir_param"} { fail "stim=noise only supports fir_param" }


    set win [expr {$tcl_platform(platform) eq "windows"}]
    if {$c(python) eq ""} { set c(python) [expr {$win ? "python" : "python3"}] }

    return [array get c]
}

# Name of the folder of a configuration, e.g. fir_param_t14_c16_d16
proc run_tag {cfg} {
    array set c $cfg
    set tag "$c(dut)_t$c(taps)_c$c(nbits)_d$c(data_bits)"
    if {$c(coeff_file) ne ""} { set tag "$c(dut)_[file rootname [file tail $c(coeff_file)]]_c$c(nbits)_d$c(data_bits)" }
    if {$c(stim) eq "noise"} { append tag "_noise" }
    return $tag
}

# Run fir_coeff.py inside directory rd. Leaves the coefficient file and
# input_signal.dat there and returns {coefficient_file_name number_of_taps}.
proc make_coeffs {cfg rd log} {
    global here
    array set c $cfg
    set py $c(python)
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

    return [list $coeff_name $ncoeff]
}

# Run "body_proc cfg" for every requested configuration and print a summary.
proc run_all {body_proc} {
    global argv SWEEP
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
    if {[catch {
        set c [make_config $cfg]
        set do_exit [dict get $c exit]
        $body_proc $c
    } err]} {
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
}
