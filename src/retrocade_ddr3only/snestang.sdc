// Papilio Retrocade, all memories in the module DDR3. 27 MHz oscillator.
create_clock -name sys_clk -period 37.037037 -waveform {0 18.518519} [get_ports {sys_clk}]

// One PLL inside sdram_snes_ddr3only: CK 27 * 64 / 5 = 345.6 MHz, pclk = CK / 4 = 86.4 MHz (net fclk), mclk = pclk / 4 from a register.
create_generated_clock -name ck -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 64 -divide_by 5 [get_nets {sdram/fclk4}]
create_generated_clock -name pclk -source [get_nets {sdram/fclk4}] -master_clock ck -divide_by 4 [get_nets {fclk}]
create_generated_clock -name mclk -source [get_nets {fclk}] -master_clock pclk -divide_by 4 [get_nets {sdram/mclk_r}]

// HDMI PLL: 27 * 55 / 4 = 371.25 MHz; CLKDIV divides by five.
create_generated_clock -name hclk5 -source [get_ports {sys_clk}] -master_clock sys_clk -multiply_by 55 -divide_by 4 [get_nets {hclk5}]
create_generated_clock -name hclk -source [get_nets {hclk5}] -master_clock hclk5 -divide_by 5 [get_nets {hclk}]

// Fractional audio divider: the shortest full period is 1546 pixel clocks.
// Treat this as a base clock because the accumulator has no fixed divide ratio.
create_clock -name clk_audio -period 20821.548822 -waveform {0 10410.774411} [get_nets {s2h/clk_audio}]

create_clock -name mcu_clk -period 50 -waveform {0 25} [get_ports {mcu_clk}] -add

set_clock_groups -asynchronous -group [get_clocks {sys_clk ck pclk mclk}] -group [get_clocks {hclk hclk5}] -group [get_clocks {clk_audio}]

// mclk -> pclk. Requests are toggles: the toggle is seen after one pclk, the address and data that come with it are used one pclk later.
set_multicycle_path 2 -setup -end -from [get_clocks {mclk}] -to [get_clocks {pclk}]
set_multicycle_path 1 -hold -end -from [get_clocks {mclk}] -to [get_clocks {pclk}]
// The PPU's VRAM signals and the DSP's audio RAM signals are taken 1 pclk before the next mclk edge.
set_multicycle_path 3 -setup -end -from [get_clocks {mclk}] -to [get_regs {sdram/va1_* sdram/va2_* sdram/vd1_* sdram/vw1_* sdram/vw2_* sdram/vrd_* sdram/aa1_* sdram/ad1_* sdram/ard_* sdram/awr_* sdram/vq1_* sdram/vq2_* sdram/vt1_* sdram/vt2_* sdram/vo1_* sdram/vo2_* sdram/at1_* sdram/vlz_*}]
set_multicycle_path 2 -hold -end -from [get_clocks {mclk}] -to [get_regs {sdram/va1_* sdram/va2_* sdram/vd1_* sdram/vw1_* sdram/vw2_* sdram/vrd_* sdram/aa1_* sdram/ad1_* sdram/ard_* sdram/awr_* sdram/vq1_* sdram/vq2_* sdram/vt1_* sdram/vt2_* sdram/vo1_* sdram/vo2_* sdram/at1_* sdram/vlz_*}]
set_multicycle_path 1 -setup -end -from [get_regs {rom_req_* wram_req_* bsram_req_*}] -to [get_clocks {pclk}]
set_multicycle_path 0 -hold -end -from [get_regs {rom_req_* wram_req_* bsram_req_*}] -to [get_clocks {pclk}]

// pclk -> mclk. ROM, WRAM and BSRAM data is there 3 pclk before the core takes it (the late counters check this), the acks 2 pclk,
// the second VRAM byte only 1 pclk before.
set_multicycle_path 3 -setup -start -from [get_clocks {pclk}] -to [get_clocks {mclk}]
set_multicycle_path 2 -hold -start -from [get_clocks {pclk}] -to [get_clocks {mclk}]
set_multicycle_path 2 -setup -start -from [get_regs {sdram/hold_* sdram/rom_soon_* sdram/rom_req_ack_* sdram/wram_req_ack_* sdram/bsram_req_ack_*}] -to [get_clocks {mclk}]
set_multicycle_path 1 -hold -start -from [get_regs {sdram/hold_* sdram/rom_soon_* sdram/rom_req_ack_* sdram/wram_req_ack_* sdram/bsram_req_ack_*}] -to [get_clocks {mclk}]
// Whether a VRAM write is just being taken: 1 pclk.
set_multicycle_path 1 -setup -start -from [get_regs {sdram/vs_* sdram/vw1_* sdram/vw2_*}] -to [get_clocks {mclk}]
set_multicycle_path 1 -hold -start -from [get_regs {sdram/vs_* sdram/vw1_* sdram/vw2_*}] -to [get_clocks {mclk}]
// Audio RAM: an ordinary slot has its data at age 13, one behind a VRAM pair at 14, and the DSP takes it at 16. That leaves 2 pclk
// for the way through the SPC700 instruction decoder.
set_multicycle_path 2 -setup -start -from [get_regs {sdram/aram_dout_*}] -to [get_clocks {mclk}]
set_multicycle_path 1 -hold -start -from [get_regs {sdram/aram_dout_*}] -to [get_clocks {mclk}]
set_multicycle_path 1 -setup -start -from [get_regs {sdram/vram1_dout_* sdram/vram2_dout_*}] -to [get_clocks {mclk}]
set_multicycle_path 1 -hold -start -from [get_regs {sdram/vram1_dout_* sdram/vram2_dout_*}] -to [get_clocks {mclk}]

// DMA data on its way back into the VRAM: at least 2 pclk old when a write is taken (src_ok).
set_multicycle_path 2 -setup -end -from [get_regs {sdram/rom_dout_* sdram/wram_dout_* sdram/bsram_dout_*}] -to [get_regs {sdram/vd1_*}]
set_multicycle_path 1 -hold -end -from [get_regs {sdram/rom_dout_* sdram/wram_dout_* sdram/bsram_dout_*}] -to [get_regs {sdram/vd1_*}]

// Header metadata is established while the SNES is held in reset.
set_false_path -from [get_nets {smc_*}]

// Keep the existing audio CDC exceptions: sample words remain stable while
// the synchronized toggle crosses from the audio domain into the pixel domain.
set_false_path -to [get_regs {*packet_picker*audio_clock_regeneration_packet*clk_audio_counter_wrap_synchronizer_chain*}]
set_false_path -from [get_regs {*packet_picker*audio_sample_word_transfer*}] -to [get_regs {*packet_picker*audio_sample_word_buffer*}]

// DDR3 clock gates (DHCEN) sit on HCLK, about 2.3 ns ahead of the fclk4 registers that drive them, so CE belongs to the
// second falling edge after launch. The hold check stays on the first one: CE must land between the two, for both gates.
set_multicycle_path 2 -setup -end -from [get_clocks {ck}] -to [get_pins {sdram/u_ddr3/u_gate_b/CE sdram/u_ddr3/u_gate_l/CE}]
// DQS HOLD, driven from pclk: the same, for both byte lanes.
set_multicycle_path 2 -setup -end -from [get_clocks {pclk}] -to [get_pins {sdram/u_ddr3/gen_dqs_controller[0].u_dqs/HOLD sdram/u_ddr3/gen_dqs_controller[1].u_dqs/HOLD}]
// Static while the clock restarts; the SERDES reset is released while fclk is stopped.
// A statistics flag for the overlay.
# Only with RETROCADE_DEBUG (else the register is gone and the constraint is an error): set_false_path -to [get_regs {sdram/vlos*}]
set_false_path -from [get_regs {sdram/stop_ph_*}]
set_false_path -from [get_regs {sdram/u_ddr3/serdes_rst_*}]
