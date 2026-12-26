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

    output            refreshing,
    output     [23:0] total_refresh,

    output wire       ready,

    // built-in DDR3 self test (static after it finishes; sampled by the debug overlay)
    output reg        bist_done,
    output reg  [7:0] bist_err,
    output reg [15:0] bist_bad,
    output      [7:0] bist_cal,
    output      [7:0] bist_wstep,
    output reg [15:0] bist_g0,
    output reg [15:0] bist_g1,
    output reg [31:0] sweep_ok,
    output [7:0] bist_off,
    output reg [1:0] mask_ok,
    output reg [13:0] retry_cnt,
    output reg [7:0] live_err,
    output reg [15:0] live_cnt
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
wire pclk, fclk4, ckp, pll_lock;
Gowin_rPLL_ddr3 pll (
    .clkin(clk27), .clkout(fclk4), .clkoutp(ckp), .clkoutd(pclk), .lock(pll_lock)
);

reg [15:0] rstcnt = 16'd0;
always @(posedge pclk or negedge pll_lock) begin
    if (!pll_lock) rstcnt <= 16'd0;
    else if (rstcnt != 16'hFFFF) rstcnt <= rstcnt + 16'd1;
end
wire ddr_resetn = (rstcnt == 16'hFFFF) & resetn;

reg rd, wr, refresh;
reg [25:0] addr;
reg [15:0] din;
reg [1:0] be = 2'b11;
wire [127:0] dout128;
wire [15:0] dout;
wire data_ready, busy, wl_done, rc_done;
wire [7:0] wstep;
reg [7:0] final_off = 8'd0;
wire [7:0] dll_off;
assign bist_off = final_off;
wire [1:0] rclkpos;
wire [2:0] rclksel;
wire [63:0] ddr_debug;
wire [12:0] a13;
assign DDR3_A = {1'b0, a13};

ddr3_controller #(.ROW_WIDTH(13), .COL_WIDTH(10)) u_ddr3 (
    .pclk(pclk), .fclk(fclk4), .ck(ckp), .resetn(ddr_resetn & pll_lock),
    .addr(addr), .rd(rd), .wr(wr), .refresh(refresh),
    .din(din), .be(be), .dout128(dout128), .dout(dout), .data_ready(data_ready), .busy(busy),
    .write_level_done(wl_done), .wstep(wstep),
    .read_calib_done(rc_done), .rclkpos(rclkpos), .rclksel(rclksel),
    .rc_ovr(1'b0), .rc_pos(2'd0), .rc_sel(3'd0), .dll_off(dll_off),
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
reg [3:0] ack;                  // acknowledged toggles (pclk domain)
assign bist_wstep = wstep;
assign bist_cal = {rclksel, rclkpos, wl_done, rc_done, init_done};

// pclk-domain ack toggles; the data registers settle before these change
reg rom_ack_p = 1'b0, wram_ack_p = 1'b0, bsram_ack_p = 1'b0, rv_ack_p = 1'b0;

// ---------------------------------------------------------------- arbiter
localparam S_MT = 4'd13, S_VER = 4'd14, S_LR = 4'd11, S_PICK = 4'd12;
localparam S_WAIT = 4'd0, S_ISSUE = 4'd1, S_RUN = 4'd2, S_REF = 4'd3, S_ACK = 4'd4, S_MUX = 4'd5,
           S_BW = 4'd6, S_BWW = 4'd7, S_BR = 4'd8, S_BRW = 4'd9, S_BCMP = 4'd10;
reg [3:0] st = S_WAIT;
reg [8:0] bi = 9'd0;                 // self test word index (0..255 write, 256..511 read)
wire [15:0] bpat = {bi[7:0] ^ 8'h5A, bi[7:0] + 8'h3C};
reg bphase = 1'b0;
reg [5:0] sw = 6'd0;                 // read-phase sweep index: 0..31 = {pos,sel} override, 32 = calibrated values
reg sw_bad = 1'b0; reg sweep_fin = 1'b0;
reg [15:0] rdat_a = 16'd0; reg vr_have = 1'b0; reg [2:0] vr_n = 3'd0;
reg [7:0] gap = 8'd0;
reg mtp = 1'b0; reg [2:0] mt = 3'd0; reg live = 1'b0; reg lc_due = 1'b0; reg [7:0] lc = 8'd0; reg [8:0] lc_t = 9'd0;
initial begin retry_cnt = 14'd0; mask_ok = 2'd0; live_err = 8'd0; live_cnt = 16'd0; end
reg [5:0] pk = 6'd0; reg [5:0] run = 6'd0, best = 6'd0, bstart = 6'd0, rstart = 6'd0;
wire [7:0] sw_off = ({3'b000, sw[4:0]} - 8'd16) << 1;      // -32..+30 steps of ~0.025 ns
assign dll_off = sw[5] ? final_off : sw_off;
initial sweep_ok = 32'd0;
initial begin bist_g0 = 16'd0; bist_g1 = 16'd0; bist_done = 1'b0; bist_err = 8'd0; bist_bad = 16'd0; end
reg [1:0] ch;
reg [1:0] rr = 2'd0;
reg [9:0] rtimer = 10'd0;
reg refresh_due = 1'b0;
reg [7:0] age;
reg is_rd;
reg got;
reg [15:0] rdat;
reg init_done = 1'b0;
wire [3:0] pend = req_b ^ ack;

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

// Pipelined round robin
reg [3:0] pend_q;
reg [1:0] pick_q;
reg       found_q;
reg [1:0] settle;
wire [7:0] pend2 = {pend_q, pend_q};
wire [3:0] rot = pend2[rr +: 4];
reg [1:0] kfirst;
reg       kany;
integer k;
always @* begin
    kany = 1'b0; kfirst = 2'd0;
    for (k = 3; k >= 0; k = k - 1)
        if (rot[k]) begin kany = 1'b1; kfirst = k; end
end
always @(posedge pclk) begin
    pend_q  <= pend;
    found_q <= kany;
    pick_q  <= rr + kfirst;          // 2-bit wrap = modulo 4
end
wire found = found_q & (settle == 2'd0);
wire [1:0] pick = pick_q;

always @(posedge pclk) begin
    wr <= 1'b0; rd <= 1'b0; refresh <= 1'b0;
    if (!ddr_resetn) begin
        settle <= 2'd0; st <= S_WAIT; ack <= req_b; rtimer <= 10'd0; refresh_due <= 1'b0; init_done <= 1'b0;
        be <= 2'b11; bphase <= 1'b0; bi <= 9'd0; sw <= 6'd0; sw_bad <= 1'b0; sweep_fin <= 1'b0; final_off <= 8'd0; pk <= 6'd0; run <= 6'd0; best <= 6'd0; bstart <= 6'd0; rstart <= 6'd0; gap <= 8'd0; live <= 1'b0; vr_have <= 1'b0; vr_n <= 3'd0; retry_cnt <= 14'd0; mtp <= 1'b0; mt <= 3'd0; mask_ok <= 2'd0; lc_due <= 1'b0; lc <= 8'd0; lc_t <= 9'd0; live_err <= 8'd0; live_cnt <= 16'd0; sweep_ok <= 32'd0; bist_done <= 1'b0; bist_err <= 8'd0; bist_bad <= 16'd0;
        rom_ack_p <= 1'b0; wram_ack_p <= 1'b0; bsram_ack_p <= 1'b0; rv_ack_p <= 1'b0;
    end else begin
        if (settle != 2'd0) settle <= settle - 2'd1;
        if (gap != 8'd0) gap <= gap - 8'd1;
        lc_t <= lc_t + 9'd1; if (lc_t == 9'd511) lc_due <= 1'b1;
        if (rtimer == 10'd700) refresh_due <= 1'b1; else rtimer <= rtimer + 10'd1;
        case (st)
        S_WAIT: if (!busy) begin
            init_done <= wl_done & rc_done;
            if (refresh_due) begin
                refresh <= 1'b1; refresh_due <= 1'b0; rtimer <= 10'd0;
                st <= S_REF; age <= 8'd0;
            end else if (!bist_done && wl_done && rc_done && sw == 6'd31 && sweep_fin) begin
                st <= S_PICK;
            end else if (!bist_done && wl_done && rc_done && gap == 8'd0) begin
                st <= (bi[8]) ? S_BR : S_BW;
            end else if (found && wl_done && rc_done) begin
                ch <= pick; rr <= pick + 2'd1;
                st <= S_MUX;
            end else if (bist_done && mt != 3'd5) begin
                st <= S_MT;
            end else if (bist_done && lc_due) begin
                lc_due <= 1'b0; st <= S_LR;
            end
        end
        S_MUX: begin
            addr <= ch_addr(ch); din <= ch_din(ch); is_rd <= !ch_we(ch);
            be <= ch_we(ch) ? ch_be(ch) : 2'b11;
            st <= S_ISSUE;
        end
        S_ISSUE: begin
            if (is_rd) rd <= 1'b1; else wr <= 1'b1;
            st <= S_RUN; age <= 8'd0; got <= 1'b0;
        end
        S_REF: begin
            age <= age + 8'd1;
            if (age >= 8'd1 && !busy) st <= S_WAIT;
        end
        S_RUN: begin
            age <= age + 8'd1;
            if (is_rd && data_ready) begin got <= 1'b1; rdat <= dout; end
            if (age >= 8'd1 && !busy && (!is_rd || got)) st <= (is_rd && !live && !mtp && !bphase) ? S_VER : S_ACK;
        end
        S_PICK: begin  // longest run of passing offsets -> centre
            if (pk < 6'd32) begin
                if (sweep_ok[pk[4:0]]) begin
                    if (run == 6'd0) rstart <= pk;
                    run <= run + 6'd1;
                    if (run + 6'd1 > best) begin best <= run + 6'd1; bstart <= (run == 6'd0) ? pk : rstart; end
                end else run <= 6'd0;
                pk <= pk + 6'd1;
            end else begin
                final_off <= ({3'b000, bstart[4:0]} + {3'b000, best[5:1]} - 8'd16) << 1;
                if (best == 6'd0) final_off <= 8'd0;
                sw <= 6'd32; bi <= 9'd0; sweep_fin <= 1'b0; st <= S_WAIT;
            end
        end
        S_VER: begin  // verified read: accept when two consecutive reads agree (max 6 tries)
            if (!vr_have) begin rdat_a <= rdat; vr_have <= 1'b1; st <= S_ISSUE; end
            else if (rdat == rdat_a || vr_n == 3'd6) begin vr_have <= 1'b0; vr_n <= 3'd0; st <= S_ACK; end
            else begin
                rdat_a <= rdat; vr_n <= vr_n + 3'd1; st <= S_ISSUE;
                if (retry_cnt != 14'h3FFF) retry_cnt <= retry_cnt + 14'd1;
            end
        end
        S_MT: begin  // byte-mask test at bank 7 word 0x100: full write, low-byte write, read, high-byte write, read
            addr <= {3'd7, 15'd0, 8'h00} | 26'h100; mtp <= 1'b1; live <= 1'b0; bphase <= 1'b0;
            case (mt)
                3'd0: begin din <= 16'h1234; be <= 2'b11; is_rd <= 1'b0; end
                3'd1: begin din <= 16'hABCD; be <= 2'b01; is_rd <= 1'b0; end
                3'd2: begin be <= 2'b11; is_rd <= 1'b1; end
                3'd3: begin din <= 16'h5678; be <= 2'b10; is_rd <= 1'b0; end
                default: begin be <= 2'b11; is_rd <= 1'b1; end
            endcase
            st <= S_ISSUE;
        end
        S_LR: begin  // live check: read back one self-test word while the core runs
            addr <= {3'd7, 15'd0, 8'd0} | {18'd0, lc}; is_rd <= 1'b1; be <= 2'b11; live <= 1'b1; bphase <= 1'b0;
            st <= S_ISSUE;
        end
        S_ACK: if (mtp) begin
            settle <= 2'd2; mtp <= 1'b0; be <= 2'b11;
            if (mt == 3'd2) mask_ok[0] <= (rdat == 16'h12CD);
            if (mt == 3'd4) mask_ok[1] <= (rdat == 16'h56CD);
            mt <= mt + 3'd1;
            st <= S_WAIT;
        end else if (live) begin
            settle <= 2'd2; live <= 1'b0;
            if (rdat != {lc ^ 8'h5A, lc + 8'h3C} && live_err != 8'hFF) live_err <= live_err + 8'd1;
            if (live_cnt != 16'hFFFF) live_cnt <= live_cnt + 16'd1;
            lc <= lc + 8'd1;
            st <= S_WAIT;
        end else if (bphase) begin
            settle <= 2'd2; be <= 2'b11; bphase <= 1'b0; gap <= 8'd120;
            if (is_rd) begin
                if (bi[7:0] == 8'd0) bist_g0 <= rdat;
                if (bi[7:0] == 8'd1) bist_g1 <= rdat;
                if (rdat != bpat) begin
                    if (sw[5]) begin
                        if (bist_err != 8'hFF) bist_err <= bist_err + 8'd1;
                        bist_bad <= bist_bad | (rdat ^ bpat);   // which bits ever differ
                    end else sw_bad <= 1'b1;
                end
                if (bi == 9'h1FF) begin
                    if (sw[5]) bist_done <= 1'b1;
                    else begin
                        sweep_ok[sw[4:0]] <= !(sw_bad || rdat != bpat);
                        sw_bad <= 1'b0;
                        if (sw[4:0] == 5'd31) begin sweep_fin <= 1'b1; pk <= 6'd0; run <= 6'd0; best <= 6'd0; bstart <= 6'd0; rstart <= 6'd0; end
                        else sw <= sw + 6'd1;
                    end
                end
            end
            bi <= (bi == 9'h1FF) ? 9'd0 : bi + 9'd1;
            st <= S_WAIT;
        end else begin
            settle <= 2'd2;
            be <= 2'b11;
            ack[ch] <= req_b[ch];
            case (ch)
                2'd0: begin rom_dout <= rdat;   rom_ack_p <= req_b[0]; end
                2'd1: begin wram_dout_d <= rdat;  wram_ack_p <= req_b[1]; end
                2'd2: begin bsram_dout <= rdat; bsram_ack_p <= req_b[2]; end
                default: begin rv_dout <= rdat; rv_ack_p <= req_b[3]; end
            endcase
            st <= S_WAIT;
        end
        S_BW: begin  // self test: write pattern word bi[7:0] at test region (bank 7)
            addr <= {3'd7, 15'd0, 8'd0} | {18'd0, bi[7:0]}; din <= bpat; be <= 2'b11; is_rd <= 1'b0; bphase <= 1'b1;
            st <= S_ISSUE;
        end
        S_BR: begin
            addr <= {3'd7, 15'd0, 8'd0} | {18'd0, bi[7:0]}; is_rd <= 1'b1; bphase <= 1'b1;
            st <= S_ISSUE;
        end
        default: st <= S_WAIT;
        endcase
    end
end

// ack toggles into the mclk domain (two-flop synchronizer)
reg [3:0] ack_s1 = 4'd0;
always @(posedge mclk) begin
    ack_s1 <= {rv_ack_p, bsram_ack_p, wram_ack_p, rom_ack_p};
    {rv_req_ack, bsram_req_ack, wram_ack_m, rom_req_ack} <= ack_s1;
end

assign rom_done = 1'b0;
assign bsram_done = 1'b0;

// ready: both memories initialised (init_done is static after calibration)
reg [1:0] rdy_s = 2'd0;
always @(posedge mclk) rdy_s <= {rdy_s[0], init_done};
assign ready = sd_ready & rdy_s[1];

endmodule
