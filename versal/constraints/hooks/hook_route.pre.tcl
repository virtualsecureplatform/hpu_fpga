# BSD 3-Clause Clear License
# Copyright © 2025 ZAMA. All rights reserved.

report_timing_summary -rpx route_pre_timing_summary.rpx -max_paths 1000 -file route_pre_timing_summary.rpt

set_clock_uncertainty -setup 0.2 [get_clocks *]
phys_opt_design -directive AggressiveExplore
phys_opt_design -directive AggressiveExplore
set_clock_uncertainty -setup 0 [get_clocks *]
if {[info exists ::env(HPU_OVERCONSTRAIN_NS)] && $::env(HPU_OVERCONSTRAIN_NS) > 0} {
  puts "HPU overconstraint: prc_clk setup uncertainty $::env(HPU_OVERCONSTRAIN_NS) ns for route_design"
  set_clock_uncertainty -setup $::env(HPU_OVERCONSTRAIN_NS) [get_clocks prc_clk]
}

report_timing_summary -rpx route_pre_timing_summary.rpx -max_paths 1000 -file physopt2_timing_summary.rpt

