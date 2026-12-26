/*
 * Top level for snestang
 * nand2mario, 2023.6
 */

//`define STEP_TRACE

`include "config.vh"

`ifndef SDRAM_3CH
`error "Only three-channel SDRAM controller is supported for now"
`endif

`ifndef VERILATOR
`ifndef MEGA
`ifndef PRIMER
`ifndef NANO
`ifndef LATTICE
`error "Need to define VERILATOR, MEGA, PRIMER, NANO or LATTICE"
`endif
`endif
`endif
`endif
`endif

`ifndef VERILATOR
`ifndef LATTICE
`define GOWIN
`endif
`endif

`ifdef CHIP_GSU
`ifndef BSRAM_BRAM
`ifndef BSRAM_CACHE
`error "GSU requires either BSRAM in BRAM on BSRAM cache"
`endif
`endif
`endif

module snestang_top #(
    parameter SNES_FREQ = `SNES_FREQ,
    parameter PIXEL_FREQ = `PIXEL_FREQ,
    parameter SDRAM_DATA_WIDTH = `SDRAM_DATA_WIDTH,
    parameter SDRAM_ROW_WIDTH = `SDRAM_ROW_WIDTH,
`ifndef CORE_ID_VAL
`define CORE_ID_VAL 2
`endif
    parameter CORE_ID = `CORE_ID_VAL // SNEStang
) (
    input sys_clk,

`ifdef S0_N
    input s0_n,
`else
    input s0,
`endif

`ifndef RETROCADE
`ifndef MCU_ALT
    // UART is used by internal bl616 companion when MCU_ALT flag is set
    input UART_RXD,
    output UART_TXD,
`endif
`endif

    // HDMI TX
    output       tmds_clk_p,
    output [2:0] tmds_d_p,

`ifndef LATTICE
    output       tmds_clk_n,
    output [2:0] tmds_d_n,
`endif

    // MicroSD
`ifdef MISTLE
    output      sdclk,
    inout       sdcmd,
    inout [3:0] sddat,

`ifdef VERILATOR
    // in simulation there is no SPI interface to the companion
    input mcu_data_strobe,
    input mcu_data_start,
    output mcu_irq,
    input  mcu_iack,

    output [7:0] mcu_data_in,
    input  [7:0] mcu_data_out,

`else
    // FPGA Companion
    input mcu_din,
    output mcu_dout,
    input mcu_clk,
    input mcu_ss,
    output mcu_intn,
    input mcu_spare,

`ifdef MCU_ALT
    // the nano has a second companion interface used when the
    // on-board bl616 is being used as the companion
    input spi_sclk,   // in
    input spi_csn,    // in
    output spi_dir,   // out
    input spi_dat,    // in
    output spi_irqn,  // out
`endif

`ifndef RETROCADE
`ifdef S1_N
    input s1_n,
`else
    input s1,
`endif
`endif
`endif

`else
    output sd_clk,
    inout sd_cmd,      // MOSI
    input sd_dat0,     // MISO
    output sd_dat1,
    output sd_dat2,
    output sd_dat3,

    // SPI flash
    output flash_spi_cs_n,          // chip select
    input flash_spi_miso,           // master in slave out
    output flash_spi_mosi,          // master out slave in
`ifndef LATTICE
    output flash_spi_clk,           // spi clock
`endif
    output flash_spi_wp_n,          // write protect
    output flash_spi_hold_n,        // hold operations
`endif

`ifdef CONTROLLER_SNES
    // snes controllers
    output joy1_strb,
    output joy1_clk,
    input joy1_data,
    output joy2_strb,
    output joy2_clk,
    input joy2_data,
`endif

`ifdef CONTROLLER_DS2
    // dualshock controllers
    output ds_clk,
    input ds_miso,
    output ds_mosi,
    output ds_cs,
    output ds_clk2,
    input ds_miso2,
    output ds_mosi2,
    output ds_cs2,
`endif

`ifdef CONTROLLER_USB_HID
    // Two USB HID gamepads; each port is connected directly to USB D+/D-.
    inout  [1:0] usb_dp,
    inout  [1:0] usb_dn,
    output [1:0] usb_pull_dp,
    output [1:0] usb_pull_dn,
`endif

`ifdef LATTICE
    input flash_spi_clk_ts,
`endif

`ifdef DDR3_HYB
    // Tang Primer 20K module DDR3 (ROM, WRAM, BSRAM); the carrier SDRAM keeps ARAM and VRAM
    inout  [15:0] DDR3_DQ,
    inout  [1:0]  DDR3_DQS,
    output [13:0] DDR3_A,
    output [2:0]  DDR3_BA,
    output DDR3_nWE,
    output DDR3_nRAS,
    output DDR3_nCAS,
    output DDR3_CK,
    output DDR3_nRESET,
    output DDR3_CKE,
    output DDR3_ODT,
    output [1:0] DDR3_DM,
`endif
`ifdef VERILATOR
`else
    // SDRAM
    output O_sdram_clk,
    output O_sdram_cke,
    output O_sdram_cs_n,            // chip select
    output O_sdram_cas_n,           // columns address select
    output O_sdram_ras_n,           // row address select
    output O_sdram_wen_n,           // write enable

    inout [SDRAM_DATA_WIDTH-1:0] IO_sdram_dq,      // bidirectional SDRAM data bus
    output [SDRAM_ROW_WIDTH-1:0] O_sdram_addr,     // multiplexed SDRAM row/column address
    output [SDRAM_DATA_WIDTH/8-1:0] O_sdram_dqm,

`ifdef RETROCADE
    output [1:0] O_sdram_ba         // 4 banks (last port: Retrocade has no led)
`else
    output [1:0] O_sdram_ba,        // 4 banks
`endif
`endif

    // LED
`ifndef RETROCADE
    output [1:0] led
`endif
);

`ifdef VERILATOR
// sdram signals are internal in simulation since the simulated sdram is embedded
// here. To be able to use the --pins-inout-enables option for the remaining
// top level inout signals, these sdram signals must not be exposed. Otherwise the sdram
// inouts won't work with that option set.
wire O_sdram_clk;
wire O_sdram_cke;
wire O_sdram_cs_n;            // chip select
wire O_sdram_cas_n;           // columns address select
wire O_sdram_ras_n;           // row address select
wire O_sdram_wen_n;           // write enable
wire [SDRAM_DATA_WIDTH-1:0] IO_sdram_dq;       // 31 bit bidirectional data bus
wire [SDRAM_ROW_WIDTH-1:0]  O_sdram_addr;      // 11 bit multiplexed address bus
wire [SDRAM_DATA_WIDTH/8-1:0] O_sdram_dqm;     //
wire [1:0] O_sdram_ba;        // 4 banks
`endif

// Clock signals
wire mclk /* synthesis syn_keep = 1 */;                      // SNES master clock; frequency depends on board configuration
wire fclk /* synthesis syn_keep = 1 */;                      // Fast clock for SDRAM
wire fclk_p /* synthesis syn_keep = 1 */;                    // phase-shifted fast clock for the SDRAM pins
wire clk27 /* synthesis syn_keep = 1 */;                     // 27Mhz for hdmi clock generation
wire hclk5 /* synthesis syn_keep = 1 */;                     // HDMI serializer clock, 5x the 74.25 MHz pixel clock
wire hclk /* synthesis syn_keep = 1 */;

// Board-specific 60 MHz USB clock. Supply it from a PLL when USB HID is enabled.
wire uclk /* synthesis syn_keep = 1 */;

assign O_sdram_clk = fclk_p;

wire pause;

`ifdef S0_N
wire s0 = ~s0_n;
`endif

`ifdef MISTLE
`ifdef RETROCADE
// Retrocade has no second button: no port, so no pin is left unplaced
wire s1 = 1'b0;
`else
`ifdef S1_N
wire s1 = ~s1_n;
`endif
`endif
`endif

wire pll_snes_lock, pll_hdmi_lock;
wire sdram_ready;
wire resetn, fclk_resetn;
wire hclk_resetn, uclk_resetn, sdram_resetn;
wire iosys_resetn = resetn & ~s0;
wire reset = ~resetn;

`ifdef VERILATOR
// Simulated clocks for verilator
assign pll_snes_lock = 1'b1;
assign pll_hdmi_lock = 1'b1;

reg [2:0] clk_cnt = 0;          // 0 1 2 3 4 5 6 7

assign mclk   = clk_cnt[2];     // 0 0 0 0 1 1 1 1
assign fclk   = ~clk_cnt[0];    // 1 0 1 0 1 0 1 0
assign fclk_p = ~fclk;          // SDRAM samples half a fast cycle later.

always @(posedge sys_clk)
    clk_cnt <= clk_cnt + 1;

`elsif LATTICE
// Clocks for Lattice ECP5
ecp5_pll pll_snes (
    .clkin(sys_clk),
    .clkout0(uclk),
    .clkout1(mclk),
    .clkout2(fclk),
    .clkout3(clk27),
    .locked(pll_snes_lock)
);

ecp5_hdmi_pll pll_hdmi (
    .clkin(clk27),
    .clkout0(hclk5),
    .clkout1(hclk),
    .locked(pll_hdmi_lock)
);

ODDRX1F ddr_fclk_p (
    .D0(1'b0),
    .D1(1'b1),
    .Q(fclk_p),
    .SCLK(fclk),
    .RST(1'b0)
);

`elsif NANO
// Clocks for Nano 20K
assign clk27 = sys_clk;
`ifndef CONTROLLER_USB_HID
// uclk (60 MHz USB clock) is unused without CONTROLLER_USB_HID, but the reset
// synchroniser still takes it as a clock. Gowin 1.9.11.03 fails with SP00019
// if it is undriven, so tie it to the 27 MHz input.
assign uclk = sys_clk;
`endif
gowin_pll_hdmi pll_hdmi (
    .clkin(sys_clk),            // 27 Mhz input
    .clkout(hclk5),             // 371.25Mhz
    .lock(pll_hdmi_lock)
);

CLKDIV #(.DIV_MODE(5)) div5 (
    .CLKOUT(hclk),              // 74.25Mhz
    .HCLKIN(hclk5),
    .RESETN(pll_hdmi_lock),
    .CALIB(1'b0)
);

`ifdef DDR3_ONLY
// fclk (86.4 MHz) and mclk (21.6 MHz) come from the DDR3 wrapper; the carrier SDRAM gets no clock.
assign fclk_p = 1'b0;
`else
gowin_pll_snes pll_snes (
    .clkin(sys_clk),
    .clkout(fclk),              // 86.4
    .clkoutp(fclk_p),           // 225-degrees shifted
    .clkoutd(mclk),             // 21.6
    .lock(pll_snes_lock)
);
`endif

`else
// Clocks for other Gowin boards
wire pll_27_lock, pll_hdmi_core_lock;
assign pll_hdmi_lock = pll_27_lock & pll_hdmi_core_lock;
gowin_pll_snes pll_snes (
    .clkout0(mclk),             // 21.4844
    .clkout1(fclk),
    .clkout2(fclk_p),
    .lock(pll_snes_lock),
    .clkin(sys_clk)             // 50 Mhz input
);

// HDMI clocks
gowin_pll_27 pll_27 (
    .clkin(sys_clk),
    .clkout0(clk27),
    .lock(pll_27_lock)
);
gowin_pll_hdmi pll_hdmi (
    .clkin(clk27),              // 27 Mhz input
    .clkout0(hclk5),
    .clkout1(hclk),
    .lock(pll_hdmi_core_lock)
);
`endif

rst_sync resets (
    .clk_mclk(mclk), .clk_fclk(fclk), .clk_hclk(hclk), .clk_uclk(uclk),
    .pll_snes_lock(pll_snes_lock), .pll_hdmi_lock(pll_hdmi_lock),
    .sdram_ready(sdram_ready),
    .rst_mclk_n(resetn), .rst_fclk_n(fclk_resetn),
    .rst_hclk_n(hclk_resetn), .rst_uclk_n(uclk_resetn),
    .rst_sdram_n(sdram_resetn)
);

wire DOT_CLK_CE;
wire SMP_CE;
wire VRAM_QUIET;
wire VRAM_IDLE;

wire [23:0] ROM_ADDR;
wire        ROM_CE_N;
wire        ROM_OE_N;
wire        ROM_WE_N;
wire        ROM_WORD;
wire        ROM_DONE;
wire [15:0] ROM_D;
wire [15:0] ROM_Q;

wire [16:0] WRAM_ADDR;
wire        WRAM_CE_N;
wire        WRAM_OE_N;
wire        WRAM_RD_N;
wire        WRAM_WE_N;
wire  [7:0] WRAM_Q;
wire  [7:0] WRAM_D;

wire [19:0] BSRAM_ADDR;
wire        BSRAM_CE_N;
wire        BSRAM_OE_N;
wire        BSRAM_WE_N;
wire        BSRAM_RD_N;
wire        BSRAM_DONE;
wire  [7:0] BSRAM_Q;
wire  [7:0] BSRAM_D;

wire [15:0] VRAM1_ADDR;
wire [15:0] VRAM2_ADDR;
wire        VRAM_OE_N;
wire        VRAM1_WE_N;
wire        VRAM2_WE_N;
wire  [7:0] VRAM1_D, VRAM1_Q;
wire  [7:0] VRAM2_D, VRAM2_Q;

wire [15:0] ARAM_ADDR;
wire        ARAM_CE_N;
wire        ARAM_OE_N;
wire        ARAM_WE_N;
wire  [7:0] ARAM_Q;
wire  [7:0] ARAM_D;

wire        GSU_ACTIVE;
wire        GSU_RAM_ACCESS;
wire        GSU_ROM_ACCESS;

wire BLEND = 1'b0;
wire PAL   = 1'b0; // we do support NTSC only

wire [7:0] R_OUT  /*verilator public*/;
wire [7:0] G_OUT  /*verilator public*/;
wire [7:0] B_OUT  /*verilator public*/;

wire [8:0] x_out /*verilator public*/;
wire [8:0] y_out /*verilator public*/;

wire       dotclk  /*verilator public*/;
wire       hblankn, vblankn;

wire [15:0] audio_l /*verilator public*/;
wire [15:0] audio_r /*verilator public*/;
wire        audio_ready /*verilator public*/;

wire       snes_joy_strb;
wire       snes_joy1_clk, snes_joy2_clk;
wire [1:0] snes_joy1_di, snes_joy2_di;

// Controller sources share a wired OR so enabled controllers can coexist.
wor  [11:0] joy1_btns, joy2_btns;
wire [11:0] hid1, hid2;

`ifdef MISTLE
`define NO_RV
`endif

`ifdef MCU_BL616
`define NO_RV
`endif

`ifndef MCU_BL616
assign hid1 = 12'b0;
assign hid2 = 12'b0;
`endif

// SNES order: R L X A Right Left Down Up Start Select Y B.
// For pads without Start/Select, hold X+Y and press A/B respectively.
// After the first chord, keep chord mode active until X or Y is released,
// allowing repeated A/B presses without sending the held X+Y to the game.
// Consume the face buttons while a chord is active so games see only
// Start/Select (plus any held directions or shoulder buttons).
function [11:0] map_joy_chords;
    input [11:0] buttons;
    input chord_start, chord_select;
    input chord_active;
    begin
        map_joy_chords = buttons;
        map_joy_chords[9:8] = buttons[9:8] & {2{~chord_active}}; // X, A
        map_joy_chords[3] = buttons[3] | chord_start;   // Start
        map_joy_chords[2] = buttons[2] | chord_select;  // Select
        map_joy_chords[1:0] = buttons[1:0] & {2{~chord_active}}; // Y, B
    end
endfunction

wire [11:0] joy_raw [0:1];
wire [11:0] hid_raw [0:1];
wire [11:0] joy_mapped [0:1];
wire [11:0] joy_snes_mapped [0:1];

assign joy_raw[0] = joy1_btns;
assign joy_raw[1] = joy2_btns;
assign hid_raw[0] = hid1;
assign hid_raw[1] = hid2;

genvar joy_idx;
generate for (joy_idx = 0; joy_idx < 2; joy_idx = joy_idx + 1) begin : joy_chords
    wire [11:0] snes_raw = joy_raw[joy_idx] | hid_raw[joy_idx];
    wire chord_base = joy_raw[joy_idx][9] & joy_raw[joy_idx][1];
    wire snes_chord_base = snes_raw[9] & snes_raw[1];
    reg [1:0] chord_q, snes_chord_q; // {Start, Select}
    reg chord_active_q, snes_chord_active_q;

    // Only chord detection is registered; ordinary buttons stay combinational.
    always @(posedge mclk or negedge resetn) begin
        if (!resetn) begin
            chord_q <= 2'b0;
            snes_chord_q <= 2'b0;
            chord_active_q <= 1'b0;
            snes_chord_active_q <= 1'b0;
        end else begin
            chord_q <= {chord_base & joy_raw[joy_idx][8],
                        chord_base & joy_raw[joy_idx][0]};
            snes_chord_q <= {snes_chord_base & snes_raw[8],
                             snes_chord_base & snes_raw[0]};
            chord_active_q <= chord_base &
                              (chord_active_q | joy_raw[joy_idx][8] | joy_raw[joy_idx][0]);
            snes_chord_active_q <= snes_chord_base &
                                   (snes_chord_active_q | snes_raw[8] | snes_raw[0]);
        end
    end

    assign joy_mapped[joy_idx] = map_joy_chords(joy_raw[joy_idx], chord_q[1], chord_q[0], chord_active_q);
    assign joy_snes_mapped[joy_idx] = map_joy_chords(snes_raw, snes_chord_q[1], snes_chord_q[0], snes_chord_active_q);
end endgenerate

wire [11:0] joy1_mapped = joy_mapped[0], joy2_mapped = joy_mapped[1];
wire [11:0] joy1_snes_mapped = joy_snes_mapped[0], joy2_snes_mapped = joy_snes_mapped[1];

wire pause_snes_for_frame_sync;

wire [7:0] loader_do;
wire loader_do_valid, loader_do_ready;
wire loader_byte_accepted /* synthesis syn_keep=1 */;
wire loading, header_finished;

`ifdef MISTLE
wire header_ok;
`endif

reg loaded;

reg [22:0] loader_addr = 0;

wire  [7:0] smc_rom_type /* synthesis syn_keep=1 */;
wire  [3:0] smc_rom_size /* synthesis syn_keep=1 */;
wire  [3:0] smc_ram_size /* synthesis syn_keep=1 */;
wire [23:0] smc_rom_mask /* synthesis syn_keep=1 */;
wire [23:0] smc_ram_mask /* synthesis syn_keep=1 */;

wire sdram_refreshing;

wire refresh;
wire snes_enable;

// values set via OSD (if present)
wire osd_reset;

reg snes_resetn = 1'b0;
`ifndef DDR3_ROMCHK
wire chk_done = 1'b1;
`else
reg chk_done = 1'b0;             // the game waits until the cartridge has been read back twice
`endif

always @(posedge mclk, negedge iosys_resetn) begin
    if (~iosys_resetn)
        snes_resetn <= 1'b0;
    else
`ifdef DDR3_HYB
        snes_resetn <= iosys_resetn & ~loading & loaded & chk_done & !osd_reset;   // the loader FIFO empties after loading ends
`else
        snes_resetn <= iosys_resetn & ~loading & !osd_reset;
`endif
end

wire ddr_stall;
wire rom_soon, ddr_hold, vram_wr_open;
reg rom_quiet = 1'b0;
wire [127:0] ddr_rows; wire ddr_ok, ddr_done, ddr_rom_ack; wire [3:0] ddr_page;
`ifdef DDR3_ONLY
// The frame sync pause lasts 4 mclk longer, so that a refresh which has just started is over when the console goes on.
reg [3:0] fs_d = 4'd0;
always @(posedge mclk) fs_d <= {fs_d[2:0], pause_snes_for_frame_sync};
wire fs_pause = pause_snes_for_frame_sync | (|fs_d);
wire fs_resume = ~pause_snes_for_frame_sync & (|fs_d);
assign snes_enable = loaded && ~fs_pause && ~ddr_stall;
`else
assign snes_enable = loaded && ~pause_snes_for_frame_sync && ~ddr_stall;
`endif

wire sysclkf_ce, sysclkr_ce, sysclkf_pre;
`ifdef DDR3_ONLY
wire cycle_wait = ddr_stall;
`else
wire cycle_wait = 1'b0;
`endif
wire overlay;

`ifdef CHIP_DSPn
parameter USE_DSPn = 1;
`else
parameter USE_DSPn = 0;
`endif

`ifdef CHIP_GSU
parameter USE_GSU = 1;
`else
parameter USE_GSU = 0;
`endif

`ifndef DISABLE_SNES
main #(
    .USE_DSPn(USE_DSPn),
    .USE_GSU(USE_GSU),
    .USE_SS(1'b0)
) main (
    .MCLK(mclk), .ACLK(mclk), .RESET_N(snes_resetn), .ENABLE(snes_enable),
    .SYSCLKF_CE(sysclkf_ce), .CYCLE_WAIT(cycle_wait), .SYSCLKF_PRE(sysclkf_pre), .SYSCLKR_CE(sysclkr_ce), .REFRESH(refresh),

    .ROM_TYPE(smc_rom_type), .ROM_MASK(smc_rom_mask), .RAM_MASK(smc_ram_mask), .RAM_SIZE(smc_ram_size),

    .ROM_ADDR(ROM_ADDR), .ROM_D(ROM_D), .ROM_Q(ROM_Q),
    .ROM_CE_N(ROM_CE_N), .ROM_OE_N(ROM_OE_N), .ROM_WE_N(ROM_WE_N),
    .ROM_WORD(ROM_WORD), .ROM_DONE(ROM_DONE),

    .GSU_ACTIVE(GSU_ACTIVE), .GSU_RAM_ACCESS(GSU_RAM_ACCESS), .GSU_ROM_ACCESS(GSU_ROM_ACCESS),

    .BSRAM_ADDR(BSRAM_ADDR), .BSRAM_D(BSRAM_D), .BSRAM_Q(BSRAM_Q),
    .BSRAM_CE_N(BSRAM_CE_N), .BSRAM_OE_N(BSRAM_OE_N), .BSRAM_WE_N(BSRAM_WE_N),
    .BSRAM_RD_N(BSRAM_RD_N), .BSRAM_DONE(BSRAM_DONE),

    .WRAM_ADDR(WRAM_ADDR), .WRAM_D(WRAM_D), .WRAM_Q(WRAM_Q),
    .WRAM_CE_N(WRAM_CE_N), .WRAM_OE_N(WRAM_OE_N), .WRAM_WE_N(WRAM_WE_N),
    .WRAM_RD_N(WRAM_RD_N),

    .VRAM1_ADDR(VRAM1_ADDR), .VRAM1_DI(VRAM1_Q), .VRAM1_DO(VRAM1_D),
    .VRAM1_WE_N(VRAM1_WE_N), .VRAM2_ADDR(VRAM2_ADDR), .VRAM2_DI(VRAM2_Q),
    .VRAM2_DO(VRAM2_D), .VRAM2_WE_N(VRAM2_WE_N), .VRAM_OE_N(VRAM_OE_N),

    .ARAM_ADDR(ARAM_ADDR), .ARAM_Q(ARAM_Q), .ARAM_D(ARAM_D),
    .ARAM_CE_N(ARAM_CE_N), .ARAM_OE_N(ARAM_OE_N), .ARAM_WE_N(ARAM_WE_N),

    .BLEND(BLEND), .PAL(PAL), .HIGH_RES(), .FIELD(), .INTERLACE(),
    .DOTCLK(dotclk), .R(R_OUT), .G(G_OUT), .B(B_OUT), .HBLANKn(hblankn),
    .VBLANKn(vblankn), .X_OUT(x_out), .Y_OUT(y_out),

    .JOY1_DI(overlay?2'b11:snes_joy1_di), .JOY2_DI(overlay?2'b11:snes_joy2_di), .JOY_STRB(snes_joy_strb),
    .JOY1_CLK(snes_joy1_clk), .JOY2_CLK(snes_joy2_clk),

    .AUDIO_L(audio_l), .AUDIO_R(audio_r), .AUDIO_READY(audio_ready),

    .JOY1_P6(), .JOY2_P6(), .JOY2_P6_in(1'b0), .DOT_CLK_CE(DOT_CLK_CE), .SMP_CE(SMP_CE), .VRAM_QUIET(VRAM_QUIET), .VRAM_IDLE(VRAM_IDLE),
`ifdef DDR3_PARITY
    .SMP_DBG(SMP_DBG),
`endif
`ifdef DDR3_DUMP
    .SMP_DBG(SMP_DBG),
`endif
`ifdef DDR3_APU
    .SMP_DBG(SMP_DBG),
`endif
`ifdef DDR3_CRASH
    .SMP_DBG(SMP_DBG),
`endif
    .EXT_RTC(65'd0),
    .GG_EN(1'b0), .GG_CODE(129'd0), .GG_RESET(1'b0), .GG_AVAILABLE(),
    .SPC_MODE(1'b0), .IO_ADDR(17'd0), .IO_DAT(16'd0), .IO_WR(1'b0),

    .TURBO(1'b0), .DSP_FREQ(1'b0),

    .GSU_TURBO(1'b0), .GSU_FASTROM(1'b0), .SUFAMI_SWAP(1'b0), .CC_DIP(8'd0),

    .MSU_TRACK_MOUNTING(1'b0), .MSU_TRACK_MISSING(1'b0), .MSU_AUDIO_STOP(1'b0),
    .MSU_AUDIO_SECTOR(22'd0), .MSU_AUDIO_LOOP_INDEX(32'd0),
    .MSU_DATA(8'd0), .MSU_DATA_ACK(1'b0), .MSU_ENABLE(1'b0),

    .SS_SAVE(1'b0), .SS_TOSD(1'b0), .SS_LOAD(1'b0), .SS_SLOT(2'b00),
    .SS_DDR_DI(64'd0), .SS_DDR_ACK(1'b0),

    .DBG_BG_EN(5'b11111), .DBG_CPU_EN(1'b1)
);
`endif

// Independent ROM and WRAM requests share SDRAM channel 0 with BSRAM and RV.
`ifdef DDR3_HYB
// The Companion pushes ROM bytes at the SD rate and ignores dout_ready. A DDR3 write takes longer to
// acknowledge than an SDRAM write, so words go through a 256-word FIFO and are written to DDR3 as fast as
// it takes them. `loaded` waits until the FIFO is empty.
reg  [15:0] ld_fifo [0:255];
reg  [15:0] ld_q;
reg   [8:0] ld_wp = 9'd0, ld_rp = 9'd0;
reg  [21:0] ld_waddr = 22'd0;
reg   [1:0] ld_wait = 2'd0;
reg         ld_pend = 1'b0;
wire        ld_empty = (ld_wp == ld_rp);
wire  [8:0] ld_count = ld_wp - ld_rp;
reg         ld_loading_q = 1'b0;
always @(posedge mclk) ld_q <= ld_fifo[ld_rp[7:0]];
`endif
reg         rom_req;
wire        rom_req_ack;
reg  [22:0] rom_addr_sd;
wire [15:0] rom_word;
reg  [15:0] rom_din;
reg   [1:0] rom_ds;
reg         rom_we;
reg         rom_word_valid;
`ifdef DDR3_ROMCHK
reg         chk_wait = 1'b0;
reg  [22:0] chk_n = 23'd0;        // {second pass, word}
reg  [15:0] sum_w = 16'd0, sum_r[0:1];
`endif
reg         rom_gsu;
reg         rom_done;
reg         rom_done_r;

// Start from CE so CPU reads have time to complete before sampling.
// The GSU asserts CE only while its ROM state selects a valid fetch address.
wire        rom_rd = ~ROM_CE_N;

reg         wram_req;
wire        wram_req_ack;
reg  [16:0] wram_addr_sd;
wire [15:0] wram_word;
reg   [7:0] wram_din;
reg         wram_word_valid;
reg         wram_wr_r;
reg         wram_we;

wire        wram_rd = ~WRAM_CE_N & ~WRAM_RD_N;
wire        wram_wr = ~WRAM_CE_N & ~WRAM_WE_N;
`ifdef DDR3_ONLY
// DMA to $2180: the ROM data may not be there yet when the write strobe starts, so a write is taken one mclk into it
// or later, when no ROM read is running.
reg         wram_wr_q = 1'b0;
always @(posedge mclk) wram_wr_q <= wram_wr;
wire        wram_wr_go = wram_wr & wram_wr_q & (rom_req == rom_req_ack);
`else
wire        wram_wr_go = wram_wr;
`endif

reg         bsram_req;
wire        bsram_req_ack;
reg  [19:0] bsram_addr_sd /* synthesis syn_keep=1 */;
wire  [7:0] bsram_dout /* synthesis syn_keep=1 */;
wire [15:0] bsram_word;
reg         bsram_word_valid;
reg   [7:0] bsram_din /* synthesis syn_keep=1 */;
reg         bsram_wr_r /* synthesis syn_keep=1 */;
reg         bsram_we;
wire        bsram_done /* synthesis syn_keep=1 */;
reg         bsram_gsu /* synthesis syn_keep=1 */;
reg         bsram_done_r;

wire        bsram_rd = ~BSRAM_CE_N & ~BSRAM_RD_N;
wire        bsram_wr = ~BSRAM_CE_N & ~BSRAM_WE_N;

`ifdef BSRAM_BRAM
wire bsram_write_request = 0;
wire bsram_read_request  = 0;
`elsif BSRAM_CACHE
wire [19:0] bsram_sd_addr;
wire [15:0] bsram_sd_din;
wire [15:0] bsram_sd_word;
wire  [1:0] bsram_sd_ds;
wire        bsram_sd_we;
wire        bsram_sd_req;
wire        bsram_sd_ack;
wire        bsram_sd_done;
wire        bsram_cache_busy;
reg         bsram_uncached;

reg         bsram_cache_clear;
reg   [2:0] bsram_cache_snes_resetn_r;

bsram_cache bsram_cache_inst (
    .clk(fclk), .resetn(fclk_resetn), .clear(bsram_cache_clear),
    .front_addr(bsram_addr_sd), .front_din(bsram_din),
    .front_we(bsram_we), .front_req(bsram_req),
    .front_inhibit({bsram_uncached, ~bsram_gsu}), .front_ack(bsram_req_ack),
    .front_done(bsram_done), .front_dout(bsram_dout),
    .sd_addr(bsram_sd_addr), .sd_din(bsram_sd_din),
    .sd_ds(bsram_sd_ds), .sd_we(bsram_sd_we), .sd_req(bsram_sd_req),
    .sd_ack(bsram_sd_ack), .sd_done(bsram_sd_done), .sd_dout(bsram_sd_word),
    .busy(bsram_cache_busy), .dbg_state()
);
// Update the tracked address/write strobe only when the cache can accept a request.
wire bsram_write_request = ((bsram_wr && (BSRAM_ADDR != bsram_addr_sd)) || (bsram_wr && ~bsram_wr_r)) && !bsram_cache_busy && snes_resetn;
wire bsram_read_request  =  (bsram_rd && (BSRAM_ADDR != bsram_addr_sd || !bsram_word_valid)) && !bsram_cache_busy && snes_resetn;

always @(posedge fclk) begin
    if (!fclk_resetn) begin
        bsram_cache_snes_resetn_r <= 0;
        bsram_cache_clear <= 0;
    end else begin
        // Two synchronization stages followed by the previous synchronized value.
        bsram_cache_snes_resetn_r <= {bsram_cache_snes_resetn_r[1:0], snes_resetn};
        bsram_cache_clear <= !bsram_cache_snes_resetn_r[1] && bsram_cache_snes_resetn_r[2];
    end
end
`else
// Update the tracked address/write strobe only when the cache can accept a request.
wire bsram_write_request = ((bsram_wr && (BSRAM_ADDR != bsram_addr_sd)) || (bsram_wr && ~bsram_wr_r));
wire bsram_read_request  =  (bsram_rd && (BSRAM_ADDR != bsram_addr_sd || !bsram_word_valid));

assign bsram_dout = BSRAM_ADDR[0] ? bsram_word[15:8] : bsram_word[7:0];
`endif

reg         aram_req;
wire        aram_req_ack;
reg  [15:0] aram_addr_sd;
reg   [7:0] aram_din;
wire [15:0] aram_word;
reg         aram_word_valid;
reg         aram_wr_r;
wire        aram_rd = ~ARAM_CE_N & ~ARAM_OE_N;
wire        aram_wr = ~ARAM_CE_N & ~ARAM_WE_N;

assign ROM_Q  = (ROM_WORD || ~ROM_ADDR[0]) ? rom_word : { rom_word[7:0], rom_word[15:8] };
assign WRAM_Q = WRAM_ADDR[0] ? wram_word[15:8] : wram_word[7:0];
assign BSRAM_Q = bsram_dout;
assign ARAM_Q = ARAM_ADDR[0] ? aram_word[15:8] : aram_word[7:0];

// Hold completion high until the next ROM request snapshots the done toggle.
assign ROM_DONE = (rom_done_r != rom_done);

`ifdef BSRAM_BRAM
assign BSRAM_DONE = 1'b1;
`else
assign BSRAM_DONE = (bsram_done_r != bsram_done);
`endif

// Queue ROM/WRAM/ARAM when their own ACK matches req; BSRAM uses cache busy.
// Read word tracking suppresses repeats until the address changes; adjacent
// ROM bytes share one SDRAM read. Loader writes override a coincident ROM read.
always @(posedge mclk) begin
    if (~resetn) begin
        wram_wr_r <= 0;
        wram_we <= 0;
        bsram_wr_r <= 0;
        bsram_we <= 0;
`ifdef BSRAM_CACHE
        bsram_uncached <= 0;
`endif
        aram_wr_r <= 0;

        rom_word_valid <= 0;
        wram_word_valid <= 0;
        bsram_word_valid <= 0;
        aram_word_valid <= 0;

        wram_req <= 0;
        rom_req <= 0;
        bsram_req <= 0;
        aram_req <= 0;

        rom_done_r <= rom_done;
        bsram_done_r <= bsram_done;

    end else begin
`ifdef DDR3_HYB
        ld_loading_q <= loading;
        if (loading & ~ld_loading_q) begin ld_rp <= 9'd0; ld_waddr <= 22'd0; ld_wait <= 2'd0; end
        else if (ld_empty) ld_wait <= 2'd2;
        else if (ld_wait != 2'd0) ld_wait <= ld_wait - 2'd1;
`endif
        if (!wram_wr) wram_wr_r <= 0;
        if (!bsram_wr) bsram_wr_r <= 0;
        if (!aram_wr) aram_wr_r <= 0;
`ifdef BSRAM_CACHE
        if (!snes_resetn) begin
            bsram_word_valid <= 0;
            bsram_wr_r <= 0;
        end
`endif

        if (rom_req == rom_req_ack) begin
            if (chk_done && rom_rd && (ROM_ADDR[22:1] != rom_addr_sd[22:1] || !rom_word_valid)) begin
                rom_addr_sd <= ROM_ADDR[22:0];
                rom_word_valid <= 1;
                rom_done_r <= rom_done;

                rom_req <= ~rom_req;
                rom_we <= 0;
                rom_ds <= 2'b11;
                rom_gsu <= GSU_ROM_ACCESS;
            end

`ifdef DDR3_HYB
            if (!loaded && !ld_empty && ld_wait == 2'd0) begin
                rom_addr_sd <= {ld_waddr, 1'b0};
                rom_word_valid <= 0;
                rom_done_r <= rom_done;

                rom_req <= ~rom_req;
                rom_we <= 1;
                rom_ds <= 2'b11;
                rom_din <= ld_q;
                rom_gsu <= 0;
                ld_rp <= ld_rp + 9'd1;
                ld_waddr <= ld_waddr + 22'd1;
                ld_wait <= 2'd2;
            end
`else
            if (loading && loader_do_valid && loader_do_ready && header_finished && loader_addr[0]) begin
                rom_addr_sd <= loader_addr;
                rom_word_valid <= 0;
                rom_done_r <= rom_done;

                rom_req <= ~rom_req;
                rom_we <= 1;
                rom_ds <= 2'b11;
                rom_din <= {loader_do, loader_do_r};
                rom_gsu <= 0;
            end
`endif
        end

`ifdef DDR3_ROMCHK
        // Rotating sums over the words written by the loader and over two read-backs of the whole cartridge
        if (loading) begin
            chk_done <= 1'b0; chk_wait <= 1'b0; chk_n <= 23'd0; if (~ld_loading_q) sum_w <= 16'd0; sum_r[0] <= 16'd0; sum_r[1] <= 16'd0;
        end
        if (rom_req == rom_req_ack && !loaded && !ld_empty && ld_wait == 2'd0) sum_w <= {sum_w[14:0], sum_w[15]} + ld_q;
        if (loaded && !loading && !chk_done && rom_req == rom_req_ack) begin
            if (chk_wait) begin
                sum_r[chk_n[22]] <= {sum_r[chk_n[22]][14:0], sum_r[chk_n[22]][15]} + rom_word;
                chk_wait <= 1'b0;
                if (chk_n[21:0] + 22'd1 == ld_waddr) begin chk_n <= {1'b1, 22'd0}; if (chk_n[22]) begin chk_done <= 1'b1; rom_word_valid <= 0; end end
                else chk_n <= chk_n + 23'd1;
            end else begin
                rom_addr_sd <= {chk_n[21:0], 1'b0}; rom_we <= 0; rom_ds <= 2'b11; rom_req <= ~rom_req; chk_wait <= 1'b1;
            end
        end
`endif
        if (wram_req == wram_req_ack) begin
            if ((wram_rd && (WRAM_ADDR[16:1] != wram_addr_sd[16:1] || !wram_word_valid)) ||
                (wram_wr_go && (WRAM_ADDR[16:0] != wram_addr_sd[16:0])) ||
                (wram_wr_go && ~wram_wr_r)) begin
                wram_addr_sd <= WRAM_ADDR;
                wram_word_valid <= ~wram_wr;
                wram_wr_r <= wram_wr;
                wram_we <= wram_wr;

                wram_req <= ~wram_req;
                wram_din <= WRAM_D;
            end
        end

`ifndef BSRAM_CACHE
        if (bsram_req == bsram_req_ack) begin
`endif
        if (bsram_read_request || bsram_write_request) begin
            bsram_addr_sd <= BSRAM_ADDR;
            bsram_word_valid <= ~bsram_wr;
            bsram_wr_r <= bsram_wr;
            bsram_we <= bsram_wr;
            bsram_done_r <= bsram_done;

            bsram_req <= ~bsram_req;
            bsram_din <= BSRAM_D;
            bsram_gsu <= GSU_RAM_ACCESS;
`ifdef BSRAM_CACHE
            // Cache only GSU cartridges; their shared SNES/RV region also bypasses.
`ifdef NANO
            bsram_uncached <= !GSU_ACTIVE || BSRAM_ADDR[16:10] == 7'h1F; // include 128 KiB mirrors
`else
            bsram_uncached <= !GSU_ACTIVE || BSRAM_ADDR[19:10] == 10'h01F;
`endif
`endif
        end
`ifndef BSRAM_CACHE
        end
`endif

        if (aram_req == aram_req_ack) begin
            if ((aram_rd && (ARAM_ADDR[15:1] != aram_addr_sd[15:1] || !aram_word_valid)) ||
                (aram_wr && (ARAM_ADDR[15:0] != aram_addr_sd[15:0])) ||
                (aram_wr && ~aram_wr_r)) begin
                aram_addr_sd <= ARAM_ADDR;
                aram_word_valid <= ~aram_wr;
                aram_wr_r <= aram_wr;

                aram_req <= ~aram_req;
                aram_din <= ARAM_D;
            end
        end
    end
end

`ifndef NO_RV
localparam RV_IDLE_REQ0 = 3'd0;
localparam RV_WAIT0_REQ1 = 3'd1;
localparam RV_DATA0 = 3'd2;
localparam RV_WAIT1 = 3'd3;
localparam RV_DATA1 = 3'd4;

reg [2:0]   rvst;

wire        rv_valid;
reg         rv_ready;
wire [22:0] rv_addr;
wire [31:0] rv_wdata;
wire [3:0]  rv_wstrb;
reg  [15:0] rv_dout0;
wire [31:0] rv_rdata = {rv_dout, rv_dout0};
reg         rv_valid_r;
reg         rv_word;           // which word
reg         rv_req;            // SDRAM request toggle
wire [15:0] rv_sdram_dout;
reg [1:0]   rv_ds;
reg         rv_new_req;
wire        rv_write = |rv_wstrb;
wire        rv_new_req_t = rv_valid & ~rv_valid_r;
wire        rv_sdram_req_ack;
`else
wire        rv_req = 1'b0;
wire [15:0] rv_sdram_dout = 16'h0000;
wire        rv_sdram_req_ack = 1'b0;
`endif

`ifdef BSRAM_BRAM
// IOSys maps 0x700000-0x7fffff to BSRAM. The 64 KiB block RAM mirrors
// throughout that window, as it does for the SNES BSRAM address port.
reg         bsram_bram_req_ack;
wire        bsram_bram_en = resetn;  // continuous read
`ifndef NO_RV
wire        rv_bsram_sel = rv_addr[22:20] == 3'b111;
reg         rv_bram_req, rv_bram_req_ack;
wire [15:0] rv_bram_dout;
wire        rv_req_ack = rv_bsram_sel ? rv_bram_req_ack : rv_sdram_req_ack;
wire        rv_req_active = rv_bsram_sel ? rv_bram_req : rv_req;
wire [15:0] rv_dout = rv_bsram_sel ? rv_bram_dout : rv_sdram_dout;
wire        rv_bram_en = resetn && (rv_bram_req ^ rv_bram_req_ack);
`endif

bsram_bram bsram_mem (
    .clk(mclk),
    .snes_en(bsram_bram_en), .snes_addr(BSRAM_ADDR[15:0]),
    .snes_we(bsram_wr), .snes_din(BSRAM_D), .snes_dout(bsram_dout),
`ifdef NO_RV
    .rv_en(1'b0), .rv_addr(16'h00000),
    .rv_we(1'b0), .rv_ds(2'b00),
    .rv_din(16'h0000), .rv_dout()
`else
    .rv_en(rv_bram_en), .rv_addr({rv_addr[15:2], rv_word}),
    .rv_we(rv_write), .rv_ds(rv_ds),
    .rv_din(rv_word ? rv_wdata[31:16] : rv_wdata[15:0]), .rv_dout(rv_bram_dout)
`endif
);

always @(posedge mclk) begin
    if (~resetn) begin
        bsram_bram_req_ack <= 0;
`ifndef NO_RV
        rv_bram_req_ack <= 0;
`endif

    end else begin
        bsram_bram_req_ack <= bsram_req;
`ifndef NO_RV
        rv_bram_req_ack <= rv_bram_req;
`endif
    end
end

assign bsram_req_ack = bsram_bram_req_ack;

`else
wire        rv_req_ack = rv_sdram_req_ack;
wire        rv_req_active = rv_req;
wire [15:0] rv_dout = rv_sdram_dout;
`endif

`ifndef DDR3_ONLY
reg vram1_req;
reg vram2_req;

reg [14:0] vram1_addr_sd, vram2_addr_sd;
reg        vram1_we_n_r,  vram2_we_n_r;
reg  [7:0] vram1_din,     vram2_din;

wire vram1_read_request = ~VRAM_OE_N && (VRAM1_ADDR[14:0] != vram1_addr_sd);
wire vram2_read_request = ~VRAM_OE_N && (VRAM2_ADDR[14:0] != vram2_addr_sd);

wire vram1_write_request = ~VRAM1_WE_N && vram1_we_n_r;
wire vram2_write_request = ~VRAM2_WE_N && vram2_we_n_r;

wire vram_pending = vram1_read_request || vram2_read_request || vram1_write_request || vram2_write_request;

always @(posedge mclk) begin
    vram1_we_n_r <= VRAM1_WE_N;
    if (vram1_read_request || vram1_write_request) begin
        vram1_addr_sd <= VRAM1_ADDR[14:0];
        vram1_din <= VRAM1_D;
        vram1_req <= ~vram1_req;
    end

    vram2_we_n_r <= VRAM2_WE_N;
    if (vram2_read_request || vram2_write_request) begin
        vram2_addr_sd <= VRAM2_ADDR[14:0];
        vram2_din <= VRAM2_D;
        vram2_req <= ~vram2_req;
    end
end
`endif

`ifdef DDR3_ONLY
// Every memory is in the DDR3. The carrier SDRAM is parked: clock stopped, CKE low, not selected, data lines released.
assign IO_sdram_dq = {SDRAM_DATA_WIDTH{1'bz}};
assign O_sdram_addr = {SDRAM_ROW_WIDTH{1'b0}};
assign O_sdram_ba = 2'b00;
assign O_sdram_dqm = {(SDRAM_DATA_WIDTH/8){1'b1}};
assign O_sdram_cke = 1'b0;
assign {O_sdram_cs_n, O_sdram_ras_n, O_sdram_cas_n, O_sdram_wen_n} = 4'b1111;

sdram_snes_ddr3only sdram(
    .clk27(sys_clk), .pclk(fclk), .mclk(mclk), .pll_lock(pll_snes_lock), .resetn(sdram_resetn), .ready(sdram_ready),
    .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS), .DDR3_A(DDR3_A), .DDR3_BA(DDR3_BA),
    .DDR3_nWE(DDR3_nWE), .DDR3_nRAS(DDR3_nRAS), .DDR3_nCAS(DDR3_nCAS), .DDR3_CK(DDR3_CK),
    .DDR3_nRESET(DDR3_nRESET), .DDR3_CKE(DDR3_CKE), .DDR3_ODT(DDR3_ODT), .DDR3_DM(DDR3_DM),
    .dot_clk(dotclk), .sys_ce(sysclkf_ce), .smp_ce(SMP_CE),
    .rom_addr(rom_addr_sd[22:1]), .rom_din(rom_din), .rom_dout(rom_word),
    .rom_req(rom_req), .rom_soon(rom_soon), .rom_req_ack(rom_req_ack), .rom_we(rom_we), .rom_ds(rom_ds),
    .wram_addr(wram_addr_sd), .wram_din(wram_din), .wram_dout(wram_word),
    .wram_req(wram_req), .wram_req_ack(wram_req_ack), .wram_we(wram_we),
    .bsram_addr(bsram_addr_sd), .bsram_din({bsram_din, bsram_din}), .bsram_dout(bsram_word),
    .bsram_req(bsram_req), .bsram_req_ack(bsram_req_ack), .bsram_we(bsram_we),
    .bsram_ds({bsram_addr_sd[0], ~bsram_addr_sd[0]}),
    .aram_addr(ARAM_ADDR), .aram_din(ARAM_D), .aram_dout(aram_word),
    .aram_ce_n(ARAM_CE_N), .aram_oe_n(ARAM_OE_N), .aram_we_n(ARAM_WE_N),
    .vram_oe_n(VRAM_OE_N), .vram_idle(VRAM_IDLE), .vram_quiet(VRAM_QUIET), .run(snes_enable), .resume(fs_resume), .hold(ddr_hold), .vram_wr_open(vram_wr_open),
    .vram1_addr(VRAM1_ADDR[14:0]), .vram1_din(VRAM1_D), .vram1_dout(VRAM1_Q), .vram1_we_n(VRAM1_WE_N),
    .vram2_addr(VRAM2_ADDR[14:0]), .vram2_din(VRAM2_D), .vram2_dout(VRAM2_Q), .vram2_we_n(VRAM2_WE_N),
    .stat_clr(~snes_resetn), .dbg_rows(ddr_rows), .dbg_done(ddr_done)
);
assign ddr_ok = ddr_done;
assign aram_req_ack = 1'b0;                      // the ARAM request registers are not used
assign ddr_page = 4'd0;
assign ddr_rom_ack = rom_req_ack;
always @* rom_done = rom_req_ack;               // the acks toggle once per finished request
assign bsram_done = bsram_req_ack;
`else
`ifdef DDR3_HYB
sdram_snes_ddr3 sdram(
    .clk27(sys_clk),
    .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS), .DDR3_A(DDR3_A), .DDR3_BA(DDR3_BA),
    .DDR3_nWE(DDR3_nWE), .DDR3_nRAS(DDR3_nRAS), .DDR3_nCAS(DDR3_nCAS), .DDR3_CK(DDR3_CK),
    .DDR3_nRESET(DDR3_nRESET), .DDR3_CKE(DDR3_CKE), .DDR3_ODT(DDR3_ODT), .DDR3_DM(DDR3_DM),
    .dbg_rows(ddr_rows), .dbg_ok(ddr_ok), .dbg_page(ddr_page), .dbg_done(ddr_done), .dbg_rom_ack(ddr_rom_ack), .rom_quiet(rom_quiet),
`else
sdram_snes sdram(
`endif
    .clk(fclk), .mclk(mclk), .clkref(DOT_CLK_CE), .resetn(sdram_resetn), .ready(sdram_ready), .refreshing(sdram_refreshing),

    // SDRAM pins
    .SDRAM_DQ(IO_sdram_dq), .SDRAM_A(O_sdram_addr), .SDRAM_BA(O_sdram_ba),
    .SDRAM_nCS(O_sdram_cs_n), .SDRAM_nWE(O_sdram_wen_n), .SDRAM_nRAS(O_sdram_ras_n),
    .SDRAM_nCAS(O_sdram_cas_n), .SDRAM_CKE(O_sdram_cke), .SDRAM_DQM(O_sdram_dqm),

    // WRAM accesses
    .wram_addr(wram_addr_sd), .wram_din(wram_din), .wram_dout(wram_word),
    .wram_req(wram_req), .wram_req_ack(wram_req_ack), .wram_we(wram_we),

    // CPU/GSU ROM reads and cartridge loader writes
    .rom_addr(rom_addr_sd[22:1]), .rom_din(rom_din), .rom_dout(rom_word),
    .rom_req(rom_req), .rom_req_ack(rom_req_ack), .rom_we(rom_we), .rom_ds(rom_ds),
    .rom_done(rom_done), .rom_gsu(rom_gsu),

    // BSRAM accesses
`ifdef BSRAM_BRAM
    .bsram_addr(20'b0), .bsram_din(8'b0), .bsram_dout(),
    .bsram_req(1'b0), .bsram_req_ack(), .bsram_we(1'b0),
    .bsram_done(),
`elsif BSRAM_CACHE
    .bsram_addr(bsram_sd_addr), .bsram_din(bsram_sd_din), .bsram_dout(bsram_sd_word),
    .bsram_req(bsram_sd_req), .bsram_req_ack(bsram_sd_ack), .bsram_we(bsram_sd_we),
    .bsram_ds(bsram_sd_ds), .bsram_done(bsram_sd_done), .bsram_gsu(bsram_gsu),
`else
    .bsram_addr(bsram_addr_sd), .bsram_din({bsram_din, bsram_din}), .bsram_dout(bsram_word),
    .bsram_req(bsram_req), .bsram_req_ack(bsram_req_ack), .bsram_we(bsram_we),
    .bsram_ds({bsram_addr_sd[0], ~bsram_addr_sd[0]}), .bsram_done(bsram_done), .bsram_gsu(bsram_gsu),
`endif

    // ARAM accesses
    .aram_addr(aram_addr_sd), .aram_din(aram_din), .aram_dout(aram_word),
    .aram_req(aram_req), .aram_req_ack(aram_req_ack), .aram_we(aram_wr_r),

    // VRAM accesses
    .vram1_addr(vram1_addr_sd), .vram1_din(vram1_din), .vram1_dout(VRAM1_Q),
    .vram1_req(vram1_req), .vram1_ack(), .vram1_we(~vram1_we_n_r),

    .vram2_addr(vram2_addr_sd), .vram2_din(vram2_din), .vram2_dout(VRAM2_Q),
    .vram2_req(vram2_req), .vram2_ack(), .vram2_we(~vram2_we_n_r),

    .vram_pending(vram_pending),

    // IOSys risc-v softcore
`ifdef NO_RV
    .rv_addr(22'h00000), .rv_din(16'h0000), .rv_dout(),
    .rv_req(1'b0), .rv_req_ack(), .rv_ds(2'b00), .rv_we(1'b0)
`else
    .rv_addr({rv_addr[22:2], rv_word}), .rv_din(rv_word ? rv_wdata[31:16] : rv_wdata[15:0]), .rv_dout(rv_sdram_dout),
    .rv_req(rv_req), .rv_req_ack(rv_sdram_req_ack), .rv_ds(rv_ds), .rv_we(rv_wstrb != 0)
`endif
);
`endif

`ifdef DDR3_ONLY
// A wait state for the rare access that a refresh or a pile-up delays: ENABLE is low in the one mclk that would end the bus cycle. The CPU
// or DMA does not move on, the clock generator runs another cycle, and the data is there at the end of that one.
wire w_rom   = rom_rd && !BSRAM_OE_N && (ROM_ADDR[22:1] != rom_addr_sd[22:1] || !rom_word_valid || (rom_req != rom_req_ack && !rom_soon));
wire w_wram  = wram_rd && !WRAM_OE_N && (WRAM_ADDR[16:1] != wram_addr_sd[16:1] || !wram_word_valid || wram_req != wram_req_ack);
wire w_wrwr  = wram_wr && !wram_wr_r && !(wram_wr_go && wram_req == wram_req_ack);           // this write has not been taken
wire w_bsram = bsram_rd && (BSRAM_ADDR != bsram_addr_sd || !bsram_word_valid || bsram_req != bsram_req_ack);
reg ddr_wait = 1'b0;
reg [15:0] wait_n = 16'd0;
always @(posedge mclk) begin
    ddr_wait <= snes_resetn && sysclkf_pre && (w_rom || w_wram || w_wrwr || w_bsram || vram_wr_open || ddr_hold);
    if (!snes_resetn) wait_n <= 16'd0; else if (ddr_wait && !(&wait_n)) wait_n <= wait_n + 16'd1;
end
// A pause at any other moment would lose writes: the write strobes start in the middle of a bus cycle, and only while ENABLE is high. So
// ddr_hold (refreshes have piled up) repeats bus cycles too, and the memory gets its rest because a repeated cycle asks for nothing.
assign ddr_stall = ddr_wait;
`ifdef DDR3_WAITS
// Waits by cause and all bus cycles in the last 0.78 s: rows 2 to 6 ROM, WRAM read, write not taken, save RAM, bus cycles / 256.
reg [23:0] wt = 24'd0; reg [23:0] wc[0:4]; reg [15:0] wl[0:4]; integer wi;
wire [4:0] wh = {sysclkf_ce, {4{sysclkf_pre && snes_resetn}} & {w_bsram, w_wrwr, w_wram, w_rom}};
always @(posedge mclk) begin
    wt <= wt + 24'd1;
    for (wi = 0; wi < 5; wi = wi + 1) begin
        if (wt == 24'd0) begin wc[wi] <= 24'd0; wl[wi] <= wi == 4 ? wc[wi][23:8] : wc[wi][15:0]; end else if (wh[wi]) wc[wi] <= wc[wi] + 24'd1;
    end
end
`endif
`elsif DDR3_HYB
// The bus address changes after sysclkf_ce and holds for at least 6 mclk. If it asked for no new ROM word one mclk later,
// the next request is at least 5 mclk away: room for a DDR3 refresh.
reg [1:0] rom_cyc = 2'd3;
always @(posedge mclk) begin
    if (sysclkf_ce) rom_cyc <= 2'd0; else if (rom_cyc != 2'd3) rom_cyc <= rom_cyc + 2'd1;
    if (rom_cyc == 2'd1 && rom_req == rom_req_ack) rom_quiet <= ~rom_quiet;
end

// DDR3 has no fixed schedule: freeze the whole SNES core while a ROM/WRAM/BSRAM read is not yet answered.
// The condition is registered, so the core runs one extra mclk after a miss; the data is sampled later.
reg ddr_stall_r;
always @(posedge mclk) begin
    if (~resetn) ddr_stall_r <= 1'b0;
    else ddr_stall_r <= (rom_rd && (rom_req != rom_req_ack || ROM_ADDR[22:1] != rom_addr_sd[22:1] || !rom_word_valid))
`ifndef WRAM_SD
                     || (wram_rd && (wram_req != wram_req_ack || WRAM_ADDR[16:1] != wram_addr_sd[16:1] || !wram_word_valid))
                     || (wram_wr && wram_req != wram_req_ack)
`endif
                     || (bsram_rd && (bsram_req != bsram_req_ack || BSRAM_ADDR != bsram_addr_sd || !bsram_word_valid))
                     // a write that arrives while the previous DDR3 request is still open would be dropped
                     || (bsram_wr && bsram_req != bsram_req_ack);
end
`ifdef NO_STALL
assign ddr_stall = 1'b0;
`else
assign ddr_stall = ddr_stall_r;
`endif
`else
`ifdef STALL_TEST
// diagnostic: random freezes of the whole core on the stock design, to see whether freezing itself breaks the picture
reg [15:0] st_lfsr = 16'hACE1; reg [4:0] st_cnt = 5'd0; reg st_r = 1'b0;
always @(posedge mclk) begin
    st_lfsr <= {st_lfsr[14:0], st_lfsr[15] ^ st_lfsr[13] ^ st_lfsr[12] ^ st_lfsr[10]};
    if (st_cnt != 5'd0) begin st_cnt <= st_cnt - 5'd1; st_r <= 1'b1; end
    else begin st_r <= 1'b0; if (st_lfsr[5:0] == 6'd0) st_cnt <= 5'd8 + {2'b0, st_lfsr[8:7], 1'b0}; end
end
assign ddr_stall = st_r;
`else
assign ddr_stall = 1'b0;
`endif
`endif

`ifdef DDR3_HYB
// The Companion pushes ROM bytes at the SD rate and ignores dout_ready. A DDR3 write takes longer to
// acknowledge than an SDRAM write, so words go through a 256-word FIFO and are written to DDR3 as fast as
// it takes them. `loaded` waits until the FIFO is empty.
assign loader_do_ready = (ld_count < 9'd192);
`else
assign loader_do_ready = (rom_req == rom_req_ack);
`endif
assign loader_byte_accepted = loader_do_valid && loader_do_ready;

reg [7:0] loader_do_r;
reg       loading_r;

// Decode the 64-byte cartridge header into mapper, ROM/RAM sizes, and address masks.
smc_parser smc (
    .clk(mclk), .resetn(resetn & ~(loading & ~loading_r)),
    .rom_d(loader_do), .rom_strb(loader_byte_accepted),
    .rom_type(smc_rom_type),
    .rom_mask(smc_rom_mask), .rom_size(smc_rom_size),
    .ram_mask(smc_ram_mask), .ram_size(smc_ram_size),
`ifdef MISTLE
    .header_ok(header_ok),
`endif
    .header_finished(header_finished)
);

always @(posedge mclk, negedge resetn) begin
    if (~resetn) begin
        loader_addr <= 0;
        loading_r <= 0;
        loaded <= 0;

    end else begin
        loading_r <= loading;
        if (loader_byte_accepted && header_finished) begin
            loader_addr <= loader_addr + 23'd1;
            loader_do_r <= loader_do;
`ifdef DDR3_HYB
            if (loader_addr[0]) begin
                ld_fifo[ld_wp[7:0]] <= {loader_do, loader_do_r};
                ld_wp <= ld_wp + 9'd1;
            end
`endif
        end
        if (loading & ~loading_r) begin
            loader_addr <= 0;
            loaded <= 0;
`ifdef DDR3_HYB
            ld_wp <= 9'd0;
            ld_pend <= 1'b0;
`endif
        end
`ifdef DDR3_HYB
        if (~loading & loading_r) ld_pend <= 1'b1;
        if (ld_pend && ld_empty && rom_req == rom_req_ack) begin
            loaded <= 1;
            ld_pend <= 1'b0;
        end
`else
        if (~loading & loading_r)
            loaded <= 1;
`endif
    end
end

`ifndef VERILATOR

// Controller input
`ifdef CONTROLLER_SNES
controller_snes joy1_snes (
    .clk(mclk), .resetn(resetn), .buttons(joy1_btns),
    .joy_strb(joy1_strb), .joy_clk(joy1_clk), .joy_data(joy1_data)
);
controller_snes joy2_snes (
    .clk(mclk), .resetn(resetn), .buttons(joy2_btns),
    .joy_strb(joy2_strb), .joy_clk(joy2_clk), .joy_data(joy2_data)
);
`endif

`ifdef CONTROLLER_DS2
controller_ds2 joy1_ds2 (
    .clk(mclk), .snes_buttons(joy1_btns),
    .ds_clk(ds_clk), .ds_miso(ds_miso), .ds_mosi(ds_mosi), .ds_cs(ds_cs)
);
controller_ds2 joy2_ds2 (
   .clk(mclk), .snes_buttons(joy2_btns),
   .ds_clk(ds_clk2), .ds_miso(ds_miso2), .ds_mosi(ds_mosi2), .ds_cs(ds_cs2)
);
`endif

`ifdef CONTROLLER_USB_HID
wire [1:0] usb_oe, usb_dp_o, usb_dm_o;
wire [9:0] usb_rom_addr [0:1];
wire [3:0] usb_rom_data [0:1];
wire [11:0] usb_game_buttons [0:1];

genvar usb_port;
generate for (usb_port = 0; usb_port < 2; usb_port = usb_port + 1) begin : usb_hid_ports
    wire [1:0] typ;
    wire game_l, game_r, game_u, game_d;
    wire game_a, game_b, game_x, game_y, game_sel, game_sta;
    wire [3:0] game_extra;

    assign usb_dp[usb_port] = usb_oe[usb_port] ? usb_dp_o[usb_port] : 1'bz;
    assign usb_dn[usb_port] = usb_oe[usb_port] ? usb_dm_o[usb_port] : 1'bz;

    assign usb_pull_dp = 2'b00;
    assign usb_pull_dn = 2'b00;

    usb_hid_host #(
        .FULL_SPEED(1), .KEYBOARD_SUPPORT(0), .MOUSE_SUPPORT(0), .GAME_SUPPORT(1), .XINPUT_SWAP_AB_XY(1)
    ) usb_host (
        .clk(uclk), .reset(~uclk_resetn), .cs(1'b1),
        .usb_dp_i(usb_dp[usb_port]), .usb_dm_i(usb_dn[usb_port]),
        .usb_dp_o(usb_dp_o[usb_port]), .usb_dm_o(usb_dm_o[usb_port]),
        .usb_oe(usb_oe[usb_port]), .typ(typ),
        .game_l(game_l), .game_r(game_r), .game_u(game_u), .game_d(game_d),
        .game_a(game_a), .game_b(game_b), .game_x(game_x), .game_y(game_y),
        .game_sel(game_sel), .game_sta(game_sta), .game_extra(game_extra),
        .rom_addr(usb_rom_addr[usb_port]), .rom_dout(usb_rom_data[usb_port])
    );

    // SNES order: R L X A Right Left Down Up Start Select Y B.
    // Either shoulder or trigger activates the corresponding SNES shoulder.
    assign usb_game_buttons[usb_port] = typ == 2'd3 ?
        {game_extra[1] | game_extra[0], game_extra[3] | game_extra[2],
         game_x, game_a, game_r, game_l, game_d, game_u,
         game_sta, game_sel, game_y, game_b} : 12'b0;

end endgenerate

usb_hid_host_dual_rom #(
`ifdef LATTICE
    .MEMORY_FILE("../usb_hid_host/rom/usb_hid_host_rom.mem")
`else
    .MEMORY_FILE("src/usb_hid_host/rom/usb_hid_host_rom.mem")
`endif
) usb_rom (
    .clk(uclk),
    .addra(usb_rom_addr[0]), .douta(usb_rom_data[0]), .ena(1'b1),
    .addrb(usb_rom_addr[1]), .doutb(usb_rom_data[1]), .enb(1'b1)
);

`ifdef LATTICE
// Swap controllers for IcePi (better physical access to 2nd USB port)
assign joy1_btns = usb_game_buttons[1];
assign joy2_btns = usb_game_buttons[0];
`else
assign joy1_btns = usb_game_buttons[0];
assign joy2_btns = usb_game_buttons[1];
`endif
`endif

// -------------------------------------------------------------------------------
// ------------------------------ MiSTle integration -----------------------------
// -------------------------------------------------------------------------------

wire [14:0] overlay_color;
wire [7:0] overlay_x;
wire [7:0] overlay_y;

`ifdef MISTLE
wire        overlay_c;
wire [14:0] overlay_color_c;

`ifdef RETROCADE_DEBUG
// Bring-up status boxes in the top left corner of the picture (green = 1, red = 0):
// 0 sdram_ready, 1 pll_snes_lock, 2 loading seen, 3 header_finished seen, 4 loaded, 5 snes_resetn
// Row 2 (loader handshake): 0 sd_busy seen, 1 sd_outen seen, 2 sd_done seen, 3 parser byte seen,
// 4 loader state bit 0 (live), 5 loader state bit 1 (live)
wire [7:0] dbg_comp;
reg dbg_loading_seen = 1'b0, dbg_header_seen = 1'b0;
reg dbg_busy_seen = 1'b0, dbg_outen_seen = 1'b0, dbg_done_seen = 1'b0, dbg_byte_seen = 1'b0;
always @(posedge mclk) begin
    if (loading) dbg_loading_seen <= 1'b1;
    if (header_finished) dbg_header_seen <= 1'b1;
    if (dbg_comp[1]) dbg_busy_seen <= 1'b1;
    if (dbg_comp[2]) dbg_outen_seen <= 1'b1;
    if (dbg_comp[3]) dbg_done_seen <= 1'b1;
    if (loader_byte_accepted) dbg_byte_seen <= 1'b1;
end
wire [5:0] dbg_bits  = {snes_resetn, loaded, dbg_header_seen, dbg_loading_seen, pll_snes_lock, sdram_ready};
`ifdef DDR3_HYB
// Row 2 (DDR3 hybrid): 0-2 stress test page, 3 DDR3 self test finished, 4 ROM read after load seen,
// 5 DDR3 OK (self test passed, no live error since)
reg dbg_stall_seen = 1'b0, dbg_rw_seen = 1'b0, dbg_rr_seen = 1'b0, dbg_stuck = 1'b0, dbg_many = 1'b0;
reg [15:0] dbg_stallcnt = 16'd0;
reg [6:0]  dbg_rrcnt = 7'd0;
reg rom_req_q = 1'b0;
always @(posedge mclk) begin
    rom_req_q <= rom_req;
    if (ddr_stall) dbg_stall_seen <= 1'b1;
    dbg_stallcnt <= ddr_stall ? ((&dbg_stallcnt) ? dbg_stallcnt : dbg_stallcnt + 16'd1) : 16'd0;
    if (&dbg_stallcnt) dbg_stuck <= 1'b1;
    if (rom_req != rom_req_q && rom_we) dbg_rw_seen <= 1'b1;
    if (rom_req != rom_req_q && !rom_we) begin
        dbg_rr_seen <= 1'b1;
        if (!dbg_rrcnt[6]) dbg_rrcnt <= dbg_rrcnt + 7'd1; else dbg_many <= 1'b1;
    end
end
wire [5:0] dbg_bits2 = {ddr_ok | ddr_page[3], dbg_rr_seen, ddr_done, ddr_page[2:0]};
`else
wire [5:0] dbg_bits2 = {dbg_comp[5:4], dbg_byte_seen, dbg_done_seen, dbg_outen_seen, dbg_busy_seen};
`endif
wire [7:0] dbg_xo = overlay_x - 8'd4;
wire [2:0] dbg_idx = (dbg_xo >= 8'd144) ? 3'd7 : 3'(dbg_xo / 8'd24);
wire dbg_col_ok = overlay_x >= 8'd4 && (dbg_xo % 8'd24) < 8'd20 && dbg_idx < 3'd6;
wire dbg_row1 = overlay_y >= 8'd4  && overlay_y < 8'd20 && dbg_col_ok;
wire dbg_row2 = overlay_y >= 8'd24 && overlay_y < 8'd40 && dbg_col_ok;
`ifdef DDR3_HYB
// Rows 3-10: 16 bits each from the DDR3 wrapper (see dbg_rows in sdram_snes_ddr3.v); row 10 is the most recent ROM
// word address, except in the stress test
reg [15:0] dbg_wd  = 16'd0;
always @(posedge mclk) if (loaded && rom_req != rom_req_q && !rom_we) dbg_wd <= rom_addr_sd[16:1];
wire [7:0] dbg_x3 = overlay_x - 8'd4;
wire [7:0] dbg_y3 = overlay_y - 8'd44;
wire [3:0] dbg_i3 = dbg_x3 / 8'd12;
wire [3:0] dbg_n3 = dbg_y3 / 8'd20;
wire dbg_row3 = overlay_y >= 8'd44 && overlay_x >= 8'd4 && dbg_x3 < 8'd192 && (dbg_x3 % 8'd12) < 8'd10
                && dbg_n3 < 4'd8 && (dbg_y3 % 8'd20) < 8'd16;
`ifdef DDR3_STRESS
wire [127:0] dbg_all = ddr_rows;
`elsif DDR3_ROMPAR
// Every ROM word the CPU or DMA takes from 000000-03FFFF and 080000-0BFFFF against the parity of the word that was loaded there.
// Row 1: wrong words, late ones; 2, 3: address of the first wrong one; 4: what was read; 5: the same word when the bus asks for it again; 6, 7: words
// checked / 65536 and the DDR3 row with the longest ROM wait; 8: address bits 15:0 of the last wrong one.
reg [7:0] lt_cpu = 8'd0;
reg rpa [0:131071] /* synthesis syn_ramstyle="block_ram" */;
reg rpb [0:131071] /* synthesis syn_ramstyle="block_ram" */;
reg qa, qb, fst = 0;
wire ld_go = rom_req == rom_req_ack && !loaded && !ld_empty && ld_wait == 2'd0;
always @(posedge mclk) begin if (ld_go && ld_waddr[21:17] == 5'd0) rpa[ld_waddr[16:0]] <= ^ld_q; qa <= rpa[ROM_ADDR[17:1]]; end
always @(posedge mclk) begin if (ld_go && ld_waddr[21:17] == 5'd2) rpb[ld_waddr[16:0]] <= ^ld_q; qb <= rpb[ROM_ADDR[17:1]]; end
reg [7:0] rbad = 0; reg [23:0] rf_a = 0; reg [15:0] rf_d = 0, rf_2 = 0, rf_l = 0; reg [31:0] rn = 0;
wire in_a = ROM_ADDR[22:18] == 5'd0, in_b = ROM_ADDR[22:18] == 5'd2;
wire take = sysclkf_ce && rom_rd && !BSRAM_OE_N && (in_a || in_b);
always @(posedge mclk) begin
    if (!snes_resetn) begin rbad <= 0; fst <= 0; rn <= 0; rf_2 <= 0; end
    else if (take) begin
        rn <= rn + 32'd1;
        if (fst && ROM_ADDR[22:1] == rf_a[22:1]) rf_2 <= rom_word;
        if ((in_a ? qa : qb) != ^rom_word) begin
            if (!(&rbad)) rbad <= rbad + 8'd1;
            rf_l <= ROM_ADDR[15:0];
            if (!fst) begin fst <= 1'b1; rf_a <= ROM_ADDR[23:0]; rf_d <= rom_word; end
        end
    end
end
wire [127:0] dbg_all = {rbad, lt_cpu, 8'd0, rf_a, rf_d, rf_2, rn[31:16], ddr_rows[47:32], rf_l};
always @(posedge mclk) if (!snes_resetn) lt_cpu <= 8'd0; else if (sysclkf_ce && rom_rd && !BSRAM_OE_N && (rom_req != rom_req_ack || ROM_ADDR[22:1] != rom_addr_sd[22:1]) && !(&lt_cpu)) lt_cpu <= lt_cpu + 8'd1;
`elsif DDR3_BUS
// The last 256 ROM and WRAM cycles of the CPU bus up to 60 cycles after the first read of ROM ..9EA9 behind an NMI (Donkey Kong Country), or 8 after a BRK.
// Pages of 0.8 s: row 1 = event number, 80xx when frozen; rows 2 to 4 and 5 to 7 = two events: {kind (0 ROM read, 1 WRAM read, 2 WRAM write), address
// bits 23:16}, address, {data, 0}.
reg [39:0] er [0:255] /* synthesis syn_ramstyle="block_ram" */;
reg [7:0] ew = 0, left = 0;
reg nmi = 0, trg = 0, stp = 0;
wire e_rom = rom_rd && !BSRAM_OE_N, e_wr = wram_rd && !WRAM_OE_N, e_ww = wram_wr && !WRAM_CE_N;
wire ev = snes_resetn && sysclkf_ce && !stp && (e_rom || e_wr || e_ww);
always @(posedge mclk) begin
    if (ev) er[ew] <= e_rom ? {8'd0, ROM_ADDR[23:0], ROM_Q[7:0]} : {e_ww ? 8'd2 : 8'd1, 7'd0, WRAM_ADDR[16:0], e_ww ? WRAM_D : WRAM_Q};
    if (!snes_resetn) begin ew <= 0; left <= 0; nmi <= 0; trg <= 0; stp <= 0; end
    else if (ev) begin
        ew <= ew + 8'd1;
        if (e_rom && ROM_ADDR[15:0] == 16'hFFEA) nmi <= 1'b1;
        if (!trg && e_rom && nmi && ROM_ADDR[15:0] == 16'h9EA9) begin trg <= 1'b1; left <= 8'd60; end
        else if (e_rom && ROM_ADDR[15:0] == 16'hFFE6 && !(trg && left < 8'd8)) begin trg <= 1'b1; left <= 8'd8; end
        else if (trg) begin left <= left - 8'd1; if (left == 8'd1) stp <= 1'b1; end
    end
end
reg [23:0] pt = 0;
reg [7:0] en = 0;
reg [39:0] eq;
reg [127:0] pg_r = 0;
always @(posedge mclk) begin
    pt <= pt + 24'd1;
    eq <= er[ew + en + {7'd0, pt[3]}];
    if (pt[23:4] == 20'd0 && pt[2:0] == 3'd7) pg_r <= pt[3] ? {pg_r[127:64], eq[39:8], eq[7:0], 24'd0} : {stp, 7'd0, en, eq[39:8], eq[7:0], 72'd0};
    if (&pt) en <= en + 8'd2;
end
wire [127:0] dbg_all = pg_r;
`elsif DDR3_DUMP
// Pages of 14 bytes, 0.8 s each: row 1 = {source, word offset}, rows 2 to 8 = the words, low byte first in memory. Source 0: the CPU's last 256
// jump targets (address bits 15:0; DEAD = end, frozen when the CPU enters ROM line 0AB0Fx although the sound CPU has left its boot ROM);
// 1: ROM 0AA800-0AB7FF as loaded; 2: the first 2 KiB of audio RAM as written.
wire [80:0] SMP_DBG;
reg [15:0] jr [0:255]  /* synthesis syn_ramstyle="block_ram" */;
reg [15:0] rm [0:2047] /* synthesis syn_ramstyle="block_ram" */;
reg [7:0] al [0:1023]  /* synthesis syn_ramstyle="block_ram" */;
reg [7:0] ah [0:1023]  /* synthesis syn_ramstyle="block_ram" */;
reg [14:0] s_out = 0;
reg [7:0] jw = 0;
reg [15:0] la = 0, j0 = 0, j1 = 0, j2 = 0, j3 = 0;
reg [1:0] frz = 0;
wire cpu_rd = sysclkf_ce && rom_rd && !BSRAM_OE_N;
wire jnew = cpu_rd && ROM_ADDR[15:0] != la && ROM_ADDR[15:0] != la + 16'd1 && ROM_ADDR[15:0] != j0 && ROM_ADDR[15:0] != j1 && ROM_ADDR[15:0] != j2 && ROM_ADDR[15:0] != j3;
wire jwe = snes_resetn && ((jnew && frz == 2'd0) || frz == 2'd1);
always @(posedge mclk) begin
    if (jwe) jr[jw] <= frz == 2'd1 ? 16'hDEAD : ROM_ADDR[15:0];
    if (!snes_resetn) begin s_out <= 0; frz <= 0; jw <= 0; end
    else begin
        if (SMP_DBG[16]) s_out <= SMP_DBG[15:0] >= 16'hFFC0 ? 15'd0 : s_out[14] ? s_out : s_out + 15'd1;
        if (cpu_rd) la <= ROM_ADDR[15:0];
        if (jnew) begin j0 <= ROM_ADDR[15:0]; j1 <= j0; j2 <= j1; j3 <= j2; end
        if (jwe) jw <= jw + 8'd1;
        if (frz == 2'd1) frz <= 2'd2;
        else if (frz == 2'd0 && cpu_rd && s_out[14] && ROM_ADDR[22:4] == 19'h0AB0F) frz <= 2'd1;
    end
end
always @(posedge mclk) if (rom_req == rom_req_ack && !loaded && !ld_empty && ld_wait == 2'd0 && ld_waddr >= 22'h055400 && ld_waddr < 22'h055C00) rm[{~ld_waddr[10], ld_waddr[9:0]}] <= ld_q;
always @(posedge mclk) if (SMP_CE && ~ARAM_CE_N && ~ARAM_WE_N && ARAM_ADDR[15:11] == 5'd0 && !ARAM_ADDR[0]) al[ARAM_ADDR[10:1]] <= ARAM_D;
always @(posedge mclk) if (SMP_CE && ~ARAM_CE_N && ~ARAM_WE_N && ARAM_ADDR[15:11] == 5'd0 &&  ARAM_ADDR[0]) ah[ARAM_ADDR[10:1]] <= ARAM_D;
reg [23:0] pt = 0;
reg [1:0] src = 0;
reg [11:0] ofs = 0;
reg [15:0] jq, rq, aq;
reg [127:0] pg_r = 0;
wire [11:0] ra = ofs + {9'd0, pt[5:3]};
always @(posedge mclk) jq <= jr[ra[7:0]];
always @(posedge mclk) rq <= rm[ra[10:0]];
always @(posedge mclk) aq <= {al[ra[9:0]], ah[ra[9:0]]};
always @(posedge mclk) begin
    pt <= pt + 24'd1;
    if (pt[23:6] == 18'd0 && pt[2:0] == 3'd7) pg_r <= pt[5:3] == 3'd7 ? {2'd0, src, ofs, pg_r[111:0]} : {pg_r[127:112], pg_r[95:0], src == 2'd0 ? jq : src == 2'd1 ? {rq[7:0], rq[15:8]} : aq};
    if (&pt) begin
        ofs <= ofs + 12'd7;
        if (ofs + 12'd7 >= (src == 2'd0 ? 12'd256 : src == 2'd1 ? 12'd2048 : 12'd1024)) begin ofs <= 12'd0; src <= src == 2'd2 ? 2'd0 : src + 2'd1; end
    end
end
wire [127:0] dbg_all = pg_r;
`elsif DDR3_WAITS
wire [127:0] dbg_all = {ddr_rows[127:112], wl[0], wl[1], wl[2], wl[3], wl[4], ddr_rows[63:48], ddr_rows[31:16]};
`elsif DDR3_APU
// Sound CPU handshake. Row 1: entries into the boot ROM, returns to it after a program ran; 2, 3: ports 0..3 as written by the main CPU; 4, 5:
// as written by the sound CPU; 6, 7: checksum and number of the bytes of the first upload (the same on every run); 8: ports 0, 1 of the main
// CPU before their last change.
wire [80:0] SMP_DBG;
reg [14:0] s_out = 0;
reg [7:0] ipl_n = 0, ret_n = 0;
reg s_ipl = 0, up1 = 0;
reg [15:0] h = 0, hn = 0, pi = 0, pp = 0;
always @(posedge mclk) begin
    if (!snes_resetn) begin s_out <= 0; ipl_n <= 0; ret_n <= 0; s_ipl <= 0; up1 <= 0; h <= 0; hn <= 0; pi <= 0; pp <= 0; end
    else begin
        pi <= {SMP_DBG[24:17], SMP_DBG[32:25]};
        if (pi != {SMP_DBG[24:17], SMP_DBG[32:25]}) pp <= pi;
        if (SMP_DBG[16]) begin
            s_out <= SMP_DBG[15:0] >= 16'hFFC0 ? 15'd0 : s_out[14] ? s_out : s_out + 15'd1;
            if (s_out[14]) up1 <= 1'b1;
            if (s_out[14] && SMP_DBG[15:0] >= 16'hFFC0) ret_n <= ret_n + 8'd1;
            s_ipl <= SMP_DBG[15:0] == 16'hFFC0;
            if (SMP_DBG[15:0] == 16'hFFC0 && !s_ipl) ipl_n <= ipl_n + 8'd1;
        end
        if (SMP_CE && ~ARAM_CE_N && ~ARAM_WE_N && ARAM_ADDR >= 16'h0200 && !up1 && s_out < 15'd8) begin
            h <= {h[14:0], h[15]} + (ARAM_ADDR ^ {ARAM_D, ARAM_D}); hn <= hn + 16'd1;
        end
    end
end
wire [127:0] dbg_all = {ipl_n, ret_n, SMP_DBG[24:17], SMP_DBG[32:25], SMP_DBG[40:33], SMP_DBG[48:41], SMP_DBG[56:49], SMP_DBG[64:57], SMP_DBG[72:65], SMP_DBG[80:73], h, hn, pp};
`elsif DDR3_TRACE
wire [127:0] dbg_all = ddr_rows;
`elsif DDR3_ONLY
// Late data, counted where it is used: at the end of a CPU or DMA bus cycle, at the end of an audio RAM slot, and when a DMA
// write copies the byte it has read in the same cycle. The high bytes of rows 6 to 8, low bytes: longest wait in fclk cycles.
reg [7:0] lt_cpu = 8'd0, lt_dma = 8'd0;
reg vwr_q = 1'b0;
wire vwr = ~VRAM1_WE_N | ~VRAM2_WE_N;
wire rom_late  = rom_rd && !BSRAM_OE_N && (rom_req != rom_req_ack || ROM_ADDR[22:1] != rom_addr_sd[22:1]);
wire wram_late = (wram_rd || wram_wr) && !WRAM_OE_N && (wram_req != wram_req_ack && !wram_we || WRAM_ADDR[16:1] != wram_addr_sd[16:1]);
always @(posedge mclk) begin
    vwr_q <= vwr;
    if (!snes_resetn) begin lt_cpu <= 8'd0; lt_dma <= 8'd0; end
    else begin
        if (sysclkf_ce && snes_enable && (rom_late || wram_late) && !(&lt_cpu)) lt_cpu <= lt_cpu + 8'd1;
        if (((vwr && vwr_q && !sysclkf_ce && (rom_late || wram_late)) || (wram_wr_go && !wram_wr_r && rom_late)) && !(&lt_dma)) lt_dma <= lt_dma + 8'd1;
    end
end
`ifdef DDR3_CRASH
// Every byte of WRAM against a copy of its parity (build without CHIP_DSPn), and the CPU's last jumps, frozen when it enters the ROM line
// 0AB0Fx (Donkey Kong Country: wait for the sound CPU's boot ROM) although the sound CPU has left its boot ROM.
// Row 1: reads of the reset vector, wrong WRAM reads; 2: first wrong address / 2; 3: {address bit 0, 7 bits of the cycles since the last write
// anywhere}, the wrong byte; 4 to 8: last jumps, newest first (address bits 15:0); second page of LEDs: frozen.
wire [80:0] SMP_DBG;
reg pwd [0:131071] /* synthesis syn_ramstyle="block_ram" */;
reg pwv [0:131071] /* synthesis syn_ramstyle="block_ram" */;
reg pwd_q, pwv_q;
always @(posedge mclk) begin if (sysclkf_ce && wram_wr) pwd[WRAM_ADDR] <= ^WRAM_D; pwd_q <= pwd[WRAM_ADDR]; end
always @(posedge mclk) begin if (sysclkf_ce && wram_wr) pwv[WRAM_ADDR] <= 1'b1; pwv_q <= pwv[WRAM_ADDR]; end
reg [7:0] pb_w = 0, n_rst = 0, pd_w = 0, pt_w = 0;
reg [6:0] lw = 0;
reg [15:0] pf_w = 0, la = 0;
reg [79:0] jmp = 0;
reg [14:0] s_out = 0;
reg frz = 0;
always @(posedge mclk) begin
    if (!snes_resetn) begin pb_w <= 0; n_rst <= 0; s_out <= 0; frz <= 0; lw <= 0; end
    else begin
        if (SMP_DBG[16]) s_out <= SMP_DBG[15:0] >= 16'hFFC0 ? 15'd0 : s_out[14] ? s_out : s_out + 15'd1;
        if (sysclkf_ce) lw <= (wram_wr && !WRAM_OE_N) ? 7'd0 : (&lw) ? lw : lw + 7'd1;
        if (sysclkf_ce && wram_rd && !WRAM_OE_N && pwv_q && pwd_q != ^WRAM_Q) begin
            if (pb_w == 0) begin pf_w <= WRAM_ADDR[16:1]; pd_w <= WRAM_Q; pt_w <= {WRAM_ADDR[0], lw}; end
            if (!(&pb_w)) pb_w <= pb_w + 8'd1;
        end
        if (sysclkf_ce && rom_rd && !BSRAM_OE_N) begin
            la <= ROM_ADDR[15:0];
            if (ROM_ADDR[15:0] == 16'hFFFC && !(&n_rst)) n_rst <= n_rst + 8'd1;
            if (!frz && ROM_ADDR[15:0] != la && ROM_ADDR[15:0] != la + 16'd1) jmp <= {jmp[63:0], ROM_ADDR[15:0]};
            if (s_out[14] && ROM_ADDR[22:4] == 19'h0AB0F) frz <= 1'b1;
        end
    end
end
wire [127:0] dbg_all = {n_rst, pb_w, pf_w, pt_w, pd_w, jmp[15:0], jmp[31:16], jmp[47:32], jmp[63:48], jmp[79:64]};
`else
`ifdef DDR3_PARITY
// Every byte of ARAM and VRAM and WRAM against a copy of its parity, with a "written" bit, in block RAM (build without CHIP_DSPn). Row 1: how
// often the sound CPU entered its boot ROM, late ARAM slots; 2: first wrong ARAM address; 3: wrong ARAM reads, the first wrong byte; 4: first
// wrong VRAM address (bit 15: high byte chip); 5: wrong VRAM and WRAM reads; 6: first wrong WRAM address / 2; 7, 8: lowest and highest address
// of the sound CPU in the last 0.2 s.
wire [80:0] SMP_DBG;
reg [1:0] pa [0:65535]  /* synthesis syn_ramstyle="block_ram" */;
reg [1:0] pv1 [0:32767] /* synthesis syn_ramstyle="block_ram" */;
reg [1:0] pv2 [0:32767] /* synthesis syn_ramstyle="block_ram" */;
reg [1:0] pa_q, pv1_q, pv2_q;
always @(posedge mclk) begin if (SMP_CE && aram_wr) pa[ARAM_ADDR] <= {1'b1, ^ARAM_D}; pa_q <= pa[ARAM_ADDR]; end
always @(posedge mclk) begin if (!VRAM1_WE_N) pv1[VRAM1_ADDR[14:0]] <= {1'b1, ^VRAM1_D}; pv1_q <= pv1[VRAM1_ADDR[14:0]]; end
always @(posedge mclk) begin if (!VRAM2_WE_N) pv2[VRAM2_ADDR[14:0]] <= {1'b1, ^VRAM2_D}; pv2_q <= pv2[VRAM2_ADDR[14:0]]; end
wire [1:0] pw_q = 2'b00;
reg [7:0] pb_a = 0, pb_v = 0, pb_w = 0, pd_a = 0, ipl_n = 0;
reg [15:0] pf_a = 0, pf_v = 0, pf_w = 0, s_lo = 0, s_hi = 0, r_lo = 0, r_hi = 0;
reg [21:0] s_t = 0;
reg s_ipl = 0;
// VRAM: judged in the last cycle before the address changes
reg [14:0] v1a = 0, v2a = 0;
reg [3:0] v1n = 0, v2n = 0;
reg v1x = 0, v2x = 0, vix = 0, voe = 0;
wire v1e = VRAM1_ADDR[14:0] != v1a || !VRAM1_WE_N, v2e = VRAM2_ADDR[14:0] != v2a || !VRAM2_WE_N;
wire v1b = v1e && v1x && !voe && (vix ? v1n >= 4'd9 : v1n >= 4'd3), v2b = v2e && v2x && !voe && (vix ? v2n >= 4'd9 : v2n >= 4'd3);
always @(posedge mclk) begin
    v1a <= VRAM1_ADDR[14:0]; v2a <= VRAM2_ADDR[14:0]; vix <= VRAM_IDLE; voe <= VRAM_OE_N;
    v1n <= v1e ? 4'd0 : (&v1n) ? v1n : v1n + 4'd1;
    v2n <= v2e ? 4'd0 : (&v2n) ? v2n : v2n + 4'd1;
    v1x <= pv1_q[1] && pv1_q[0] != ^VRAM1_Q;
    v2x <= pv2_q[1] && pv2_q[0] != ^VRAM2_Q;
    if (!snes_resetn) begin pb_a <= 0; pb_v <= 0; pb_w <= 0; ipl_n <= 0; s_ipl <= 0; s_t <= 0; s_lo <= 16'hFFFF; s_hi <= 0; v1n <= 0; v2n <= 0; end
    else begin
        if (SMP_CE && aram_rd && pa_q[1] && pa_q[0] != ^ARAM_Q) begin
            if (pb_a == 0) begin pf_a <= ARAM_ADDR; pd_a <= ARAM_Q; end
            if (!(&pb_a)) pb_a <= pb_a + 8'd1;
        end
        if (v1b || v2b) begin
            if (pb_v == 0) pf_v <= v1b ? {1'b0, v1a} : {1'b1, v2a};
            if (!(&pb_v)) pb_v <= pb_v + 8'd1;
        end
        if (sysclkf_ce && wram_rd && !WRAM_OE_N && pw_q[1] && pw_q[0] != ^WRAM_Q) begin
            if (pb_w == 0) pf_w <= WRAM_ADDR[16:1];
            if (!(&pb_w)) pb_w <= pb_w + 8'd1;
        end
        s_t <= s_t + 22'd1;
        if (s_t == 0) begin r_lo <= s_lo; r_hi <= s_hi; s_lo <= 16'hFFFF; s_hi <= 0; end
        else if (SMP_DBG[16]) begin
            if (SMP_DBG[15:0] < s_lo) s_lo <= SMP_DBG[15:0];
            if (SMP_DBG[15:0] > s_hi) s_hi <= SMP_DBG[15:0];
        end
        if (SMP_DBG[16]) begin s_ipl <= SMP_DBG[15:0] == 16'hFFC0; if (SMP_DBG[15:0] == 16'hFFC0 && !s_ipl) ipl_n <= ipl_n + 8'd1; end
    end
end
wire [127:0] dbg_all = {ipl_n, ddr_rows[15:8], pf_a, pb_a, pd_a, pf_v, pb_v, pb_w, pf_w, r_lo, r_hi};
`else
`ifdef DDR3_SHADOW
// Copies in block RAM, with a "written" bit, of the save RAM (2 KiB) and of every 16th byte of WRAM and ARAM. Every read is compared
// at the edge where it is used. Row 2: first wrong address (bit 15: ARAM, else the upper bits of a WRAM address), or of the save RAM if
// bit 14 is set; row 3: expected and read byte; row 4: wrong WRAM and ARAM reads; row 5: wrong and all save RAM reads; row 7: ROM
// address of the CPU, row 6 high byte: its bank.
reg [8:0] shw [0:8191] /* synthesis syn_ramstyle="block_ram" */;
reg [8:0] sha [0:4095] /* synthesis syn_ramstyle="block_ram" */;
reg [8:0] shb [0:2047] /* synthesis syn_ramstyle="block_ram" */;
reg [8:0] shw_q, sha_q, shb_q;
wire shw_in = WRAM_ADDR[3:0] == 4'd6, sha_in = ARAM_ADDR[3:0] == 4'd3;
always @(posedge mclk) begin
    if (sysclkf_ce && wram_wr && shw_in) shw[WRAM_ADDR[16:4]] <= {1'b1, WRAM_D};
    shw_q <= shw[WRAM_ADDR[16:4]];
end
always @(posedge mclk) begin
    if (SMP_CE && aram_wr && sha_in) sha[ARAM_ADDR[15:4]] <= {1'b1, ARAM_D};
    sha_q <= sha[ARAM_ADDR[15:4]];
end
always @(posedge mclk) begin
    if (sysclkf_ce && bsram_wr) shb[BSRAM_ADDR[10:0]] <= {1'b1, BSRAM_D};
    shb_q <= shb[BSRAM_ADDR[10:0]];
end
reg [7:0] bad_w = 8'd0, bad_a = 8'd0, bad_b = 8'd0, all_b = 8'd0;
reg [31:0] fst = 32'd0;
reg [23:0] cpu_a = 24'd0;
wire none = bad_w == 8'd0 && bad_a == 8'd0 && bad_b == 8'd0;
always @(posedge mclk) begin
    if (sysclkf_ce && rom_rd && !BSRAM_OE_N) cpu_a <= ROM_ADDR;
    if (!snes_resetn) begin bad_w <= 8'd0; bad_a <= 8'd0; bad_b <= 8'd0; all_b <= 8'd0; end
    else begin
        if (sysclkf_ce && wram_rd && !WRAM_OE_N && shw_in && shw_q[8] && shw_q[7:0] != WRAM_Q) begin
            if (none) fst <= {3'd0, WRAM_ADDR[16:4], shw_q[7:0], WRAM_Q};
            if (!(&bad_w)) bad_w <= bad_w + 8'd1;
        end
        if (SMP_CE && aram_rd && sha_in && sha_q[8] && sha_q[7:0] != ARAM_Q) begin
            if (none) fst <= {4'h8, ARAM_ADDR[15:4], sha_q[7:0], ARAM_Q};
            if (!(&bad_a)) bad_a <= bad_a + 8'd1;
        end
        if (sysclkf_ce && bsram_rd && !BSRAM_OE_N) begin
            if (!(&all_b)) all_b <= all_b + 8'd1;
            if (shb_q[8] && shb_q[7:0] != BSRAM_Q) begin
                if (none) fst <= {5'b01000, BSRAM_ADDR[10:0], shb_q[7:0], BSRAM_Q};
                if (!(&bad_b)) bad_b <= bad_b + 8'd1;
            end
        end
    end
end
`ifdef DDR3_LOOP
// Instead: the 16 bytes of ROM around the last address the CPU read in the most recent second or so, i.e. the loop it is stuck in
reg [127:0] code = 128'd0;
reg [23:4] pg = 20'd0;
always @(posedge mclk) if (sysclkf_ce && rom_rd && !BSRAM_OE_N) begin
    pg <= ROM_ADDR[23:4];
    if (pg != ROM_ADDR[23:4]) code <= 128'd0;
    else code[{~ROM_ADDR[3:1], 4'd0} +: 16] <= {rom_word[7:0], rom_word[15:8]};
end
wire [127:0] dbg_all = code;
`else
wire [127:0] dbg_all = {ddr_rows[127:112], fst, bad_w, bad_a, bad_b, all_b, cpu_a[23:16], lt_cpu, cpu_a[15:0], ddr_rows[15:0]};
`endif
`else
`ifdef DDR3_ROMCHK
wire [127:0] dbg_all = {ddr_rows[127:112], sum_w, sum_r[0], sum_r[1], ddr_rows[63:48], lt_cpu, ddr_rows[39:32], lt_dma, ddr_rows[23:0]};
`else
wire [127:0] dbg_all = {ddr_rows[127:80], wait_n, ddr_rows[63:48], lt_cpu, ddr_rows[39:32], lt_dma, ddr_rows[23:0]};
`endif
`endif
`endif
`endif
`else
`ifdef ROM_SUM
// At the edge where the CPU or DMA samples ROM data: how often the data was not there yet, and how often the address on the
// bus was not even the one last requested.
reg [7:0] late_n = 8'd0, wrong_n = 8'd0;
always @(posedge mclk) begin
    if (!loaded) begin late_n <= 8'd0; wrong_n <= 8'd0; end
    else if (sysclkf_ce && rom_rd && !BSRAM_OE_N && snes_resetn) begin      // BSRAM_OE_N is the plain CPU/DMA read strobe
        if (rom_req != ddr_rom_ack && late_n != 8'hFF) late_n <= late_n + 8'd1;
        if (ROM_ADDR[22:1] != rom_addr_sd[22:1] && wrong_n != 8'hFF) wrong_n <= wrong_n + 8'd1;
    end
end
wire [127:0] dbg_all = {ddr_rows[127:16], late_n, wrong_n};
`else
wire [127:0] dbg_all = {ddr_rows[127:16], dbg_wd};
`endif
`endif
reg [6:0] dbg_sel = 7'd0;
always @(posedge hclk) dbg_sel <= ~{dbg_n3[2:0], dbg_i3};
wire dbg_val3 = dbg_all[dbg_sel];
`else
wire dbg_row3 = 1'b0;
wire dbg_val3 = 1'b0;
`endif
wire dbg_in_box = dbg_row1 | dbg_row2 | dbg_row3;
// Two pixel clocks of pipeline (half an overlay pixel) keep the position arithmetic out of the 74.25 MHz video path.
reg dbg_in_p = 1'b0, dbg_r3_p = 1'b0, dbg_v12_p = 1'b0, dbg_in_q = 1'b0, dbg_v_q = 1'b0;
always @(posedge hclk) begin
    dbg_in_p  <= dbg_in_box;
    dbg_r3_p  <= dbg_row3;
    dbg_v12_p <= dbg_row1 ? dbg_bits[dbg_idx] : dbg_bits2[dbg_idx];
    dbg_in_q  <= dbg_in_p;
    dbg_v_q   <= dbg_r3_p ? dbg_val3 : dbg_v12_p;
end
assign overlay       = overlay_c | dbg_in_q;
assign overlay_color = dbg_in_q ? (dbg_v_q ? 15'h03E0 : 15'h7C00) : overlay_color_c;
`else
assign overlay       = overlay_c;
assign overlay_color = overlay_color_c;
`endif

companion companion
   (
    .clk(mclk), .resetn(resetn),

    // sd card interface
    .sd_clk(sdclk), .sd_cmd(sdcmd), .sd_dat(sddat),

    // Companion SPI interface
    .mcu_din(mcu_din),
    .mcu_dout(mcu_dout),
    .mcu_clk(mcu_clk),
    .mcu_ss(mcu_ss),
    .mcu_intn(mcu_intn),
    .mcu_spare(mcu_spare),

`ifdef MCU_ALT
    // Alternate Companion SPI interface
    // e.g. for the bl616 on the tang nano 20k
    .mcu_alt_din(spi_dat),
    .mcu_alt_dout(spi_dir),
    .mcu_alt_clk(spi_sclk),
    .mcu_alt_ss(spi_csn),
    .mcu_alt_intn(spi_irqn),
`endif

    // integrate OSD into video data
    .osd_clk(hclk),
    .osd_enable(overlay_c),
    .osd_color(overlay_color_c),
    .osd_x(overlay_x),
    .osd_y(overlay_y),

    .buttons({s1,s0}),

    // values set via OSD/config file
    .system_reset(osd_reset),

    // wire up two joysticks/gamepads
    .joy1_btns(joy1_btns),
    .joy2_btns(joy2_btns),

    // rom loader interface
    .dout(loader_do), .dout_valid(loader_do_valid), .dout_ready(loader_do_ready),
    .loading(loading), .header_ok(header_ok)
`ifdef RETROCADE_DEBUG
    , .dbg(dbg_comp)
`endif
);
`else
assign osd_reset = 1'b0;
`endif //  `ifdef MISTLE

// -------------------------------------------------------------------------------

// output button presses to SNES
controller_adapter joy1_adapter (
    .clk(mclk), .snes_joy_strb(snes_joy_strb),
    .snes_buttons(joy1_snes_mapped), .snes_joy_clk(snes_joy1_clk), .snes_joy_di(snes_joy1_di[0])
);
controller_adapter joy2_adapter (
    .clk(mclk), .snes_joy_strb(snes_joy_strb),
    .snes_buttons(joy2_snes_mapped), .snes_joy_clk(snes_joy2_clk), .snes_joy_di(snes_joy2_di[0])
);

assign snes_joy1_di[1] = 0;  // P3
assign snes_joy2_di[1] = 0;  // P4

wire [14:0] rgb5 = {B_OUT[7:3], G_OUT[7:3], R_OUT[7:3]};

`ifdef LATTICE
wire       tmds_clk_n;
wire [2:0] tmds_d_n;
`endif

snes2hdmi #(.SNES_FREQ(SNES_FREQ), .PIXEL_FREQ(PIXEL_FREQ)) s2h (
    .clk(mclk), .resetn(resetn), .pixel_resetn(hclk_resetn), .snes_refresh(refresh),
    .pause_snes_for_frame_sync(pause_snes_for_frame_sync),
    .dotclk(dotclk), .hblank(~hblankn),.vblank(~vblankn),.rgb5(rgb5),
    .xs(x_out), .ys(y_out),
    .overlay(overlay), .overlay_x(overlay_x), .overlay_y(overlay_y),
    .overlay_color(overlay_color),
    .audio_l(audio_l), .audio_r(audio_r), .audio_ready(audio_ready),
    .clk_pixel(hclk),.clk_5x_pixel(hclk5),
    .tmds_clk_n(tmds_clk_n), .tmds_clk_p(tmds_clk_p),
    .tmds_d_n(tmds_d_n), .tmds_d_p(tmds_d_p)
);

`ifdef MCU_BL616

iosys_bl616 #(.CORE_ID(CORE_ID), .FREQ(SNES_FREQ)) iosys (
    .clk(mclk), .hclk(hclk), .resetn(iosys_resetn),
    .overlay(overlay), .overlay_x(overlay_x), .overlay_y(overlay_y),
    .overlay_color(overlay_color),
    .joy1(joy1_mapped), .joy2(joy2_mapped), .hid1(hid1), .hid2(hid2),
    .uart_tx(UART_TXD), .uart_rx(UART_RXD),
    .rom_loading(loading), .rom_do(loader_do), .rom_do_valid(loader_do_valid)
);

`else

`ifdef LATTICE
USRMCLK usrmclk (
    .USRMCLKI(flash_spi_clk),
    .USRMCLKTS(flash_spi_clk_ts)   // 0 = drive clock, this cannot be a constant!
) /* synthesis syn_noprune=1 */ ;
`endif

// IOSys for menu, rom loading...
`ifndef MISTLE
`ifdef MCU_SERV
iosys_serv
`else
iosys_picorv32
`endif
    #(.CORE_ID(CORE_ID), .FREQ(SNES_FREQ)) iosys (
    .clk(mclk), .hclk(hclk), .resetn(iosys_resetn),

    .overlay(overlay), .overlay_x(overlay_x), .overlay_y(overlay_y),
    .overlay_color(overlay_color),

    .joy1(joy1_mapped), .joy2(joy2_mapped),

    .rom_loading(loading), .rom_do(loader_do), .rom_do_valid(loader_do_valid), .rom_do_ready(loader_do_ready),

    .rv_valid(rv_valid), .rv_ready(rv_ready), .rv_addr(rv_addr),
    .rv_wdata(rv_wdata), .rv_wstrb(rv_wstrb), .rv_rdata(rv_rdata),

    .flash_spi_cs_n(flash_spi_cs_n), .flash_spi_miso(flash_spi_miso),
    .flash_spi_mosi(flash_spi_mosi), .flash_spi_clk(flash_spi_clk),
    .flash_spi_wp_n(flash_spi_wp_n), .flash_spi_hold_n(flash_spi_hold_n),

    .uart_tx(UART_TXD), .uart_rx(UART_RXD),

    .sd_clk(sd_clk), .sd_cmd(sd_cmd), .sd_dat0(sd_dat0), .sd_dat1(sd_dat1),
    .sd_dat2(sd_dat2), .sd_dat3(sd_dat3)
);

always @(posedge mclk) begin            // RV
    if (~resetn) begin
        rvst <= RV_IDLE_REQ0;
        rv_ready <= 0;
        rv_valid_r <= 0;
        rv_new_req <= 0;
        // Keep the toggle handshake idle across a warm reset.
        rv_req <= rv_sdram_req_ack;
`ifdef BSRAM_BRAM
        rv_bram_req <= rv_bram_req_ack;
`endif
    end else begin
        if (rv_new_req_t) rv_new_req <= 1;

        rv_ready <= 0;
        rv_valid_r <= rv_valid;

        case (rvst)
        RV_IDLE_REQ0: if (rv_new_req || rv_new_req_t) begin
            rv_new_req <= 0;
`ifdef BSRAM_BRAM
            if (rv_bsram_sel)
                rv_bram_req <= ~rv_bram_req;
            else
`endif
            rv_req <= ~rv_req;
            if (rv_write && rv_wstrb[1:0] == 2'b0) begin
                // shortcut for only writing the upper word
                rv_word <= 1;
                rv_ds <= rv_wstrb[3:2];
                rvst <= RV_WAIT1;
            end else begin
                rv_word <= 0;
                if (rv_write)
                    rv_ds <= rv_wstrb[1:0];
                else
                    rv_ds <= 2'b11;
                rvst <= RV_WAIT0_REQ1;
            end
        end

        RV_WAIT0_REQ1: begin
            if (rv_req_active == rv_req_ack) begin
                if (rv_write && rv_wstrb[3:2] == 2'b0) begin
                    // Only the lower halfword was written.
                    rv_ready <= 1;
                    rvst <= RV_IDLE_REQ0;
                end else begin
`ifdef BSRAM_BRAM
                    if (rv_bsram_sel)
                        rv_bram_req <= ~rv_bram_req;
                    else
`endif
                    rv_req <= ~rv_req;  // request upper halfword
                    rv_word <= 1;
                    rv_ds <= rv_write ? rv_wstrb[3:2] : 2'b11;
                    rvst <= rv_write ? RV_WAIT1 : RV_DATA0;
                end
            end
        end

        RV_DATA0: begin
            rv_dout0 <= rv_dout;
            rvst <= RV_WAIT1;
        end

        RV_WAIT1:
            if (rv_req_active == rv_req_ack) begin
                if (rv_write) begin
                    rv_ready <= 1;
                    rvst <= RV_IDLE_REQ0;
                end else
                    rvst <= RV_DATA1;
            end

        RV_DATA1: begin
            rv_ready <= 1;
            rvst <= RV_IDLE_REQ0;
        end

        default:;
        endcase
    end
end
`endif //  `ifndef MISTLE

`endif      // MCU_BL616

`else       // VERILATOR

`ifdef MISTLE
companion companion
   (
    .clk(mclk), .resetn(resetn),

    .sd_clk(sdclk), .sd_cmd(sdcmd), .sd_dat(sddat),

    .mcu_sdc_strobe(mcu_data_strobe),
    .mcu_data_start(mcu_data_start),
    .sdc_data_out(mcu_data_in),
    .mcu_data_out(mcu_data_out),
    .sdc_int(mcu_irq),
    .sdc_iack(mcu_iack),

    .dout(loader_do), .dout_valid(loader_do_valid), .dout_ready(loader_do_ready),
    .loading(loading),

    .header_ok(header_ok)
);
`else
// test loader with embedded rom
test_loader test_loader (
    .clk(mclk), .resetn(resetn),
    .dout(loader_do), .dout_valid(loader_do_valid), .dout_ready(loader_do_ready),
    .loading(loading), .fail()
);
`endif

// test audio sink: FIFO-like rate limiting to sound sample generation
reg [3:0] sample_counter = 0;

always @(posedge mclk) begin
    if (audio_ready)
        sample_counter <= 0;
    else
        sample_counter <= sample_counter == 15 ? 15 : sample_counter + 1;
end

// test video sync by turning on pause_snes_for_frame_sync periodically
reg test_halt_snes, test_sync_done;
reg [3:0] test_halt_cnt = 0;

assign pause_snes_for_frame_sync = test_halt_snes;

always @(posedge mclk) begin    // halt SNES during snes dram refresh on line 2
    if (~resetn) begin
        test_halt_cnt <= 0;
        test_halt_snes <= 0;
        test_sync_done <= 0;

    end else begin
        if (~test_sync_done) begin
            if (~test_halt_snes) begin
                if (y_out[7:0] == 2 && refresh) begin
                    test_halt_snes <= 1;
                    test_halt_cnt <= 4'd12;        // halt snes for 13 cycles
                end
            end else begin
                if (test_halt_cnt != 0) begin
                    test_halt_cnt <= test_halt_cnt - 4'd1;
                end else begin
                    test_halt_snes <= 0;
                    test_sync_done <= 1;
                end
            end
        end else if (y_out[7:0] == 8'd200)
            test_sync_done <= 0;
    end
end
`endif

`ifndef RETROCADE
`ifdef LED_N
assign led[0] = ~resetn;
assign led[1] = ~loaded;
`else
assign led[0] = resetn;
assign led[1] = loaded;
`endif
`endif

`ifdef VERILATOR
sdr_chip_model #(
    .DATA_WIDTH(SDRAM_DATA_WIDTH),
    .ROW_WIDTH(SDRAM_ROW_WIDTH)
) sdram_chip (
    .clk(O_sdram_clk), .dq(IO_sdram_dq), .addr(O_sdram_addr),
    .dqm(O_sdram_dqm), .ba(O_sdram_ba), .cs_n(O_sdram_cs_n),
    .ras_n(O_sdram_ras_n), .cas_n(O_sdram_cas_n), .we_n(O_sdram_wen_n)
);
`endif

endmodule
