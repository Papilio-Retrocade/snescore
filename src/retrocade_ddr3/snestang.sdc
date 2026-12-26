// Papilio Retrocade (from the Tang Nano 20K file): 27 MHz oscillator; PLL ratios match gowin_pll_*.v.
create_clock -name sys_clk -period 37.037037 -waveform {0 18.518519} [get_ports {sys_clk}]

// SNES PLL: 27 * 16 / 5 = 86.4 MHz; CLKOUTD divides by four.
create_generated_clock -name fclk -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 16 -divide_by 5 [get_nets {fclk}]
create_generated_clock -name mclk -source [get_nets {fclk}] -master_clock fclk -divide_by 4 [get_nets {mclk}]

// HDMI PLL: 27 * 55 / 4 = 371.25 MHz; CLKDIV divides by five.
create_generated_clock -name hclk5 -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 55 -divide_by 4 [get_nets {hclk5}]
create_generated_clock -name hclk -source [get_nets {hclk5}] -master_clock hclk5 -divide_by 5 [get_nets {hclk}]

// Fractional audio divider: the shortest full period is 1546 pixel clocks.
// Treat this as a base clock because the accumulator has no fixed divide ratio.
create_clock -name clk_audio -period 20821.548822 -waveform {0 10410.774411} [get_nets {s2h/clk_audio}]

create_clock -name mcu_clk -period 50 -waveform {0 25} [get_ports {mcu_clk}] -add

// DDR3 controller clocks (nets from the rPLL inside sdram_snes_ddr3): pclk 99.56 MHz, fclk4 398.25 MHz
create_clock -name ddr_fclk4 -period 2.5 -waveform {0 1.25} [get_nets {sdram/fclk4}]
// pclk is the PLL CLKOUTD divide-by-4 of the same VCO clock: keep it related so pclk<->fclk4 paths are timed
create_generated_clock -name ddr_pclk -source [get_nets {sdram/fclk4}] -master_clock ddr_fclk4 -divide_by 4 [get_nets {sdram/pclk}]

set_clock_groups -asynchronous -group [get_clocks {sys_clk mclk fclk}] -group [get_clocks {hclk hclk5}] -group [get_clocks {clk_audio}] -group [get_clocks {ddr_pclk ddr_fclk4}]

// Cycle-3 alignment: payloads have three fast clocks to reach SDRAM.
set_multicycle_path 3 -setup -end -from [get_clocks {mclk}] -to [get_clocks {fclk}]
set_multicycle_path 2 -hold -end -from [get_clocks {mclk}] -to [get_clocks {fclk}]

// Refresh checks these registered request toggles one fast clock after capture.
// Override BOTH setup and hold for those paths, not the payload/address paths.
set_multicycle_path 1 -setup -end -from [get_nets {vram?_req}] -to [get_clocks {fclk}]
set_multicycle_path 0 -hold -end -from [get_nets {vram?_req}] -to [get_clocks {fclk}]

// SDRAM read results settle three fast clocks before the SNES samples them.
set_multicycle_path 3 -setup -start -from [get_clocks {fclk}] -to [get_clocks {mclk}]
set_multicycle_path 2 -hold -start -from [get_clocks {fclk}] -to [get_clocks {mclk}]

// Header metadata is established while the SNES is held in reset.
set_false_path -from [get_nets {smc_*}]

// Keep the existing audio CDC exceptions: sample words remain stable while
// the synchronized toggle crosses from the audio domain into the pixel domain.
set_false_path -to [get_regs {*packet_picker*audio_clock_regeneration_packet*clk_audio_counter_wrap_synchronizer_chain*}]
set_false_path -from [get_regs {*packet_picker*audio_sample_word_transfer*}] -to [get_regs {*packet_picker*audio_sample_word_buffer*}]

// DDR3 clock gates (DHCEN) sit on HCLK, about 2.3 ns ahead of the fclk4 registers that drive them, so CE belongs to the
// second falling edge after launch. The hold check stays on the first one: CE must land between the two, for both gates.
set_multicycle_path 2 -setup -end -from [get_clocks {ddr_fclk4}] -to [get_pins {sdram/u_ddr3/u_gate_b/CE sdram/u_ddr3/u_gate_l/CE}]
// DQS HOLD, driven from pclk: the same, for both byte lanes.
set_multicycle_path 2 -setup -end -from [get_clocks {ddr_pclk}] -to [get_pins {sdram/u_ddr3/gen_dqs_controller[0].u_dqs/HOLD sdram/u_ddr3/gen_dqs_controller[1].u_dqs/HOLD}]
// Static while the clock restarts; the SERDES reset is released while fclk is stopped.
set_false_path -from [get_regs {sdram/stop_ph_*}]
set_false_path -from [get_regs {sdram/u_ddr3/serdes_rst_*}]
