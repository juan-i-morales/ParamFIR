# impl.tcl - place and route of the out-of-context checkpoint from synth.tcl.
# Output: build/<config>/ impl.dcp, impl_utilization.rpt, impl_timing.rpt
# Use the same arguments as in synth.tcl.
#
#   vivado -mode batch -nojournal -nolog -source scripts/impl.tcl

source [file join [file dirname [file normalize [info script]]] common.tcl]

proc run_impl {cfg} {
    global root
    if {![llength [info commands route_design]]} { fail "run impl.tcl with vivado -mode batch -source" }

    set tag [run_tag $cfg]
    set rd [file join $root build $tag]
    set dcp [file join $rd synth.dcp]
    if {![file exists $dcp]} { fail "$dcp not found: run synth.tcl first" }
    puts "\n=== implementation: $tag ==="

    set rc [catch {
        open_checkpoint $dcp
        opt_design
        place_design
        phys_opt_design
        route_design
        write_checkpoint -force [file join $rd impl.dcp]
        report_utilization -file [file join $rd impl_utilization.rpt]
        report_timing_summary -file [file join $rd impl_timing.rpt]
        set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
        puts "  WNS (ns): $wns"
    } err]
    catch {close_project}
    if {$rc} { fail $err }
    if {$wns ne "" && $wns < 0} { fail "timing not met (WNS = $wns ns)" }
}

run_all run_impl
