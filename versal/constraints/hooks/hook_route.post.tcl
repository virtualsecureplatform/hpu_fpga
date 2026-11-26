# BSD 3-Clause Clear License
# Copyright © 2025 ZAMA. All rights reserved.

# Put here commands to be applied post route_design.

# Remove the opt-in placement/routing margin (HPU_OVERCONSTRAIN_NS) before timing is judged.
if {[info exists ::env(HPU_OVERCONSTRAIN_NS)] && $::env(HPU_OVERCONSTRAIN_NS) > 0} {
  set_clock_uncertainty -setup 0 [get_clocks prc_clk]
  puts "HPU overconstraint removed after route_design"
}

# Opt-in recovery of a small setup miss (HPU_POST_ROUTE_PHYSOPT=1). Does nothing when
# routing meets timing, so the default flow is unchanged.
if {[info exists ::env(HPU_POST_ROUTE_PHYSOPT)] && $::env(HPU_POST_ROUTE_PHYSOPT) eq "1"} {
  set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
  puts "HPU post-route: routed WNS $wns ns"
  for {set round 1} {$round <= 3 && $wns < 0} {incr round} {
    phys_opt_design -directive AggressiveExplore
    set previous $wns
    set wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
    puts "HPU post-route: phys_opt round $round WNS $wns ns"
    if {$wns <= $previous} { break }
  }
  report_timing_summary -max_paths 100 -file post_route_physopt_timing_summary.rpt
}
