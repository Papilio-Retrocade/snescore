// Hybrid memory for the SNES core on the Papilio Retrocade.
//   DDR3 (Tang Primer 20K module): cartridge ROM (loader writes + CPU reads), WRAM, BSRAM, RV port.
//   SDRAM (carrier W9825G6KH): ARAM and VRAM, unchanged sdram_snes with its fixed 3-channel frame.
// Same logic-side port list as sdram_snes, so snestang_top.v only gains the DDR3 pins.
//
// DDR3 side: one 16-bit access at a time (nand2mario ddr3_controller), round robin over the four
// channels, byte enables through DM. The controller does not refresh by itself; this wrapper issues
// a refresh every 7 us. Requests use the toggle protocol of sdram_snes; here the ack toggle means
// "data is valid", and it crosses into the mclk domain through a two-flop synchronizer. The top
// stalls the SNES core (snes_enable) while a read it needs is outstanding.
`timescale 1ps / 1ps
module sdram_snes_ddr3
#(
    parameter FREQ = 86_400_000
)
(
    // DDR3 side (Tang Primer 20K module)
    inout  [15:0] DDR3_DQ,
    inout  [1:0]  DDR3_DQS,
    output [13:0] DDR3_A,
    output [2:0]  DDR3_BA,
    output DDR3_nWE, DDR3_nRAS, DDR3_nCAS, DDR3_CK, DDR3_nRESET, DDR3_CKE, DDR3_ODT,
    output [1:0] DDR3_DM,

    // SDRAM side (carrier)
    inout      [15:0] SDRAM_DQ,
    output     [12:0] SDRAM_A,
    output     [1:0]  SDRAM_DQM,
    output     [1:0]  SDRAM_BA,
    output            SDRAM_nCS,
    output            SDRAM_nWE,
    output            SDRAM_nRAS,
    output            SDRAM_nCAS,
    output            SDRAM_CKE,

    input             clk27,
    input             clk,
    input             mclk,
    input             clkref,
    input             resetn,

    input      [22:1] rom_addr,
    input      [15:0] rom_din,
    output reg [15:0] rom_dout,
    output            rom_done,
    input             rom_gsu,
    input             rom_req,
    output reg        rom_req_ack,
    input             rom_we,
    input       [1:0] rom_ds,

    input      [16:0] wram_addr,
    input       [7:0] wram_din,
    output [15:0] wram_dout,
    input             wram_req,
    output        wram_req_ack,
    input             wram_we,

    input      [19:0] bsram_addr,
    input      [15:0] bsram_din,
    input       [1:0] bsram_ds,
    output reg [15:0] bsram_dout,
    input             bsram_req,
    output reg        bsram_req_ack,
    output            bsram_done,
    input             bsram_we,
    input             bsram_gsu,

    input      [15:0] aram_addr,
    input       [7:0] aram_din,
    output     [15:0] aram_dout,
    input             aram_req,
    output            aram_req_ack,
    input             aram_we,

    input      [14:0] vram1_addr,
    input       [7:0] vram1_din,
    output      [7:0] vram1_dout,
    input             vram1_req,
    output            vram1_ack,
    input             vram1_we,

    input      [14:0] vram2_addr,
    input       [7:0] vram2_din,
    output      [7:0] vram2_dout,
    input             vram2_req,
    output            vram2_ack,
    input             vram2_we,

    input             vram_pending,

    input      [22:1] rv_addr,
    input      [15:0] rv_din,
    input      [1:0]  rv_ds,
    output reg [15:0] rv_dout,
    input             rv_req,
    output reg        rv_req_ack,
    input             rv_we,

    input             rom_quiet,    // toggles (mclk) when no ROM request can come for at least 200 ns

    output            refreshing,
    output     [23:0] total_refresh,

    output wire       ready,

    // debug overlay: 8 rows of 16 bits, row 0 in the top bits (pclk domain, slow or static)
    output reg [127:0] dbg_rows,
    output             dbg_ok,       // DDR3 passed its self test at boot and no live check has failed since
    output       [3:0] dbg_page,     // stress test only: which page the rows show
    output             dbg_done,     // stress test finished
    output             dbg_rom_ack   // toggles to rom_req when the ROM data is out (pclk domain)
);

// ---------------------------------------------------------------- SDRAM: ARAM and VRAM
wire sd_ready;
reg [15:0] wram_dout_d; reg wram_ack_m;
wire [15:0] sd_wram_dout; wire sd_wram_ack;
`ifdef WRAM_SD
assign wram_dout = sd_wram_dout; assign wram_req_ack = sd_wram_ack;
`else
assign wram_dout = wram_dout_d; assign wram_req_ack = wram_ack_m;
`endif
sdram_snes #(.FREQ(FREQ)) sd (
    .SDRAM_DQ(SDRAM_DQ), .SDRAM_A(SDRAM_A), .SDRAM_DQM(SDRAM_DQM), .SDRAM_BA(SDRAM_BA),
    .SDRAM_nCS(SDRAM_nCS), .SDRAM_nWE(SDRAM_nWE), .SDRAM_nRAS(SDRAM_nRAS), .SDRAM_nCAS(SDRAM_nCAS),
    .SDRAM_CKE(SDRAM_CKE),
    .clk(clk), .mclk(mclk), .clkref(clkref), .resetn(resetn),
    .rom_addr(22'd0), .rom_din(16'd0), .rom_dout(), .rom_done(), .rom_gsu(1'b0), .rom_req(1'b0),
    .rom_req_ack(), .rom_we(1'b0), .rom_ds(2'b00),
    `ifdef WRAM_SD
    .wram_addr(wram_addr), .wram_din(wram_din), .wram_dout(sd_wram_dout), .wram_req(wram_req), .wram_req_ack(sd_wram_ack), .wram_we(wram_we),
`else
    .wram_addr(17'd0), .wram_din(8'd0), .wram_dout(), .wram_req(1'b0), .wram_req_ack(), .wram_we(1'b0),
`endif
    .bsram_addr(20'd0), .bsram_din(16'd0), .bsram_ds(2'b00), .bsram_dout(), .bsram_req(1'b0),
    .bsram_req_ack(), .bsram_done(), .bsram_we(1'b0), .bsram_gsu(1'b0),
    .aram_addr(aram_addr), .aram_din(aram_din), .aram_dout(aram_dout), .aram_req(aram_req),
    .aram_req_ack(aram_req_ack), .aram_we(aram_we),
    .vram1_addr(vram1_addr), .vram1_din(vram1_din), .vram1_dout(vram1_dout), .vram1_req(vram1_req),
    .vram1_ack(vram1_ack), .vram1_we(vram1_we),
    .vram2_addr(vram2_addr), .vram2_din(vram2_din), .vram2_dout(vram2_dout), .vram2_req(vram2_req),
    .vram2_ack(vram2_ack), .vram2_we(vram2_we),
    .vram_pending(vram_pending),
    .rv_addr(22'd0), .rv_din(16'd0), .rv_dout(), .rv_req(1'b0), .rv_req_ack(), .rv_ds(2'b00), .rv_we(1'b0),
    .refreshing(refreshing), .total_refresh(total_refresh), .ready(sd_ready)
);

// ---------------------------------------------------------------- DDR3 PLL and controller
wire pclk, fclk4, pll_lock;
Gowin_rPLL_ddr3 pll (
    .clkin(clk27), .clkout(fclk4), .clkoutp(), .clkoutd(pclk), .lock(pll_lock)
);

reg [15:0] rstcnt = 16'd0;
always @(posedge pclk or negedge pll_lock) begin
    if (!pll_lock) rstcnt <= 16'd0;
    else if (rstcnt != 16'hFFFF) rstcnt <= rstcnt + 16'd1;
end
reg ddr_resetn = 1'b0;
always @(posedge pclk) ddr_resetn <= (rstcnt == 16'hFFFF) & resetn;

reg rd, wr, refresh;
reg [25:0] addr;
reg [15:0] din;
reg [1:0] be = 2'b11;
wire [127:0] dout128;
wire [15:0] dout;
wire data_ready, busy, wl_done;
wire [15:0] wstep;
wire [7:0] dll_step;
reg [15:0] rc_val = 16'd0;           // {lane 1 slot, pos, sel, lane 0 slot, pos, sel}
reg rc_load = 1'b0;
reg adj_hold = 1'b1;
reg dll_hold = 1'b0;
wire [63:0] ddr_debug;
wire [12:0] a13;
assign DDR3_A = {1'b0, a13};

reg ctl_resetn = 1'b0;              // resets only the DDR3 block (DLL, SERDES, DRAM), as often as needed
reg stop_en = 1'b1;
reg [1:0] stop_ph = 2'd0;
reg [7:0] dll_off = 8'd0;
reg ck_inv = 1'b0;
reg wr_early = 1'b0;
wire phy_up;

ddr3_controller #(.ROW_WIDTH(13), .COL_WIDTH(10)) u_ddr3 (
    .pclk(pclk), .fclk(fclk4), .resetn(ctl_resetn),
    .addr(addr), .rd(rd), .wr(wr), .refresh(refresh),
    .din(din), .be(be), .dout128(dout128), .dout(dout), .data_ready(data_ready), .busy(busy),
    .write_level_done(wl_done), .wstep(wstep),
    .rc_val(rc_val), .rc_load(rc_load), .adj_hold(adj_hold), .dll_hold(dll_hold),
    .stop_en(stop_en), .stop_ph(stop_ph), .ck_inv(ck_inv), .wr_early(wr_early), .phy_up(phy_up), .dll_off(dll_off), .dll_step(dll_step),
    .debug(ddr_debug),
    .DDR3_nRESET(DDR3_nRESET), .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS), .DDR3_A(a13),
    .DDR3_BA(DDR3_BA), .DDR3_nCS(), .DDR3_nWE(DDR3_nWE), .DDR3_nRAS(DDR3_nRAS),
    .DDR3_nCAS(DDR3_nCAS), .DDR3_CK(DDR3_CK), .DDR3_CKE(DDR3_CKE), .DDR3_ODT(DDR3_ODT),
    .DDR3_DM(DDR3_DM)
);

// ---------------------------------------------------------------- request synchronizers
// channels: 0 ROM, 1 WRAM, 2 BSRAM, 3 RV
reg [3:0] req_a, req_b;
`ifdef WRAM_SD
wire [3:0] req_in = {rv_req, bsram_req, 1'b0, rom_req};
`else
wire [3:0] req_in = {rv_req, bsram_req, wram_req, rom_req};
`endif
always @(posedge pclk) begin req_a <= req_in; req_b <= req_a; end
reg [2:0] quiet_s = 3'd0;
always @(posedge pclk) quiet_s <= {quiet_s[1:0], rom_quiet};
wire quiet = quiet_s[2] ^ quiet_s[1];
reg [3:0] ack;                  // acknowledged toggles (pclk domain)

// pclk-domain ack toggles; the data registers settle before these change
reg rom_ack_p = 1'b0, wram_ack_p = 1'b0, bsram_ack_p = 1'b0, rv_ack_p = 1'b0;
assign dbg_rom_ack = rom_ack_p;

function [25:0] ch_addr(input [1:0] c);
    case (c)
        2'd0: ch_addr = {3'd0, 1'b0, rom_addr[22:1]};                  // 4M words = 8 MB
        2'd1: ch_addr = {3'd1, 7'd0, wram_addr[16:1]};
        2'd2: ch_addr = {3'd2, 4'd0, bsram_addr[19:1]};
        default: ch_addr = {3'd3, 1'b0, rv_addr[22:1]};
    endcase
endfunction
function [15:0] ch_din(input [1:0] c);
    case (c)
        2'd0: ch_din = rom_din;
        2'd1: ch_din = {wram_din, wram_din};
        2'd2: ch_din = bsram_din;
        default: ch_din = rv_din;
    endcase
endfunction
function ch_we(input [1:0] c);
    case (c)
        2'd0: ch_we = rom_we;
        2'd1: ch_we = wram_we;
        2'd2: ch_we = bsram_we;
        default: ch_we = rv_we;
    endcase
endfunction
function [1:0] ch_be(input [1:0] c);
    case (c)
        2'd0: ch_be = rom_ds;
        2'd1: ch_be = wram_addr[0] ? 2'b10 : 2'b01;
        2'd2: ch_be = bsram_ds;
        default: ch_be = rv_ds;
    endcase
endfunction

// ---------------------------------------------------------------- boot: calibrate, self test, retry
// Self test: 2 passes (pattern, inverted pattern) of 256 words, then 5 byte-mask steps. Words 0..25 have a single
// address bit set and word 26 is address 0, so a stuck or late address line aliases with word 26. The rest scatter over
// all banks, rows and columns. A failed test resets the DDR3 block and tries again with the next restart phase.
localparam B_RST = 4'd0, B_CAL = 4'd1, B_ISSUE = 4'd2, B_WAIT = 4'd3, B_CHK = 4'd4, B_NEXT = 4'd5, B_END = 4'd6,
           B_RUN = 4'd7, B_REF = 4'd8, B_TW = 4'd9, B_TWW = 4'd10, B_TL = 4'd11, B_TR = 4'd12, B_TRW = 4'd13, B_TC = 4'd14,
           B_TP = 4'd15;
reg [3:0] bs = B_RST;
reg [20:0] bt = 21'd0;              // state timer
reg [9:0]  bn = 10'd0;              // {pass, read, word}
reg        bmask = 1'b0;            // byte-mask phase
reg [2:0]  mt = 3'd0;
reg [15:0] berr = 16'd0, bbad = 16'd0;
reg        bto = 1'b0;              // calibration timed out
reg [1:0]  mask_ok = 2'd0;
reg [9:0]  attempts = 10'd0;
reg        init_done = 1'b0;
reg [15:0] bfirst;
reg  [4:0] lc = 5'd4;               // live check word: bank 7, 32 rows, still holding the second test pattern
wire [7:0] bi = init_done ? {lc, 3'd7} : bn[7:0];
wire [15:0] bpat = {bi, ~bi} ^ 16'h5A3C ^ {16{bn[9] | init_done}};
reg  [25:0] baddr;
always @* begin
    if (bi < 8'd26)       baddr = 26'd1 << bi[4:0];
    else if (bi == 8'd26) baddr = 26'd0;
    else if (bi < 8'd32)  baddr = 26'd7 << (bi[4:0] - 5'd27);
    else                  baddr = {bi[2:0], bi[7:3], bi[7:0], bi[4:0], bi[7:3]};
end
// Read training: write 16 words, then read them with all 32 gate positions and note which ones work for each byte lane.
// At each position a lane is good if one burst slot returned the right word for all 16 start addresses. Each lane gets
// that slot and the centre of its longest run of positions that agree on it.
reg [5:0]  tk = 6'd0;
reg [3:0]  tw = 4'd0;
reg [7:0]  tok0 = 8'd0, tok1 = 8'd0; // burst slots that were right so far
reg [127:0] tcap;
reg        tv0 = 1'b0, tv1 = 1'b0;  // this position is good
reg [2:0]  ts0 = 3'd0, ts1 = 3'd0;  // slot at this position
reg [2:0]  ls0 = 3'd0, ls1 = 3'd0;  // slot at the previous good position
reg [2:0]  bs0 = 3'd0, bs1 = 3'd0;  // slot of the best run
reg [1:0]  tcst = 2'd0;
reg [5:0]  run0 = 6'd0, best0 = 6'd0, run1 = 6'd0, best1 = 6'd0;
reg [4:0]  end0 = 5'd0, end1 = 5'd0;
reg        tfin = 1'b0;
reg        tpass = 1'b0;            // the first pass after a move only flushes the read path
wire [15:0] tpat = {~tw, tw, tw, ~tw} ^ 16'h6996;
wire [4:0] mid0 = end0 - best0[5:1];
wire [4:0] mid1 = end1 - best1[5:1];
wire [5:0] nrun0 = (run0 != 6'd0 && ts0 == ls0) ? run0 + 6'd1 : 6'd1;
wire [5:0] nrun1 = (run1 != 6'd0 && ts1 == ls1) ? run1 + 6'd1 : 6'd1;
// The first word shows up in two or three even slots in a row (2 and 4 on the board). The first of them is next to
// garbage, so take the second one if there is one.
function [2:0] pick(input [7:0] v);
    pick = (v[0] && v[2]) ? 3'd2 : (v[2] && v[4]) ? 3'd4 : (v[4] && v[6]) ? 3'd6 :
           v[0] ? 3'd0 : v[1] ? 3'd1 : v[2] ? 3'd2 : v[3] ? 3'd3 : v[4] ? 3'd4 : v[5] ? 3'd5 : v[6] ? 3'd6 : 3'd7;
endfunction
integer ti;
wire test_ok = !bto && berr == 16'd0 && mask_ok == 2'b11;

reg [7:0] lat = 8'd0, lat_max = 8'd0, lat_last = 8'd0;   // pclk from request seen to data, ROM and BSRAM

`ifdef DDR3_DIAG
// Read training dump, 16 pages of 8 rows: {lane 1 slots that are right, lane 0 slots} at each gate position, 4 pages
// for each restart phase. The last four positions are replaced by
// {mask_ok, write leveling done, lane 1 and 0 best run / 4}, rc_val, error count, bad bits.
reg [1:0] dcfg = 2'd0; reg ddone = 1'b0;
reg [15:0] dm[0:127];
reg [6:0] dra = 7'd0, drb; reg [15:0] drd;
reg [2:0] dk = 3'd0;
reg [3:0] page = 4'd0; reg [26:0] pgt = 27'd0;
always @(posedge pclk) begin pgt <= pgt + 27'd1; if (&pgt[25:0]) page <= page + 4'd1; end
assign dbg_page = page; assign dbg_ok = 1'b0; assign dbg_done = ddone;
always @(posedge pclk) begin
    dra <= {page, dra[2:0] + 3'd1}; drb <= dra;
    drd <= dm[dra];
    if (drb[6:3] == page) dbg_rows[8'd127 - {drb[2:0], 4'd0} -: 16] <= drd;
end
always @(posedge pclk) begin
    dk <= (bs == B_END) ? dk + 3'd1 : 3'd0;
    if (bs == B_END && !ddone && dk < 3'd4)
        dm[{dcfg, 3'b111, dk[1:0]}] <= dk[1] ? (dk[0] ? bbad : berr) : (dk[0] ? rc_val : {mask_ok, wl_done, bto, best1, best0});
    else if (bs == B_TC && tcst == 2'd0 && tk < 6'd28) dm[{dcfg, tk[4:0]}] <= {tok1, tok0};
end
`elsif DDR3_STRESS
// Reset stress test: 250 DDR3 resets for each of 8 start-up variants, all in one bitstream, so placement is identical.
//   bits 1:0: restart phase, bit 2: DLL step frozen after start-up
// Build 31 compared the start sequence itself: 0 of 500 resets failed with fclk stopped while the SERDES reset is
// released and the DQS clocks held while a delay changes; 250 of 250 failed in every variant without either of them.
localparam [7:0] LOOPS = 8'd250;
reg [2:0] cfg = 3'd0; reg [7:0] loop_n = 8'd0; reg stress_done = 1'b0;
reg [7:0] s_fail[0:7]; reg [7:0] s_to[0:7]; reg [15:0] s_bad[0:7]; reg [15:0] s_cal[0:7]; reg [15:0] s_w0[0:7]; reg [15:0] s_w1[0:7]; reg [15:0] s_ok0[0:7];
integer q;
initial for (q = 0; q < 8; q = q + 1) begin s_fail[q]=0; s_to[q]=0; s_bad[q]=0; s_ok0[q]=16'hFFFF; s_cal[q]=0; s_w0[q]=16'hFFFF; s_w1[q]=0; end
reg [27:0] pgt = 28'd0;
always @(posedge pclk) pgt <= pgt + 28'd1;
// 0.67 s per page: 0 {fail, timeout}, 1 bad bits, 2 unused, 4 last run length of the
// best run {lane 1, lane 0}, 3 last run rc_val {slot, pos, sel} per lane, 5 last run wstep {lane 1, lane 0},
// 6 and 7 as page 0
reg [2:0] page = 3'd0; reg pgd = 1'b0;
always @(posedge pclk) begin pgd <= pgt[26]; if (pgd != pgt[26]) page <= page + 3'd1; end
assign dbg_page = {1'b0, page};
assign dbg_ok = 1'b0;
assign dbg_done = stress_done;
reg [2:0] rsel = 3'd0;              // one row is refreshed per pclk; row n = variant n
reg [15:0] rowv;
always @(posedge pclk) begin
    rsel <= rsel + 3'd1;
    rowv <= (page == 3'd1) ? s_bad[rsel] : (page == 3'd3) ? s_cal[rsel] : (page == 3'd4) ? s_w0[rsel] : (page == 3'd5) ? s_w1[rsel] : (page == 3'd2) ? s_ok0[rsel] : {s_fail[rsel], s_to[rsel]};
    dbg_rows[8'd127 - {(rsel - 3'd1), 4'd0} -: 16] <= rowv;
end
`else
`ifdef ROM_SUM
// Checksum of the ROM image as written by the loader: sum of (word ^ word address).
reg [15:0] sum_w = 16'd0;
`endif
reg [15:0] live_n = 16'd0; reg [7:0] live_err = 8'd0;
assign dbg_page = 4'd0;
assign dbg_ok = dbg_rows[127];
assign dbg_done = init_done;
always @(posedge pclk) dbg_rows <= {
    init_done && live_err == 8'd0, mask_ok, stop_ph, 1'b0, attempts,
`ifdef ROM_SUM
    sum_w, 16'd0, rc_val, wstep, 16'd0,
`else
    berr,
    bbad,
    rc_val,
    wstep,
    live_err, live_n[15:8],
`endif
    lat_max, lat_last,
    16'd0 };                        // the top level shows the last ROM address here
`endif

reg [9:0] rtimer = 10'd0;
reg refresh_due = 1'b0;

// ---------------------------------------------------------------- run: arbiter
reg [1:0] ch = 2'd0;
reg is_rd = 1'b0, live = 1'b0;
reg [1:0] rs = 2'd0;                // 0 idle, 1 issue, 2 wait, 3 settle
reg [9:0] lc_t = 10'd0;
reg rom_gap = 1'b0;                 // a ROM access has just finished
wire [3:0] pend = req_b ^ ack;
reg [2:0] rset = 3'd0;

always @(posedge pclk) begin
    wr <= 1'b0; rd <= 1'b0; refresh <= 1'b0; rc_load <= 1'b0;
    if (!ddr_resetn) begin
        bs <= B_RST; bt <= 21'd0; ctl_resetn <= 1'b0; init_done <= 1'b0; attempts <= 10'd0; stop_ph <= 2'd0; stop_en <= 1'b1;
        dll_off <= 8'd0; ack <= req_b; rs <= 2'd0;
        rom_ack_p <= 1'b0; wram_ack_p <= 1'b0; bsram_ack_p <= 1'b0; rv_ack_p <= 1'b0;
        rtimer <= 10'd0; refresh_due <= 1'b0;
    end else begin
        bt <= bt + 21'd1;
        if (rtimer == 10'd500) refresh_due <= 1'b1;
        if (rtimer != 10'd1023) rtimer <= rtimer + 10'd1;
        case (bs)
        B_RST: begin
            ctl_resetn <= 1'b0;
`ifdef DDR3_DIAG
            stop_ph <= dcfg;
`elsif DDR3_STRESS
            stop_ph <= cfg[1:0]; dll_hold <= cfg[2];
`endif
            bn <= 10'd0; berr <= 16'd0; bbad <= 16'd0; bto <= 1'b0; mask_ok <= 2'd0; bmask <= 1'b0; mt <= 3'd0;
            be <= 2'b11;
            if (bt[8]) begin ctl_resetn <= 1'b1; bt <= 21'd0; bs <= B_CAL; end
        end
        B_CAL: begin
            tw <= 4'd0; tk <= 6'd0; bs0 <= 3'd0; bs1 <= 3'd0; tok0 <= 8'hFF; tok1 <= 8'hFF; tfin <= 1'b0; tpass <= 1'b0; tcst <= 2'd0;
            run0 <= 6'd0; best0 <= 6'd0; run1 <= 6'd0; best1 <= 6'd0;
            if (bt[4] && !busy && wl_done) begin bs <= B_TW; bt <= 21'd0; end
            else if (bt[20]) begin bto <= 1'b1; bs <= B_END; end        // 10 ms: write leveling is stuck
        end
        B_TW: begin                 // write word tw
            addr <= {3'd7, 13'h0AAA, 6'd0, tw}; din <= tpat; be <= 2'b11; wr <= 1'b1; bt <= 21'd0; bs <= B_TWW;
        end
        B_TWW: if (bt[1] && !busy) begin
            tw <= tw + 4'd1; bs <= (tw == 4'd15) ? B_TL : B_TW;
        end
        B_TL: begin                 // move both lanes to position tk, or to their final positions
            rc_val <= tfin ? {bs1, mid1, bs0, mid0} : {3'd0, tk[4:0], 3'd0, tk[4:0]};
            rc_load <= 1'b1; bt <= 21'd0; bs <= B_TR;
        end
        B_TR: if (bt[5]) begin
            if (tfin) begin bs <= B_ISSUE; bt <= 21'd0; end
            else begin addr <= {3'd7, 13'h0AAA, 6'd0, tw}; rd <= 1'b1; bt <= 21'd0; bs <= B_TRW; end
        end
        B_TRW: begin
            if (data_ready) tcap <= dout128;
            if (bt[1] && !busy) begin
                if (tpass) for (ti = 0; ti < 8; ti = ti + 1) begin
                    if (tcap[(7 - ti) * 16 +: 8]     != tpat[7:0])  tok0[ti] <= 1'b0;
                    if (tcap[(7 - ti) * 16 + 8 +: 8] != tpat[15:8]) tok1[ti] <= 1'b0;
                end
                tw <= tw + 4'd1;
                bt <= 21'd16;       // the read path is idle for 16 pclk between reads
                if (tw == 4'd15) tpass <= ~tpass;
                bs <= (tw == 4'd15 && tpass) ? B_TC : B_TR;
            end
        end
        B_TC: begin
            tcst <= tcst + 2'd1;
            case (tcst)
            2'd0: begin tv0 <= |tok0; tv1 <= |tok1; ts0 <= pick(tok0); ts1 <= pick(tok1); end
            2'd1: begin
                run0 <= tv0 ? nrun0 : 6'd0; run1 <= tv1 ? nrun1 : 6'd0;
                if (tv0) begin ls0 <= ts0; if (nrun0 > best0) begin best0 <= nrun0; end0 <= tk[4:0]; bs0 <= ts0; end end
                if (tv1) begin ls1 <= ts1; if (nrun1 > best1) begin best1 <= nrun1; end1 <= tk[4:0]; bs1 <= ts1; end end
            end
            2'd2: begin
                tok0 <= 8'hFF; tok1 <= 8'hFF; tk <= tk + 6'd1;
                bs <= (tk == 6'd31) ? B_TP : B_TL;
            end
            default: ;
            endcase
        end
        B_TP: begin
            tfin <= 1'b1;
            if (best0 == 6'd0 || best1 == 6'd0) begin berr <= 16'hFFFF; bs <= B_END; end   // a lane has no good position
            else bs <= B_TL;
        end
        B_ISSUE: if (!busy) begin
            bt <= 21'd0;
            if (refresh_due) begin refresh <= 1'b1; refresh_due <= 1'b0; rtimer <= 10'd0; bs <= B_REF; end
            else if (bmask) begin
                addr <= 26'h2A5_5A5A & 26'h3FF_FFFF;
                case (mt)
                    3'd0: begin din <= 16'h1234; be <= 2'b11; wr <= 1'b1; is_rd <= 1'b0; end
                    3'd1: begin din <= 16'hABCD; be <= 2'b01; wr <= 1'b1; is_rd <= 1'b0; end
                    3'd2: begin be <= 2'b11; rd <= 1'b1; is_rd <= 1'b1; end
                    3'd3: begin din <= 16'h5678; be <= 2'b10; wr <= 1'b1; is_rd <= 1'b0; end
                    default: begin be <= 2'b11; rd <= 1'b1; is_rd <= 1'b1; end
                endcase
                bs <= B_WAIT;
            end else begin
                addr <= baddr; din <= bpat; be <= 2'b11; is_rd <= bn[8];
                if (bn[8]) rd <= 1'b1; else wr <= 1'b1;
                bs <= B_WAIT;
            end
        end
        B_REF: if (bt[1] && !busy) bs <= B_ISSUE;
        B_WAIT: begin
            if (is_rd && data_ready) bfirst <= dout;
            if (bt[1] && !busy) bs <= is_rd ? B_CHK : B_NEXT;
        end
        B_CHK: begin
            bs <= B_NEXT;
            if (bmask) begin
                if (mt == 3'd2) mask_ok[0] <= (bfirst == 16'h12CD);
                else            mask_ok[1] <= (bfirst == 16'h56CD);
            end else if (bfirst != bpat) begin
                if (berr != 16'hFFFF) berr <= berr + 16'd1;
                bbad <= bbad | (bfirst ^ bpat);
            end
        end
        B_NEXT: begin
            bs <= B_ISSUE;
            if (bmask) begin
                mt <= mt + 3'd1;
                if (mt == 3'd4) begin bs <= B_END; be <= 2'b11; end
            end else begin
                bn <= bn + 10'd1;
                if (&bn) bmask <= 1'b1;
            end
        end
        B_END: begin
            bt <= 21'd0;
`ifdef DDR3_DIAG
            if (!ddone && dk == 3'd4) begin dcfg <= dcfg + 2'd1; ddone <= &dcfg; bs <= B_RST; end
`elsif DDR3_STRESS
            if (!stress_done) begin
                s_cal[cfg] <= rc_val; s_w1[cfg] <= wstep;
                if (!test_ok) s_fail[cfg] <= s_fail[cfg] + 8'd1;
                if (bto)      s_to[cfg]   <= s_to[cfg] + 8'd1;
                else begin
                    s_bad[cfg]  <= s_bad[cfg] | bbad;
                    s_ok0[cfg]  <= {bs0, bs1, 10'd0};
                    s_w0[cfg]   <= {2'd0, best1, 2'd0, best0};
                end
                if (loop_n == LOOPS - 8'd1) begin
                    loop_n <= 8'd0; cfg <= cfg + 3'd1;
                    if (cfg == 3'd7) stress_done <= 1'b1;
                end else loop_n <= loop_n + 8'd1;
                bs <= B_RST;
            end
`else
            if (test_ok) begin init_done <= 1'b1; bs <= B_RUN; end
            else begin
                attempts <= (&attempts) ? attempts : attempts + 10'd1;
                stop_ph <= stop_ph + 2'd1;
                bs <= B_RST;
            end
`endif
        end
        B_RUN: begin
            // ROM first: it is the port with the tightest deadline.
            if (lat != 8'hFF) lat <= lat + 8'd1;
            if (!lc_t[9]) lc_t <= lc_t + 10'd1;
            case (rs)
            2'd0: if (!busy) begin
                be <= 2'b11; live <= 1'b0;
                rom_gap <= 1'b0;
                // The CPU needs FastROM data about 210 ns after the request, and a refresh takes 150 ns. So refresh right
                // after a ROM read, when the next request is at least 130 ns away, or in a CPU cycle that needs no ROM word
                // (quiet). Only with the core in reset does neither happen; then refresh after 7.7 us anyway.
                if (refresh_due && (((rom_gap || quiet) && !pend[0]) || rtimer >= 10'd770)) begin
                    refresh <= 1'b1; refresh_due <= 1'b0; rtimer <= 10'd0; rs <= 2'd3; rset <= 3'd3;
                end else if (pend != 4'd0) begin
                    ch <= pend[0] ? 2'd0 : pend[1] ? 2'd1 : pend[2] ? 2'd2 : 2'd3;
                    rs <= 2'd1;
                end
`ifndef DDR3_STRESS
`ifdef LIVE_CHK
                else if (lc_t[9]) begin
                    addr <= baddr; is_rd <= 1'b1; live <= 1'b1; rd <= 1'b1; rs <= 2'd2; rset <= 3'd3; lc_t <= 10'd0;
                end
`endif
`endif
            end
            2'd1: begin
                addr <= ch_addr(ch); din <= ch_din(ch); is_rd <= !ch_we(ch);
                be <= ch_we(ch) ? ch_be(ch) : 2'b11;
                rd <= !ch_we(ch); wr <= ch_we(ch);
                rs <= 2'd2; rset <= 3'd3;
            end
            2'd2: begin
                if (rset != 3'd0) rset <= rset - 3'd1;
                if (live) begin
                    if (data_ready) begin
                        rs <= 2'd3; rset <= 3'd2; lc <= (lc == 5'd31) ? 5'd4 : lc + 5'd1;
`ifndef DDR3_STRESS
                        if (dout != bpat && live_err != 8'hFF) live_err <= live_err + 8'd1;
                        if (live_n != 16'hFFFF) live_n <= live_n + 16'd1;
`endif
                    end
                end else if ((is_rd && data_ready) || (!is_rd && rset == 3'd0 && !busy)) begin
                    ack[ch] <= req_b[ch]; rset <= 3'd2; rs <= 2'd3; rom_gap <= (ch == 2'd0);
                    lat_last <= lat;
                    if (ch == 2'd0 && !is_rd) lat_max <= 8'd0; else if (lat > lat_max) lat_max <= lat;
`ifdef ROM_SUM
                    if (ch == 2'd0 && !is_rd) begin
                        sum_w <= ((addr[21:0] == 22'd0) ? 16'd0 : sum_w) + (din ^ addr[15:0]);
                    end
`endif
                    case (ch)
                        2'd0: begin rom_dout <= dout;    rom_ack_p <= req_b[0]; end
                        2'd1: begin wram_dout_d <= dout; wram_ack_p <= req_b[1]; end
                        2'd2: begin bsram_dout <= dout;  bsram_ack_p <= req_b[2]; end
                        default: begin rv_dout <= dout;  rv_ack_p <= req_b[3]; end
                    endcase
                end
            end
            default: begin          // let busy and the new ack settle
                rset <= rset - 3'd1;
                if (rset == 3'd0) rs <= 2'd0;
            end
            endcase
            if (rs == 2'd0 && pend == 4'd0) lat <= 8'd0;
        end
        default: bs <= B_RST;
        endcase
    end
end

// ack toggles into the mclk domain. One flop only: it has a whole mclk (46 ns) to settle before anything uses it, and a
// second one would make back-to-back FastROM requests go out an mclk late.
always @(posedge mclk) {rv_req_ack, bsram_req_ack, wram_ack_m, rom_req_ack} <= {rv_ack_p, bsram_ack_p, wram_ack_p, rom_ack_p};

assign rom_done = 1'b0;
assign bsram_done = 1'b0;

// ready: both memories initialised (init_done is static after calibration)
reg [1:0] rdy_s = 2'd0;
always @(posedge mclk) rdy_s <= {rdy_s[0], init_done};
`ifdef DDR3_STRESS
assign ready = sd_ready;            // keeps the Companion connected while the stress test runs; no game can run
`else
assign ready = sd_ready & rdy_s[1];
`endif

endmodule
