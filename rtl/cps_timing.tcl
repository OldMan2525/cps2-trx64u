# Timing of the CPS-2 core. A Tcl script, NOT an XDC file: sourced by mono/build_mono.tcl AFTER synth_design, once the cells exist (Vivado's XDC parser drops control commands such as `if`). Derived from
# cps_timing.tcl of OldMan2525/cps1-trx64u, the form of cores/neogeo/core_timing.tcl of TRX64U-MultiCore v0.3.6 (Alex/Jondalar).
#
# The machine runs on its own PLL (cps_clk: pll_cps, clk48 = CLKOUT0, clk96 = CLKOUT1, both from one 960 MHz VCO). clk48 (68000, Z80, video, bridge) and clk96 (the QSound DSP16 and its sample cache) are
# synchronous to each other and their crossings are timed as related clocks. The pair is asynchronous to every host clock EXCEPT ui_clk (the DDR2 side of cps_mem and cps_pixw):
# those crossings carry data next to a synchronised pointer or toggle, so their data paths must be bounded; rtl/cps_mem_timing.tcl does that. A group of
# set_clock_groups would win over set_max_delay (UG903), so ui_clk is in neither group: it is taken from the output of the host DDR2 PLL (host/ddr2_lean.v).
set cps_c48 [get_clocks -of_objects [get_pins -hierarchical -filter {NAME =~ *pll_cps/CLKOUT0}]]
set cps_c96 [get_clocks -of_objects [get_pins -hierarchical -filter {NAME =~ *pll_cps/CLKOUT1}]]
set cps_ui  [get_clocks -of_objects [get_pins -hierarchical -filter {NAME =~ *u_lean/pll/CLKOUT1}]]
set cps_rest [get_property NAME [get_clocks]]
set cps_rest [lsearch -all -inline -not -exact $cps_rest [get_property NAME $cps_c48]]
set cps_rest [lsearch -all -inline -not -exact $cps_rest [get_property NAME $cps_c96]]
set cps_rest [lsearch -all -inline -not -exact $cps_rest [get_property NAME $cps_ui]]
puts "=== timing: clk48 $cps_c48 and clk96 $cps_c96 are one group, asynchronous to [llength $cps_rest] host clocks; ui_clk = $cps_ui stays timed (cps_mem_timing.tcl)"
set_clock_groups -asynchronous -group [concat $cps_c48 $cps_c96] -group [get_clocks $cps_rest]
# the 68000's own paths (rtl/fx68k/hdl/fx68k.sv; upstream constraints of jtframe / the Neo Geo core: fx68k.sdc, fx68k.txt): the instruction register to the micro / nano address, the nano latch and the ALU
# operands to the status flags are never launched and captured by two enables in a row, whatever the rate of enPhi1 / enPhi2 (16 MHz here = 1/3 of clk48, consecutive clocks while the 68000 catches up).
# jtcps2_main has the CPU in jtframe_m68k (u_main/u_cpu/...): the patterns allow a level in between.
set fx   [get_cells -quiet -hierarchical -filter {NAME =~ *u_main/u_cpu/*}]
if {[llength $fx] > 0} {
  set ir   [get_cells -quiet -hierarchical -filter {NAME =~ *u_main/u_cpu*/Ir_reg*}]
  set uadr [get_cells -quiet -hierarchical -filter {NAME =~ *u_main/u_cpu*/microAddr_reg*}]
  set nadr [get_cells -quiet -hierarchical -filter {NAME =~ *u_main/u_cpu*/nanoAddr_reg*}]
  set nlat [get_cells -quiet -hierarchical -filter {NAME =~ *u_main/u_cpu*/nanoLatch_reg*}]
  set oper [get_cells -quiet -hierarchical -filter {NAME =~ *u_main/u_cpu*/excUnit/alu/oper_reg*}]
  set pswc [get_cells -quiet -hierarchical -filter {NAME =~ *u_main/u_cpu*/excUnit/alu/pswCcr_reg*}]
  puts "=== timing: fx68k cells [llength $fx], Ir [llength $ir], microAddr [llength $uadr], nanoAddr [llength $nadr], nanoLatch [llength $nlat], oper [llength $oper], pswCcr [llength $pswc]"
  if {[llength $ir] && [llength $uadr]} { set_multicycle_path -setup 2 -start -from $ir -to $uadr; set_multicycle_path -hold 1 -start -from $ir -to $uadr }
  if {[llength $ir] && [llength $nadr]} { set_multicycle_path -setup 2 -start -from $ir -to $nadr; set_multicycle_path -hold 1 -start -from $ir -to $nadr }
  if {[llength $nlat] && [llength $pswc]} { set_multicycle_path -setup 2 -start -from $nlat -to $pswc; set_multicycle_path -hold 1 -start -from $nlat -to $pswc }
  if {[llength $oper] && [llength $pswc]} { set_multicycle_path -setup 2 -start -from $oper -to $pswc; set_multicycle_path -hold 1 -start -from $oper -to $pswc }
} else {
  puts "=== WARNING cps_timing.tcl matched no fx68k cell (name u_main/u_cpu): the 68000's multicycle paths are not set"
}
# the DSP16 (modules/jtdsp16, patches/cps2-trx.patch JTDSP16_PH3): one ph1 every THREE clk96. Clocks after a ph1: 1 the block RAMs read the new address, 2 the ALU registers (alu_*, f1_nop: written while ph1
# is low) take their final value and u_div looks at ext_rq, 3 = the next ph1, every other register. So: register -> register, -> ALU register, -> u_div, -> the RAM's data input (written with ph1 only) and
# block RAM output -> register have two clocks; ALU register -> register and the block RAM addresses keep one.
set dsp_all [get_cells -quiet -hierarchical -filter {NAME =~ *u_dsp16/* && IS_SEQUENTIAL == 1}]
if {[llength $dsp_all] > 0} {
  set dsp_div [get_cells -quiet -hierarchical -filter {NAME =~ *u_dsp16/u_div/* && IS_SEQUENTIAL == 1}]
  set dsp_alu [get_cells -quiet -hierarchical -filter {(NAME =~ *u_dsp16/u_dau/alu_* || NAME =~ *u_dsp16/u_dau/f1_nop*) && IS_SEQUENTIAL == 1}]
  set dsp_mem [get_cells -quiet -hierarchical -filter {NAME =~ *u_dsp16/* && PRIMITIVE_TYPE =~ BMEM.*.*}]
  set dsp_reg [get_cells -quiet -hierarchical -filter {NAME =~ *u_dsp16/* && IS_SEQUENTIAL == 1 && NAME !~ *u_dsp16/u_div/* && NAME !~ *u_dsp16/u_dau/alu_* && NAME !~ *u_dsp16/u_dau/f1_nop* && PRIMITIVE_TYPE !~ BMEM.*.*}]
  set dsp_di  [get_pins -quiet -hierarchical -filter {NAME =~ *u_dsp16/u_ram/*/DI*}]
  puts "=== DSP16 timing: registers [llength $dsp_reg], ALU [llength $dsp_alu], divider [llength $dsp_div], block RAMs [llength $dsp_mem], RAM data pins [llength $dsp_di]"
  if {[llength $dsp_reg] && [llength $dsp_alu] && [llength $dsp_div] && [llength $dsp_mem]} {
    set_multicycle_path -setup 2 -from $dsp_reg -to $dsp_reg
    set_multicycle_path -hold  1 -from $dsp_reg -to $dsp_reg
    set_multicycle_path -setup 2 -from $dsp_reg -to $dsp_alu
    set_multicycle_path -hold  1 -from $dsp_reg -to $dsp_alu
    set_multicycle_path -setup 2 -from $dsp_reg -to $dsp_div
    set_multicycle_path -hold  1 -from $dsp_reg -to $dsp_div
    set_multicycle_path -setup 2 -from $dsp_mem -to $dsp_reg
    set_multicycle_path -hold  1 -from $dsp_mem -to $dsp_reg
    if {[llength $dsp_di]} { set_multicycle_path -setup 2 -from $dsp_reg -to $dsp_di; set_multicycle_path -hold 1 -from $dsp_reg -to $dsp_di }
  } else { puts "=== WARNING cps_timing.tcl: a group of the DSP16's cells is empty: its two-clock paths are not set (clk96 will not close)" }
} else { puts "=== WARNING cps_timing.tcl matched no DSP16 cell (u_sound/u_dsp16)" }
