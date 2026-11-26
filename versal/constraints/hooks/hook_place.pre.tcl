# (c) Copyright 2024, Advanced Micro Devices, Inc.
#
# Permission is hereby granted, free of charge, to any person obtaining a
# copy of this software and associated documentation files (the "Software"),
# to deal in the Software without restriction, including without limitation
# the rights to use, copy, modify, merge, publish, distribute, sublicense,
# and/or sell copies of the Software, and to permit persons to whom the
# Software is furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in
# all copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL
# THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
# FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
# DEALINGS IN THE SOFTWARE.
############################################################
set cdir [pwd]
puts "current directory: $cdir"
source ${cdir}/../../uservars.tcl
puts "current PSI is: $::ntt_psi"

# Connect the DMA reset detection signal to the PMC Interrupt input to allow a full PDI reload to be triggered on PCIe hot reset
set PS9_IRQ_pin [get_pins -of [get_cells -hierarchical PS9_inst -filter { PARENT =~ "*cips*"}] -filter { REF_PIN_NAME =~ "PMCPLIRQ[4]"}]

set SHELL_VER $::env(SHELL_VER)

if {[llength ${PS9_IRQ_pin}] == 1} {
    # Vivado 2025.1 has a don't touch on cips. Theses commands are derived from XILINX
    set_property dont_touch 0 [get_nets -of [get_pins -hierarchical -regexp {.*/clock_reset/pcie_mgmt_pdi_reset/pcie_mgmt_pdi_reset_gpio/gpio2_io_i}]]
    set_property dont_touch 0 [get_cells -hierarchical -regexp -filter { NAME =~ ".*/cips/inst/pspmc_0/inst"}]
    set_property dont_touch 0 [get_cells -hierarchical -regexp -filter { NAME =~ ".*/cips"}]

    disconnect_net -objects ${PS9_IRQ_pin}
    connect_net -hierarchical -net [get_nets -of [get_pins -hierarchical -regexp {.*/clock_reset/pcie_mgmt_pdi_reset/pcie_mgmt_pdi_reset_gpio/gpio2_io_i}]] -objects ${PS9_IRQ_pin}
} else {
    puts "Unable to get PMCPLIRQ pin for Force Reset rewiring."
}

# Enable GCLK Deskew
set_property GCLK_DESKEW CALIBRATED [get_nets hpu_plug_wrapper/hpu_plug_i/shell_wrapper/clock_reset/usr_clk_wiz/inst/clock_primitive_inst/clk_out1]

#################################################################################################
# Forced replication of the sxt_reorder high-fanout nets
#################################################################################################
# FORCE_MAX_FANOUT (UG912) is used instead of max_fanout because it:
#   1. is not skippable - max_fanout replication may be dropped when the tool sees no timing gain;
#   2. counts site-pin loads, the right metric for LUTRAM banks (8 RAMD per SLICEM);
#   3. acts at place_design, so no resynthesis is needed.
# UG949 advises against max_fanout on global high-fanout signals anyway.
#
# Nets are located by connectivity (cells -> pins -> nets), never by name: they have no stable synthesized name across runs.
# This is why this is NOT done in xdc near RTL : no stable name for get_nets.
source $::env(PROJECT_DIR)/versal/scripts/lib/fanout_utils.tcl

force_fanout_cells "reorder LUTRAM write enable"  [get_cells -quiet -hier -regexp -filter {NAME =~ ".*/pep_mmacc_splitc_sxt_reorder/gen_bank\[.*\]\.mem_reg.*"}] {REF_PIN_NAME == "WE"} 64 CLOCK_REGION
force_fanout_cells "reorder step1_pipe data CE"   [get_cells -quiet -hier -regexp -filter {NAME =~ ".*/pep_mmacc_splitc_sxt_reorder/step1_pipe/.*data_kept_reg\[.*\]"}] {REF_PIN_NAME == "CE"} 64
force_fanout_cells "reorder step2_stage1 data CE" [get_cells -quiet -hier -regexp -filter {NAME =~ ".*/pep_mmacc_splitc_sxt_reorder/step2_stage1_pipeline/.*data_reg\[.*\]"}] {REF_PIN_NAME == "CE"} 64
force_fanout_cells "pem_load regf_data fifo CE"   [get_cells -quiet -hier -regexp -filter {NAME =~ ".*/pem_load/regf_data_fifo_element/.*type3_gen\.fifo_element/.*data_reg\[.*\]"}] {REF_PIN_NAME == "CE"} 64 CLOCK_REGION

### pblocks

# Constraining the clock source and reset roots to minimize skew
add_cells_to_pblock [get_pblocks pblock_CLKROOT] \
    [get_cells -hier -regexp \
      -filter { \
        NAME =~ .*/clock_primitive_inst/BUFGCE.* \
     }]

# Make sure that the reset root is at SLR0
add_cells_to_pblock [get_pblocks pblock_SLR0] \
    [get_cells -hier -regexp -filter {NAME =~ .*/clock_reset/usr_._psr \
                                   || NAME =~ .*/hpu_soft_reset}]

# And pin each reset distribution logic to the right SLR
add_cells_to_pblock [get_pblocks pblock_SLR2] \
    [get_cells -hier -regexp -filter {NAME =~ .*/prc1_clk_rst}]
add_cells_to_pblock [get_pblocks pblock_SLR1] \
    [get_cells -hier -regexp -filter {NAME =~ .*/prc2_clk_rst}]
add_cells_to_pblock [get_pblocks pblock_SLR0] \
    [get_cells -hier -regexp -filter {NAME =~ .*/prc3_clk_rst}]

add_cells_to_pblock [get_pblocks pblock_SLR0] [get_cells -hier -regexp .*/hpu_3parts_3in3_core] -clear_locs
add_cells_to_pblock [get_pblocks pblock_SLR1] [get_cells -hier -regexp .*/hpu_3parts_2in3_core] -clear_locs
add_cells_to_pblock [get_pblocks pblock_SLR2] [get_cells -hier -regexp .*/hpu_3parts_1in3_core] -clear_locs
add_cells_to_pblock [get_pblocks pblock_SLR2] [get_cells -hier -regexp .*/fifo_element_isc_dop] -clear_locs
add_cells_to_pblock [get_pblocks pblock_SLR2] [get_cells -hier -regexp .*/fifo_element_isc_ack] -clear_locs

# Constrain SLR crossing flops
add_cells_to_pblock -quiet [get_pblocks pblock_SLL2BOT] [get_cells -hier -regexp -filter {NAME =~ ".*/p1_p2_sll.*/in_pipe"}]
add_cells_to_pblock -quiet [get_pblocks pblock_SLL2BOT] [get_cells -hier -regexp -filter {NAME =~ ".*/p2_p1_sll.*/out_pipe"}]

add_cells_to_pblock -quiet [get_pblocks pblock_SLL1TOP] [get_cells -hier -regexp -filter {NAME =~ ".*/p1_p2_sll.*/out_pipe"}]
add_cells_to_pblock -quiet [get_pblocks pblock_SLL1TOP] [get_cells -hier -regexp -filter {NAME =~ ".*/p2_p1_sll.*/in_pipe"}]

add_cells_to_pblock -quiet [get_pblocks pblock_SLL1BOT] [get_cells -hier -regexp -filter {NAME =~ ".*/p2_p3_sll.*/in_pipe"}]
add_cells_to_pblock -quiet [get_pblocks pblock_SLL1BOT] [get_cells -hier -regexp -filter {NAME =~ ".*/p3_p2_sll.*/out_pipe"}]

add_cells_to_pblock -quiet [get_pblocks pblock_SLL0TOP] [get_cells -hier -regexp -filter {NAME =~ ".*/p3_p2_sll.*/in_pipe"}]
add_cells_to_pblock -quiet [get_pblocks pblock_SLL0TOP] [get_cells -hier -regexp -filter {NAME =~ ".*/p2_p3_sll.*/out_pipe"}]

# This is an alternate way of constraining the SLL flops and it supposedly uses IMUX registers,
# sparing registers for other uses. However, generates DRC errors.
#set sll_regs [ \
#    get_cells -hier -regexp -filter { \
#           NAME =~ ".*gen_inter_part_pipe\..*_ntt_proc_.*_dly.*" \
#        || NAME =~ ".*/.*_sll.*/in_pipe/.*reg.*" \
#        || NAME =~ ".*/.*_sll.*/out_pipe/.*reg.*" \
#        || NAME =~ ".*/hpu_3parts_1in3_core/pe_pbs_with_entry_subsidiary/decomp_balanced_sequential/gen_loop\[.*\].gen_no_first_coef.decomp_balseq_core/s1_subw_result_reg\[.*\]" \
#        || NAME =~ ".*/hpu_3parts_2in3_core/pe_pbs_with_ntt_core_head/gen_head_ntt.gen_ntt_core_gf64.ntt_core_gf64_head/ntt_core_gf64_middle/gen_fwd_ntt.gen_fwd_loop\[.*\].ntt_core_gf64_bu_stage_column_fwd/gen_bu_loop\[.*\].gen_not_0.ntt_core_gf64_bu_cooley_tukey/gen_do_shift.ntt_core_gf64_pmr_shift_cst/in_delay_side/gen_latency.side_dly_reg\[.*\]\[.*\]" \
#        || NAME =~ ".*/hpu_3parts_2in3_core/pe_pbs_with_modsw/pep_br_mod_switch_to_2powerN/gen_modw_p_loop\[.*\].gen_modw_r_loop\[.*\].gen_modsw_inst_gt_0.mod_switch_to_2powerN/gen_out_reg.s2_result_reg\[.*\]" \
#    }
#]
#set_property USER_SLL_REG TRUE $sll_regs

#---------------------------------------------------------------------------------------------
# NoC pin: start place_design from the reference NoC solution for PSI 64
#---------------------------------------------------------------------------------------------
set noc_pin $::env(PROJECT_DIR)/versal/constraints/noc/top_hpu_psi${::ntt_psi}.ncr
if {$::ntt_psi == 64} {
  if {[file exists $noc_pin]} {
      puts "INFO> NoC pin: loading $noc_pin"
      read_noc_solution -no_update $noc_pin
      write_noc_solution -force -file noc_pin_loaded.ncr
  } else {
      common::send_msg_id {NOC_PIN-1} {WARNING} "no NoC pin for PSI ${::ntt_psi} ($noc_pin): place_design solves the NoC freely"
  }
}

#---------------------------------------------------------------------------------------------
# Opt-in setup margin on prc_clk during placement and routing (HPU_OVERCONSTRAIN_NS, in ns).
# hook_route.post.tcl removes it before the final timing is measured.
#---------------------------------------------------------------------------------------------
if {[info exists ::env(HPU_OVERCONSTRAIN_NS)] && $::env(HPU_OVERCONSTRAIN_NS) > 0} {
  puts "HPU overconstraint: prc_clk setup uncertainty $::env(HPU_OVERCONSTRAIN_NS) ns for place_design"
  set_clock_uncertainty -setup $::env(HPU_OVERCONSTRAIN_NS) [get_clocks prc_clk]
}
