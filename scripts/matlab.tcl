# matlab.tcl - analyze the VCD of each simulation with MATLAB (R2019a or later).
# Needs sim_runs/<config>/waves.vcd, i.e. run sim.tcl with vcd=1 first.
# docs=1 copies the figures to docs/figures (default configurations only).
#
#   tclsh scripts/matlab.tcl
#   vivado -mode batch -nojournal -nolog -source scripts/matlab.tcl -tclargs sweep=1 docs=1

source [file join [file dirname [file normalize [info script]]] common.tcl]

proc run_matlab {cfg} {
    global root
    array set c $cfg
    set tag [run_tag $cfg]
    set rd [file join $root sim_runs $tag]
    if {![file exists [file join $rd waves.vcd]]} { fail "$tag: waves.vcd not found, run sim.tcl with vcd=1" }
    puts "\n=== matlab: $tag ==="

    set m [file join $root matlab]
    set code "addpath('$m'); r = analyze_fir_vcd('$rd'); assert(r.pass, 'not bit-exact');"
    puts [run_cmd [file join $rd matlab.log] matlab -batch $code]

    # Figures used by the README
    set name ""
    if {$tag in {fir_param_t14_c16_d16 firx2_param_t81_c16_d16}} { set name $c(dut) }
    if {$c(docs) && $name ne ""} {
        foreach kind {time frequency} {
            file copy -force [file join $rd analysis_$kind.png] \
                [file join $root docs figures matlab_${name}_$kind.png]
        }
        puts "  figures copied to docs/figures"
    }
}

run_all run_matlab
