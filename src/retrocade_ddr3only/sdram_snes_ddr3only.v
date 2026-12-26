// All SNES memories in the DDR3 of the Tang Primer 20K module; the carrier SDRAM is not used.
//
// Clocks: pclk 86.4 MHz = 4 x mclk, CK 345.6 MHz = 16 x mclk, all from one PLL, so there is no clock domain crossing. A request
// that an mclk edge P0 launches can put its first command on the DDR3 at P0 + 2 pclk (VRAM: at P0, because the PPU address is taken
// just before the edge), and the data is in the output register 9 pclk after the ACT.
//
// Every memory has its own DDR3 bank: 0 VRAM low bytes, 1 VRAM high bytes, 2 ROM, 3 WRAM, 4 BSRAM, 5 ARAM. One command goes out per
// pclk and accesses to different banks overlap.
//
// The deadlines, in pclk after P0:
//   VRAM   12  the PPU asks for up to two different addresses at the start of each dot and takes the data at its end
//   ROM    20  FastROM (28 otherwise)      WRAM  28      ARAM  24
// VRAM therefore goes first, no other access may start a write just before a VRAM read (READ after WRITE costs 4 pclk), and a
// refresh (10 pclk) fits only between the VRAM reads of two dots, when neither the CPU nor the APU is about to ask for anything.
`timescale 1ps / 1ps
module sdram_snes_ddr3only
(
    inout  [15:0] DDR3_DQ,
    inout  [1:0]  DDR3_DQS,
    output [13:0] DDR3_A,
    output [2:0]  DDR3_BA,
    output DDR3_nWE, DDR3_nRAS, DDR3_nCAS, DDR3_CK, DDR3_nRESET, DDR3_CKE, DDR3_ODT,
    output [1:0] DDR3_DM,

    input             clk27,
    output            pclk,             // 86.4 MHz
    output            mclk,             // 21.6 MHz
    output            pll_lock,
    input             resetn,

    // From the core. sys_ce and smp_ce are high for one mclk; the buses change at the mclk edge that ends them.
    input             dot_clk,          // PPU: rises at the start of a dot, when the VRAM addresses change
    input             sys_ce,           // CPU: new bus cycle
    input             smp_ce,           // APU: new ARAM access

    // Requests are toggles. rom, wram, bsram, aram: ack = req when the data is there or the write is on its way.
    input      [22:1] rom_addr,
    input      [15:0] rom_din,
    output reg [15:0] rom_dout,
    input             rom_req,
    output reg        rom_req_ack,
    output reg        rom_soon,             // the ROM word is on its way: it will be there within 3 pclk
    input             rom_we,
    input       [1:0] rom_ds,

    input      [16:0] wram_addr,
    input       [7:0] wram_din,
    output reg [15:0] wram_dout,
    input             wram_req,
    output reg        wram_req_ack,
    input             wram_we,

    input      [19:0] bsram_addr,
    input      [15:0] bsram_din,
    input       [1:0] bsram_ds,
    output reg [15:0] bsram_dout,
    input             bsram_req,
    output reg        bsram_req_ack,
    input             bsram_we,

    input      [15:0] aram_addr,
    input       [7:0] aram_din,
    output reg [15:0] aram_dout,
    input             aram_ce_n,        // straight from the DSP, like the VRAM signals
    input             aram_oe_n,
    input             aram_we_n,

    // VRAM straight from the PPU logic, not from a register on mclk: the signals are taken 1 pclk before the mclk edge.
    input             vram_oe_n,
    input             run,                  // the console's ENABLE
    input             resume,               // a long pause ends in 4 mclk: start no refresh any more
    output reg        hold,                 // please let the CPU and DMA wait: refreshes have piled up
    output            vram_wr_open,         // a VRAM write strobe is on whose write has not been taken
    input             vram_quiet,           // blanking: no picture fetch in this line any more
    input             vram_idle,        // the address is the CPU's, not a picture fetch: this access can wait
    input      [14:0] vram1_addr,
    input       [7:0] vram1_din,
    output reg  [7:0] vram1_dout,
    input             vram1_we_n,

    input      [14:0] vram2_addr,
    input       [7:0] vram2_din,
    output reg  [7:0] vram2_dout,
    input             vram2_we_n,

    input             stat_clr,         // clear the latency statistics
    output reg [127:0] dbg_rows,
    output            dbg_done,
    output            ready
);

// ---------------------------------------------------------------- clocks
wire fclk4;
ddr3only_pll pll (.clkin(clk27), .clkout(fclk4), .clkoutd(pclk), .lock(pll_lock));

// mclk = pclk / 4. It lags pclk by the clock-to-out of this register and the way to the clock network.
reg [1:0] mph = 2'd0;                   // 3: the next pclk edge raises mclk
reg mclk_r = 1'b0 /* synthesis syn_preserve=1 */;
always @(posedge pclk) begin
    mph <= mph + 2'd1;
    if (mph == 2'd3) mclk_r <= 1'b1; else if (mph == 2'd1) mclk_r <= 1'b0;
end
`ifdef SIM
assign #2000 mclk = mclk_r;
`else
BUFG mclk_buf (.I(mclk_r), .O(mclk));
`endif

reg [15:0] rstcnt = 16'd0;
always @(posedge pclk or negedge pll_lock) begin
    if (!pll_lock) rstcnt <= 16'd0;
    else if (rstcnt != 16'hFFFF) rstcnt <= rstcnt + 16'd1;
end
reg ddr_resetn = 1'b0;
always @(posedge pclk) ddr_resetn <= (rstcnt == 16'hFFFF) & resetn;

// ---------------------------------------------------------------- PHY
localparam [2:0] NOP = 3'b111, ACT = 3'b011, RD = 3'b101, WR = 3'b100, REF = 3'b001, PRE = 3'b010;
reg  [2:0] op, ba;                      // combinational: the command registers are in the PHY
reg [12:0] a;
reg [15:0] din;
reg  [1:0] be;
wire [127:0] dout128;
wire phy_ready;
wire [15:0] wstep;
reg [13:0] rc_val = 14'd0;
reg rc_load = 1'b0, flush = 1'b0, bflush = 1'b0;
reg ctl_resetn = 1'b0;
reg [1:0] stop_ph = 2'd0;
reg wr_early = 1'b1;
assign DDR3_A[13] = 1'b0;

ddr3_phy #(.ROW_WIDTH(13), .COL_WIDTH(10)) u_ddr3 (
    .pclk(pclk), .fclk(fclk4), .resetn(ctl_resetn),
    .op(op), .ba(ba), .a(a), .din(din), .be(be), .dout128(dout128), .flush(flush | bflush), .ready(phy_ready),
    .write_level_done(), .wstep(wstep), .rc_val(rc_val), .rc_load(rc_load), .adj_hold(1'b1), .dll_hold(1'b0),
    .stop_en(1'b1), .stop_ph(stop_ph), .ck_inv(1'b0), .wr_early(wr_early), .phy_up(), .dll_off(8'd0), .dll_step(), .debug(),
    .DDR3_nRESET(DDR3_nRESET), .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS), .DDR3_A(DDR3_A[12:0]),
    .DDR3_BA(DDR3_BA), .DDR3_nCS(), .DDR3_nWE(DDR3_nWE), .DDR3_nRAS(DDR3_nRAS),
    .DDR3_nCAS(DDR3_nCAS), .DDR3_CK(DDR3_CK), .DDR3_CKE(DDR3_CKE), .DDR3_ODT(DDR3_ODT), .DDR3_DM(DDR3_DM)
);

// ---------------------------------------------------------------- read path
// The training finds the burst slot of the first word for each byte lane and rl, the pclk from the READ command register to
// the edge that captures the word, less 7.
reg [2:0] slot0 = 3'd0, slot1 = 3'd0;
reg [1:0] rl = 2'd0;
wire [15:0] slotw[0:7];
genvar gi;
generate for (gi = 0; gi < 8; gi = gi + 1) begin : g_slot
    assign slotw[gi] = dout128[127 - 16 * gi -: 16];
end endgenerate
wire [7:0] d0 = slotw[slot0][7:0];
wire [7:0] d1 = slotw[slot1][15:8];
reg [9:0] tv = 10'd0;                   // a READ went out n+1 pclk ago
reg [2:0] tg[0:9];                      // and for whom
reg tag_v; reg [2:0] tag;               // with this command
integer i;
always @(posedge pclk) begin
    tv <= {tv[8:0], tag_v};
    tg[0] <= tag;
    for (i = 1; i < 10; i = i + 1) tg[i] <= tg[i-1];
end
wire       rv = tv[4'd6 + rl];
wire [2:0] rg = tg[4'd6 + rl];

// ---------------------------------------------------------------- boot: calibrate, train, self test, retry
localparam [3:0] B_RST = 4'd0, B_CAL = 4'd1, B_TW = 4'd2, B_TL = 4'd3, B_TS = 4'd4, B_TC = 4'd5, B_TE = 4'd6, B_TF = 4'd7,
                 B_WR = 4'd8, B_RD = 4'd9, B_DR = 4'd10, B_END = 4'd11, B_RUN = 4'd12;
reg [3:0] bs = B_RST;
reg [20:0] bt = 21'd0;
reg init_done = 1'b0;
reg [9:0] attempts = 10'd0;
reg [2:0] bop, bba; reg [12:0] ba13; reg [15:0] bdin; reg [1:0] bbe;    // registered boot command
reg btv = 1'b0;

// Training. Eight words are written once; for each gate position (gp, quarter CK) and read latency they are read with gaps of 0,
// 1, 2 and 6 pclk, with a write in the longest gap, and without clearing the FIFO in between. A position is right for a byte lane if one burst slot returned the
// right word all eight times: then exactly four strobes got through for every burst.
`ifdef SIM
localparam [6:0] GP_FIRST = 7'd8, GP_LAST = 7'd15;
localparam [1:0] RL_FIRST = 2'd1;
`else
localparam [6:0] GP_FIRST = 7'd0, GP_LAST = 7'd47;
localparam [1:0] RL_FIRST = 2'd0;
`endif
reg [6:0] gp = 7'd0;
reg [2:0] tw = 3'd0;
reg [7:0] tok0 = 8'd0, tok1 = 8'd0;
reg [127:0] cap; reg cap_v = 1'b0; reg [2:0] cap_g;
reg tv0 = 1'b0, tv1 = 1'b0;
reg [2:0] ts0 = 3'd0, ts1 = 3'd0, ls0 = 3'd0, ls1 = 3'd0, bs0 = 3'd0, bs1 = 3'd0;
reg [6:0] run0 = 7'd0, run1 = 7'd0, best0 = 7'd0, best1 = 7'd0, end0 = 7'd0, end1 = 7'd0;
reg [6:0] topq = 7'd0, top0 = 7'd0, top1 = 7'd0;
reg [13:0] top_rc = 14'd0; reg [5:0] top_slot = 6'd0; reg [1:0] top_rl = 2'd0;
function [15:0] tpat(input [2:0] n);
    tpat = {~n, 1'b0, n, 1'b1, n ^ 3'd5, n, ~n[1:0]} ^ 16'h2996;
endfunction
function [2:0] first(input [7:0] v);
    first = v[0] ? 3'd0 : v[1] ? 3'd1 : v[2] ? 3'd2 : v[3] ? 3'd3 : v[4] ? 3'd4 : v[5] ? 3'd5 : v[6] ? 3'd6 : 3'd7;
endfunction
wire [6:0] nrun0 = (run0 != 7'd0 && ts0 == ls0) ? run0 + 7'd1 : 7'd1;
wire [6:0] nrun1 = (run1 != 7'd0 && ts1 == ls1) ? run1 + 7'd1 : 7'd1;
wire [6:0] bestm = best0 < best1 ? best0 : best1;
wire [6:0] ctr0 = end0 - best0[6:1], ctr1 = end1 - best1[6:1];
wire [15:0] cap_e = tpat(cap_g);
// The last word of the burst sits one slot before the first, one pclk later. It is there only if all four strobes got through.
reg capl_v = 1'b0; reg [2:0] capl_g; reg [15:0] capl_7;
wire [15:0] cap_l = tpat({~capl_g[2], capl_g[1:0] + 2'd3});

// Self test: 32 words in each bank (every row and column address line on its own, then a scatter), written one by one, then
// written again with all byte enable combinations, then read in back-to-back pairs from different banks.
reg [8:0] bn = 9'd0;                    // {second write pass, word}
reg [2:0] bc = 3'd0;
reg [7:0] rn = 8'd0;                    // word expected next
reg [15:0] berr = 16'd0, bbad = 16'd0;
reg bto = 1'b0;
wire [4:0] bk = bn[7:3];
wire [12:0] brow = bk < 5'd13 ? 13'd1 << bk : bk <= 5'd23 ? 13'd0 : {bk, ~bk, bk[2:0]};
wire  [9:0] bcol = bk < 5'd13 || bk == 5'd23 ? 10'd0 : bk < 5'd23 ? 10'd1 << (bk - 5'd13) : {~bk, bk};
function [15:0] bpat(input [7:0] n, input s);
    bpat = {n, ~n} ^ 16'h5A3C ^ {16{s}} ^ {4{n[3:0]}};
endfunction
function [1:0] bmask(input [7:0] n); bmask = n[1:0] ^ n[4:3]; endfunction
wire [1:0] rmask = bmask(rn);
wire [15:0] rx0 = bpat(rn, 1'b0), rx1 = bpat(rn, 1'b1);
wire [15:0] rx = {rmask[1] ? rx1[15:8] : rx0[15:8], rmask[0] ? rx1[7:0] : rx0[7:0]};
reg [15:0] rxq, rdq; reg rdv = 1'b0;

`ifdef DDR3_STRESS
localparam [7:0] LOOPS = 8'd250;
reg [7:0] s_n = 8'd0; reg [1:0] s_ph = 2'd0; reg s_done = 1'b0;
reg [7:0] s_fail[0:3], s_to[0:3]; reg [7:0] s_min = 8'hFF; reg [15:0] s_bad = 16'd0;
initial for (i = 0; i < 4; i = i + 1) begin s_fail[i] = 0; s_to[i] = 0; end
`endif

integer t;
always @(posedge pclk) begin
    bop <= NOP; btv <= 1'b0; rc_load <= 1'b0; bbe <= 2'b11; bflush <= 1'b0;
    // After the gate has moved: one read that nobody looks at closes a gate that the last position left open. Then clear the FIFOs.
    if (bs == B_TL || bs == B_TF) begin
        bba <= 3'd7; ba13 <= 13'h0AAA;
        if (bt == 21'd24) bop <= ACT;
        if (bt == 21'd28) begin bop <= RD; ba13 <= 13'h1000; end
        if (bt == 21'd40) begin bop <= PRE; ba13 <= 13'h0400; end
        if (bt == 21'd44 || bt == 21'd45) bflush <= 1'b1;
    end
    cap <= dout128; cap_v <= rv; cap_g <= rg; capl_v <= cap_v; capl_g <= cap_g; capl_7 <= cap[15:0];
    if (cap_v && bs == B_TS) for (t = 0; t < 8; t = t + 1) begin
        if (cap[127 - 16 * t - 8 -: 8] != cap_e[7:0])  tok0[t] <= 1'b0;
        if (cap[127 - 16 * t -: 8]     != cap_e[15:8]) tok1[t] <= 1'b0;
    end
    if (capl_v && bs == B_TS) begin
        if (capl_7[7:0]  != cap_l[7:0])  tok0[0] <= 1'b0;
        if (capl_7[15:8] != cap_l[15:8]) tok1[0] <= 1'b0;
        for (t = 1; t < 8; t = t + 1) begin
            if (cap[127 - 16 * (t - 1) - 8 -: 8] != cap_l[7:0])  tok0[t] <= 1'b0;
            if (cap[127 - 16 * (t - 1) -: 8]     != cap_l[15:8]) tok1[t] <= 1'b0;
        end
    end
    rdv <= 1'b0;
    if (rv && (bs == B_RD || bs == B_DR)) begin rdq <= {d1, d0}; rxq <= rx; rdv <= 1'b1; rn <= rn + 8'd1; end
    if (rdv && rdq != rxq) begin berr <= (&berr) ? berr : berr + 16'd1; bbad <= bbad | (rdq ^ rxq); end

    if (!ddr_resetn) begin
        bs <= B_RST; bt <= 21'd0; ctl_resetn <= 1'b0; init_done <= 1'b0; attempts <= 10'd0; stop_ph <= 2'd0; wr_early <= 1'b1;
    end else begin
        bt <= bt + 21'd1;
        case (bs)
        B_RST: begin
            ctl_resetn <= 1'b0; berr <= 16'd0; bbad <= 16'd0; bto <= 1'b0; tw <= 3'd0; bn <= 9'd0; bc <= 3'd0; rn <= 8'd0;
            topq <= 7'd0; top0 <= 7'd0; top1 <= 7'd0; rl <= RL_FIRST; gp <= GP_FIRST;
            run0 <= 7'd0; run1 <= 7'd0; best0 <= 7'd0; best1 <= 7'd0;
`ifdef DDR3_STRESS
            stop_ph <= s_ph;
`endif
            if (bt[8]) begin ctl_resetn <= 1'b1; bt <= 21'd0; bs <= B_CAL; end
        end
        B_CAL: begin
            if (bt[4] && phy_ready) begin bs <= B_TW; bt <= 21'd0; end
            else if (bt[20]) begin bto <= 1'b1; bs <= B_END; end        // 12 ms: write leveling is stuck
        end
        B_TW: begin                     // write the eight training words, 8 pclk each
            bba <= 3'd7; ba13 <= bt[0] ? {10'b0000000001, tw} & 13'h03FF : 13'h0AAA; bdin <= tpat(tw);
            if (bt[2:0] == 3'd0) bop <= ACT;
            if (bt[2:0] == 3'd1) begin bop <= WR; ba13 <= {3'b001, 7'd1, tw}; end
            if (bt[2:0] == 3'd7) begin tw <= tw + 3'd1; if (tw == 3'd7) begin bs <= B_TL; bt <= 21'd0; end end
        end
        B_TL: begin                     // move the gate; the PHY holds the DQS blocks and this clears the FIFOs
            tok0 <= 8'hFF; tok1 <= 8'hFF; tw <= 3'd0;
            if (bt == 21'd0) begin rc_val <= {gp, gp}; rc_load <= 1'b1; end
            if (bt == 21'd56) begin bs <= B_TS; bt <= 21'd0; end
        end
        B_TS: begin                     // READs 0, 1, 2, 4, 5, 8, 15 and 16 pclk after the first, and a WRITE at 10
            bba <= 3'd7; ba13 <= 13'h0AAA;
            if (bt[5:0] == 6'd0) bop <= ACT;
            if (bt[5:0] == 6'd4 || bt[5:0] == 6'd5 || bt[5:0] == 6'd6 || bt[5:0] == 6'd8 || bt[5:0] == 6'd9 ||
                bt[5:0] == 6'd12 || bt[5:0] == 6'd19 || bt[5:0] == 6'd20) begin
                bop <= RD; btv <= 1'b1; ba13 <= {3'b100, 7'd1, tw}; tw <= tw + 3'd1;
            end
            // The same word again. A gate that does not close after the read before it lets a strobe of this write through.
            if (bt[5:0] == 6'd14) begin bop <= WR; ba13 <= {3'b000, 7'd1, 3'd0}; bdin <= tpat(3'd0); end
            if (bt[5:0] == 6'd26) begin bop <= PRE; ba13 <= 13'h0400; end
            if (bt[5:0] == 6'd40) begin bs <= B_TC; bt <= 21'd0; end
        end
        B_TC: begin
            case (bt[1:0])
            2'd0: begin tv0 <= |tok0; tv1 <= |tok1; ts0 <= first(tok0); ts1 <= first(tok1); end
            2'd1: begin
                run0 <= tv0 ? nrun0 : 7'd0; run1 <= tv1 ? nrun1 : 7'd0; ls0 <= ts0; ls1 <= ts1;
                if (tv0 && nrun0 > best0) begin best0 <= nrun0; end0 <= gp; bs0 <= ts0; end
                if (tv1 && nrun1 > best1) begin best1 <= nrun1; end1 <= gp; bs1 <= ts1; end
            end
            default: begin
                bt <= 21'd0; gp <= gp + 7'd1; bs <= (gp == GP_LAST) ? B_TE : B_TL;
            end
            endcase
        end
        B_TE: begin                     // one latency done: keep it if it is the best so far
            if (bestm > topq) begin
                topq <= bestm; top0 <= best0; top1 <= best1; top_rc <= {ctr1, ctr0}; top_slot <= {bs1, bs0}; top_rl <= rl;
            end
            run0 <= 7'd0; run1 <= 7'd0; best0 <= 7'd0; best1 <= 7'd0; gp <= GP_FIRST; bt <= 21'd0;
            rl <= rl + 2'd1;
            bs <= (rl == 2'd3) ? B_TF : B_TL;
        end
        B_TF: begin
            {slot1, slot0} <= top_slot; rl <= top_rl; rc_val <= top_rc;
            if (bt == 21'd0) rc_load <= 1'b1;
            if (topq == 7'd0) begin berr <= 16'hFFFF; bs <= B_END; end       // no position is right for both lanes
            else if (bt == 21'd56) begin bs <= B_WR; bt <= 21'd0; end
        end
        B_WR: begin                     // self test writes, 8 pclk each
            bc <= bc + 3'd1; bba <= bn[2:0]; ba13 <= brow;
            bdin <= bpat(bn[7:0], bn[8]); bbe <= bn[8] ? bmask(bn[7:0]) : 2'b11;
            if (bc == 3'd0) bop <= ACT;
            if (bc == 3'd1) begin bop <= WR; ba13 <= {3'b001, bcol}; end
            if (bc == 3'd7) begin bn <= bn + 9'd1; if (&bn) begin bs <= B_RD; bc <= 3'd0; end end
        end
        B_RD: begin                     // ACT n, ACT n+1, READ n, READ n+1
            bc <= {1'b0, bc[1:0] + 2'd1}; bba <= bn[2:0]; ba13 <= bc[1] ? {3'b101, bcol} : brow;
            bop <= bc[1] ? RD : ACT; btv <= bc[1];
            bn[0] <= ~bn[0];
            if (bc[1:0] == 2'd3) begin bn <= bn + 9'd1; if (&bn[7:0]) begin bs <= B_DR; bt <= 21'd0; end end
        end
        B_DR: if (bt[4]) bs <= B_END;
        B_END: begin
            bt <= 21'd0;
`ifdef DDR3_STRESS
            if (!s_done) begin
                if (bto) s_to[s_ph] <= s_to[s_ph] + 8'd1;
                if (bto || berr != 16'd0) s_fail[s_ph] <= s_fail[s_ph] + 8'd1;
                if (!bto && {1'b0, topq} < s_min) s_min <= {1'b0, topq};
                s_bad <= s_bad | bbad;
                s_n <= s_n + 8'd1;
                if (s_n == LOOPS - 8'd1) begin s_n <= 8'd0; s_ph <= s_ph + 2'd1; if (&s_ph) s_done <= 1'b1; end
                bs <= B_RST;
            end
`else
            // The second VRAM byte is in time only with rl 0 or 1: look for a clock phase that gives it before taking a later one.
            if (!bto && berr == 16'd0 && (!top_rl[1] || attempts[4])) begin init_done <= 1'b1; bs <= B_RUN; end
            else begin
                attempts <= (&attempts) ? attempts : attempts + 10'd1;
                {stop_ph, wr_early} <= {stop_ph, wr_early} - 3'd1;
                bs <= B_RST;
            end
`endif
        end
        default: ;                      // B_RUN
        endcase
    end
end

// ---------------------------------------------------------------- run: scheduler
localparam [2:0] V1 = 3'd0, V2 = 3'd1, ROM = 3'd2, WRAM = 3'd3, BSR = 3'd4, ARAM = 3'd5;
reg [2:0] rop, rix;                     // the command of this pclk and its client
reg [5:0] p = 6'd0;                     // waiting for its ACT
reg [5:0] o = 6'd0;                     // bank open, waiting for its READ or WRITE
reg [5:0] bz = 6'h3F;                   // bank closed and ready for ACT
reg [2:0] bw[0:5];                      // pclk until then
reg [2:0] cq = NOP, cqi = 3'd0;         // the last command and its client
reg [1:0] wrt = 2'd0;                   // no READ for so long after a WRITE
reg       rdt = 1'b0;                   // no WRITE right after a READ
reg [3:0] rfc = 4'd0;                   // refresh running
reg rd_ok = 1'b1, act_ok = 1'b1;        // wrt == 0, rfc == 0
reg [3:0] owed = 4'd0;                  // refreshes due (up to 8 may be postponed)
reg [9:0] rtim = 10'd0;
reg [5:0] dcnt = 6'd63, ccnt = 6'd63, acnt = 6'd63;     // pclk since the last strobe
reg rs = 1'b0, ws = 1'b0, bsr = 1'b0;
reg [7:0] forced = 8'd0;
reg clr = 1'b0;                         // a game starts: the statistics begin again
reg dot_q = 1'b0;
reg rom_done = 1'b0, wram_done = 1'b0, bsram_done = 1'b0;
// The acks change two pclk before an mclk edge, never at one: mclk lags pclk by a few ns.
reg [8:0] rsh = 9'd0;                   // the READ for the ROM, so many pclk ago
always @(posedge pclk) if (mph == 2'd1) begin
    rom_soon <= |rsh[8:6];
    rom_req_ack <= rom_done; wram_req_ack <= wram_done; bsram_req_ack <= bsram_done;
end


// VRAM requests: a new address, or the start of a write
reg vs = 1'b0, vrd = 1'b0;              // vs: the registers below were just loaded
reg [14:0] va1 = 15'd0, va2 = 15'd0, vl1 = 15'h7FFF, vl2 = 15'h7FFF;
reg  [7:0] vd1 = 8'd0, vd2 = 8'd0, vld1 = 8'd0, vld2 = 8'd0;
reg vw1 = 1'b0, vw2 = 1'b0, vlw1 = 1'b0, vlw2 = 1'b0;
// DMA data comes from the ROM, WRAM or save RAM of the same bus cycle and may not be there yet when the write strobe starts: a write is
// taken one mclk into its strobe or later, once no ROM or WRAM read is running (the data is at least 2 pclk old then). The strobe lasts 3 mclk at least.
wire src_ok = rom_req == rom_req_ack && wram_req == wram_req_ack && bsram_req == bsram_req_ack;
reg vlost = 1'b0 /* synthesis syn_preserve = 1 */;                       // a write strobe ended before its write was taken
reg vo1 = 1'b0, vo2 = 1'b0;             // a write strobe was seen and its write has not been taken
reg vskip = 1'b0;
reg vq1 = 1'b0, vq2 = 1'b0;             // strobe already seen one mclk ago
reg vt1 = 1'b0, vt2 = 1'b0;             // the write of this strobe has been taken
reg alw = 1'b0;                         // the ARAM request is a write
// Reads or writes, by client. All addresses and data stay as they are until the access has been issued.
wire [5:0] we = {alw, bsram_we, wram_we, rom_we, vlw2, vlw1};
// While the PPU does not fetch, its address is the one of the CPU port. Such a read is used 7 mclk later at the earliest, and only
// after a write to VMADD, so it lets the reads of the audio RAM and the ROM go first. They come right behind every VRAM write.
reg vlz = 1'b0, vhold = 1'b0;
always @(posedge pclk) vhold <= vlz && (((p[5] || o[5]) && !we[5]) || ((p[2] || o[2]) && !we[2]));
// Such a read that is still waiting for its ACT gives way to whatever comes next: the first fetch of a line must not wait behind it.
wire vdrop = vhold && !o[0] && !o[1] && !(p[0] && vlw1) && !(p[1] && vlw2);
wire v1n = vs && ((vrd && va1 != vl1) || (vw1 && !vt1));
wire v2n = vs && ((vrd && va2 != vl2) || (vw2 && !vt2));
always @(posedge pclk) begin
    vs <= 1'b0;
    // Nor in the mclk after a request: the next one is at least two away, and the free command slot is for the others.
    if (v1n || v2n) vskip <= 1'b1; else if (mph == 2'd3) vskip <= 1'b0;
    if (mph == 2'd2 && !vskip && ((!p[0] && !p[1]) || vdrop) && !((o[0] || o[1]) && (cq == WR || wrt != 2'd0 || vhold))) begin     // 1 pclk before the mclk edge, not while one waits:
                                                                    // a write must not meet the open row of a read that is held back
        vs <= init_done; vrd <= !vram_oe_n; vlz <= vram_idle;
        va1 <= vram1_addr; vd1 <= vram1_din; vw1 <= !vram1_we_n && vq1 && src_ok;
        va2 <= vram2_addr; vd2 <= vram2_din; vw2 <= !vram2_we_n && vq2 && src_ok;
    end
    // A pause takes the strobe away and it comes back afterwards: that is no loss, and no second write.
    vlost <= mph == 2'd2 && run && ((vram1_we_n && vo1) || (vram2_we_n && vo2));
    if (vt1 || (mph == 2'd2 && run && vram1_we_n)) vo1 <= 1'b0; else if (mph == 2'd2 && !vram1_we_n) vo1 <= 1'b1;
    if (vt2 || (mph == 2'd2 && run && vram2_we_n)) vo2 <= 1'b0; else if (mph == 2'd2 && !vram2_we_n) vo2 <= 1'b1;
    if (mph == 2'd2) begin
        vq1 <= !vram1_we_n; vq2 <= !vram2_we_n;
        if (vram1_we_n && run) vt1 <= 1'b0;
        if (vram2_we_n && run) vt2 <= 1'b0;
    end
    if (v1n) begin vl1 <= va1; vld1 <= vd1; vlw1 <= vw1; if (vw1) vt1 <= 1'b1; end
    if (v2n) begin vl2 <= va2; vld2 <= vd2; vlw2 <= vw2; if (vw2) vt2 <= 1'b1; end
end
// Audio RAM requests, taken the same way. A slot lasts 5 or 6 mclk and its address is stable one mclk after it starts: the data
// has to be there 16 pclk after P0.
reg avs = 1'b0, ard = 1'b0, awr = 1'b0, at1 = 1'b0, aval = 1'b0, afly = 1'b0;
reg [15:0] aa1 = 16'd0, al = 16'd0;
reg  [7:0] ad1 = 8'd0, ald = 8'd0;
wire an = avs && ((ard && (aa1[15:1] != al[15:1] || !aval)) || (awr && (!at1 || aa1 != al)));
always @(posedge pclk) begin
    avs <= 1'b0;
    if (mph == 2'd2) begin
        if (!p[5] && !o[5]) begin
            avs <= init_done; aa1 <= aram_addr; ad1 <= aram_din;
            ard <= !aram_ce_n && !aram_oe_n; awr <= !aram_ce_n && !aram_we_n;
        end
        if (aram_ce_n || aram_we_n) at1 <= 1'b0;
    end
    if (an) begin al <= aa1; ald <= ad1; alw <= awr; aval <= !awr; if (awr) at1 <= 1'b1; end
    if (an) afly <= 1'b1; else if ((rop == WR && rix == ARAM) || (rv && rg == ARAM)) afly <= 1'b0;
end
// Leave room for the VRAM reads that come one mclk after the start of a dot.
reg dc2 = 1'b0;                         // dcnt is 2
always @(posedge pclk) dc2 <= dcnt == 6'd1 && !(mph == 2'd0 && dot_clk && !dot_q);
wire wr_ok = !rdt && !dc2 && !p[0] && !p[1] && !o[0] && !o[1];
// The others: a write holds up the audio RAM read behind it, and then the next VRAM reads go first as well. So no write from
// shortly before an audio RAM slot begins (acnt 4) until its read is out.
reg slot_near = 1'b0;                   // acnt is 1 to 5
always @(posedge pclk) slot_near <= acnt <= 6'd4;
wire wo_ok = wr_ok && !p[5] && !o[5] && !slot_near;


// What the others would like to do, from registers only: one grant per client. Audio RAM and ROM are the ones in a hurry: both ACTs
// first, then the READs. An audio RAM write can wait for a ROM read.
wire q_aa = p[5] && bz[5] && act_ok;
wire q_ar = p[2] && bz[2] && act_ok;
wire q_ra = o[5] && !we[5] && rd_ok;
wire q_wa = o[5] && we[5] && wr_ok && !((p[2] || o[2]) && !we[2]);
wire q_xr = o[2] && (we[2] ? wo_ok : rd_ok);
wire q_xw = o[3] && (we[3] ? wo_ok : rd_ok);
wire q_xb = o[4] && (we[4] ? wo_ok : rd_ok);
wire q_aw = p[3] && bz[3] && act_ok;
wire q_ab = p[4] && bz[4] && act_ok;
wire n1 = !q_aa && !q_ar, n2 = n1 && !q_ra && !q_wa && !q_xr, n3 = n2 && !q_xw && !q_xb;
wire oa_act = q_aa, oa_xfr = n1 && (q_ra || q_wa);
wire or_act = !q_aa && q_ar, or_xfr = n1 && !q_ra && !q_wa && q_xr;
wire ow_xfr = n2 && q_xw, ow_act = n3 && q_aw;
wire ob_xfr = n2 && !q_xw && q_xb, ob_act = n3 && !q_aw && q_ab;
wire g_a /* synthesis syn_keep = 1 */ = oa_act || oa_xfr;
wire g_r /* synthesis syn_keep = 1 */ = or_act || or_xfr;
wire g_w /* synthesis syn_keep = 1 */ = ow_act || ow_xfr;
wire g_b /* synthesis syn_keep = 1 */ = ob_act || ob_xfr;
reg [2:0] oop, oix;
always @* begin
    oop = (oa_act || or_act || ow_act || ob_act) ? ACT :
          ((oa_xfr && we[5]) || (or_xfr && we[2]) || (ow_xfr && we[3]) || (ob_xfr && we[4])) ? WR :
          (oa_xfr || or_xfr || ow_xfr || ob_xfr) ? RD : NOP;
    oix = g_a ? ARAM : g_w ? WRAM : g_b ? BSR : ROM;
end

// Refresh: after the VRAM reads of this dot and early enough for those of the next one, with the requests of this CPU and APU
// cycle served and the next ones not yet due. A strobe that has not come for a long time (reset, pause) does not count.
reg [5:0] vid = 6'd0;                   // dots since the last picture fetch (reads of the CPU port, as in a DMA to VRAM, do not count)
always @(posedge pclk)
    if (((v1n && !vw1) || (v2n && !vw2)) && !vlz) vid <= 6'd0; else if (dcnt == 6'd1 && !vid[5]) vid <= vid + 6'd1;
// A pause (a wait state, the frame sync) moves the console's requests but not these counters: no refresh from there until
// the next dot, the next CPU cycle and the next APU cycle have begun, unless the pause lasts (no game running).
reg nrf = 1'b0, nrc = 1'b0, nra = 1'b0;
reg [7:0] pcnt = 8'd0;                  // mclk paused
wire halt = mph != 2'd0 && !run;        // 2 pclk after the mclk edge at the earliest
always @(posedge pclk) begin
    if (halt) nrf <= 1'b1; else if (mph == 2'd1 && dcnt == 6'd1) nrf <= 1'b0;
    if (halt) nrc <= 1'b1; else if (ccnt == 6'd1) nrc <= 1'b0;
    if (halt) nra <= 1'b1; else if (acnt == 6'd1) nra <= 1'b0;
    if (mph == 2'd2) pcnt <= run ? 8'd0 : (&pcnt) ? pcnt : pcnt + 8'd1;
end
// A game can leave no room for a long time (DMA to VRAM in forced blanking). Then the CPU or DMA waits for as long as it takes.
// Only in blanking: every wait closes the refresh windows of the picture for a while, and together they would never open again.
reg quiet = 1'b0;                       // else the dots without a read may be the gap before the first fetch of a line
initial hold = 1'b0;
wire act_busy = rfc != 4'd0;
always @(posedge pclk) if (mph == 2'd1) hold <= init_done && quiet && (owed >= 4'd2 || (hold && !(owed == 4'd0 && !act_busy)));
// The top repeats the bus cycle then, which asks for nothing. In blanking only the audio RAM still counts, and one mclk of pause makes its
// next request later, not earlier.
reg rest = 1'b0;
always @(posedge pclk) rest <= hold && quiet && !halt && !afly && (ccnt >= 6'd6 && ccnt <= 6'd19 || &ccnt) && (acnt >= 6'd7 && acnt <= 6'd14 || &acnt);
assign vram_wr_open = (!vram1_we_n && !vt1 && !(vs && vw1)) || (!vram2_we_n && !vt2 && !(vs && vw2));
reg res = 1'b0;
always @(posedge pclk) if (mph == 2'd1) res <= resume;
always @(posedge pclk) if (mph == 2'd1) quiet <= vram_quiet && vid[5];
// A busy picture leaves one pclk per dot, and with bus cycles of 8 mclk the CPU keeps step with the dots: in one of the four alignments that
// pclk is never in the CPU's window, for the whole line. So from two owed refreshes on the CPU does not count any more: it can wait a bus
// cycle, the picture and the sound cannot.
reg cpu_any = 1'b0;
always @(posedge pclk) cpu_any <= owed >= 4'd2;
reg ref_win = 1'b0;                     // registered: looks one pclk ahead
always @(posedge pclk)
    ref_win <= (!(nrf || (nrc && !cpu_any) || nra || halt) || (&pcnt && !res)) && (dcnt >= 6'd3 && dcnt <= 6'd8 || dcnt[5] || quiet) && (cpu_any || ccnt >= 6'd6 && ccnt <= 6'd19 || &ccnt) &&
               (acnt >= 6'd4 && acnt <= 6'd14 || &acnt);
wire ref_force = owed >= 4'd7;
wire ref_go = owed != 4'd0 && (ref_win || (rest && hold) || ref_force) && p == 6'd0 && o == 6'd0 && (&bz) && act_ok;

// Right after the PPU signals were taken only a VRAM 1 request can go out: nothing but the operation depends on the comparison.
// Both ACTs first: that way the banks are closed again just in time for a refresh before the next dot.
wire k_a1 = p[0] && bz[0] && act_ok && !vhold;
wire k_a2 = p[1] && bz[1] && act_ok && !vhold;
wire k_x1 = o[0] && !vhold && (we[0] ? !rdt : rd_ok);
wire k_x2 = o[1] && !vhold && (we[1] ? !rdt : rd_ok);
// Kept as they are: else the synthesis makes the address wait for the whole decision about the command.
wire k_v2 /* synthesis syn_keep = 1 */ = !vs && !k_a1 && (k_a2 || !k_x1);        // of the two VRAM clients the second one
wire k_any /* synthesis syn_keep = 1 */ = vs || k_a1 || k_a2 || k_x1 || k_x2;
always @* begin
    rop = oop; rix = oix;
    if (vs) begin rop = (v1n && bz[0] && act_ok) ? ACT : NOP; rix = V1; end
    else if (k_a1) begin rop = ACT; rix = V1; end
    else if (k_a2) begin rop = ACT; rix = V2; end
    else if (k_x1) begin rop = we[0] ? WR : RD; rix = V1; end
    else if (k_x2) begin rop = we[1] ? WR : RD; rix = V2; end
    else if (ref_go) rop = REF;
end

// Row, column, data and byte enables of each client. A client with its bank open gets the column, else the row: what goes out does not
// wait for the operation, and without one it does not matter.
wire [12:0] c1 = vs ? {8'd0, va1[14:10]} : o[0] ? {!we[0], 2'b01, vl1[9:0]} : {8'd0, vl1[14:10]};
wire [12:0] c2 = o[1] ? {!we[1], 2'b01, vl2[9:0]} : {8'd0, vl2[14:10]};
wire [12:0] cr = o[2] ? {!we[2], 2'b01, rom_addr[10:1]} : {1'b0, rom_addr[22:11]};
wire [12:0] cw = o[3] ? {!we[3], 2'b01, wram_addr[10:1]} : {7'd0, wram_addr[16:11]};
wire [12:0] cb = o[4] ? {!we[4], 2'b01, bsram_addr[10:1]} : {4'd0, bsram_addr[19:11]};
wire [12:0] ca = o[5] ? {!we[5], 2'b01, al[10:1]} : {8'd0, al[15:11]};
wire [30:0] xo = ({31{g_a}} & {ca, ald, ald, al[0], ~al[0]}) | ({31{g_r}} & {cr, rom_din, rom_ds}) |
                 ({31{g_w}} & {cw, wram_din, wram_din, wram_addr[0], ~wram_addr[0]}) | ({31{g_b}} & {cb, bsram_din, bsram_ds});
wire [30:0] xv = k_v2 ? {c2, vld2, vld2, 2'b10} : {c1, vld1, vld1, 2'b01};
wire [30:0] xs = k_any ? xv : xo;

always @* begin
    if (!init_done) begin
        op = bop; ba = bba; a = ba13; din = bdin; be = bbe; tag_v = btv; tag = ba13[2:0];
    end else begin
        op = rop; ba = rix; tag = rix; tag_v = rop == RD; {a, din, be} = xs;
    end
end

integer k;
always @(posedge pclk) begin
    rs <= rom_req; ws <= wram_req; bsr <= bsram_req;
    rsh <= {rsh[7:0], init_done && rop == RD && rix == ROM};
    if (mph == 2'd0) dot_q <= dot_clk;
    if (mph == 2'd0 && dot_clk && !dot_q) dcnt <= 6'd1; else if (!(&dcnt)) dcnt <= dcnt + 6'd1;
    if (mph == 2'd3 && sys_ce) ccnt <= 6'd0; else if (!(&ccnt)) ccnt <= ccnt + 6'd1;
    if (mph == 2'd3 && smp_ce) acnt <= 6'd0; else if (!(&acnt)) acnt <= acnt + 6'd1;
    for (k = 0; k < 6; k = k + 1) begin
        if (bw[k] != 3'd0) bw[k] <= bw[k] - 3'd1;
        if (bw[k] == 3'd1 && !o[k] && !(cq != NOP && cqi == k)) bz[k] <= 1'b1;
    end
    // The bank timers are loaded one pclk after the command: they are not in the path of the address comparison.
    cq <= (init_done && (rop == ACT || rop == RD || rop == WR)) ? rop : NOP; cqi <= rix;
    case (cq)
    ACT: bw[cqi] <= 3'd3;                               // next ACT 5 pclk after this one at the earliest
    RD:  if (bw[cqi] < 3'd2) bw[cqi] <= 3'd1;           // 3 pclk later
    WR:  bw[cqi] <= 3'd4;                               // 6 pclk later
    default: ;
    endcase
    if (wrt != 2'd0) wrt <= wrt - 2'd1;
    rdt <= 1'b0;
    if (rfc != 4'd0) rfc <= rfc - 4'd1;
    rd_ok <= !(init_done && rop == WR) && cq != WR && wrt <= 2'd1; act_ok <= !(init_done && rop == REF) && rfc <= 4'd1;
    flush <= rfc == 4'd4 || rfc == 4'd3;        // nothing is on its way now: put the read FIFO pointers back to 0
    if (!init_done) begin
        p <= 6'd0; o <= 6'd0; bz <= 6'h3F; rfc <= 4'd0; owed <= 4'd0; rtim <= 10'd0; forced <= 8'd0; flush <= 1'b0;
        rom_done <= rom_req; wram_done <= wram_req; bsram_done <= bsram_req;
        for (k = 0; k < 6; k = k + 1) bw[k] <= 3'd0;
        wrt <= 2'd0;
    end else begin
        // The rest of a write follows one pclk after the command: not in the path of the scheduler.
        if (cq == WR) begin
            wrt <= 2'd2;
            case (cqi)
                V1: vram1_dout <= vld1;
                V2: vram2_dout <= vld2;
                ROM: rom_done <= rs;
                WRAM: wram_done <= ws;
                BSR: bsram_done <= bsr;
                default: ;
            endcase
        end
        if (v1n) p[0] <= 1'b1;
        if (v2n) p[1] <= 1'b1;
        if (rom_req ^ rs) p[2] <= 1'b1;
        if (wram_req ^ ws) p[3] <= 1'b1;
        if (bsram_req ^ bsr) p[4] <= 1'b1;
        if (an) p[5] <= 1'b1;
        case (rop)
        ACT: begin
            p[rix] <= 1'b0; o[rix] <= 1'b1; bz[rix] <= 1'b0;
        end
        RD: begin o[rix] <= 1'b0; rdt <= 1'b1; end
        WR: begin
            o[rix] <= 1'b0;
        end
        REF: begin rfc <= 4'd9; owed <= owed - 4'd1; if (!ref_win && !rest && !(&forced)) forced <= forced + 8'd1; end
        default: ;
        endcase
        if (clr) forced <= 8'd0;
        rtim <= rtim + 10'd1;
        if (rtim == 10'd670) begin rtim <= 10'd0; owed <= owed + ((rop == REF) ? 4'd0 : (owed == 4'd15) ? 4'd0 : 4'd1); end
        if (rv) case (rg)
            V1: vram1_dout <= d0;
            V2: vram2_dout <= d1;
            ROM: begin rom_dout <= {d1, d0}; rom_done <= rs; end
            WRAM: begin wram_dout <= {d1, d0}; wram_done <= ws; end
            BSR: begin bsram_dout <= {d1, d0}; bsram_done <= bsr; end
            default: begin aram_dout <= {d1, d0}; end
        endcase
    end
end

// ---------------------------------------------------------------- statistics
// Pclk from P0 to the output register, reads and writes: the longest wait, and how many came too late.
reg [7:0] late_v = 8'd0, late_r = 8'd0, late_w = 8'd0, late_a = 8'd0, late_b = 8'd0;
reg [5:0] age_v = 6'd0, age_r = 6'd0, age_w = 6'd0, age_a = 6'd0, max_v = 6'd0, max_r = 6'd0, max_w = 6'd0, max_a = 6'd0;
wire dv = rv && (rg == V1 || rg == V2) && !vlz, dr = rv && rg == ROM, dw = rv && rg == WRAM, da = rv && rg == ARAM;
reg [7:0] lost_n = 8'd0;
always @(posedge pclk) begin
    clr <= stat_clr;
    age_v <= (v1n | v2n) ? 6'd1 : (&age_v) ? age_v : age_v + 6'd1;
    age_r <= (rom_req ^ rs) ? 6'd2 : (&age_r) ? age_r : age_r + 6'd1;
    age_w <= (wram_req ^ ws) ? 6'd2 : (&age_w) ? age_w : age_w + 6'd1;
    age_a <= an ? 6'd1 : (&age_a) ? age_a : age_a + 6'd1;
    if (clr || !init_done) begin
        lost_n <= 8'd0; late_v <= 8'd0; late_r <= 8'd0; late_w <= 8'd0; late_a <= 8'd0; max_v <= 6'd0; max_r <= 6'd0; max_w <= 6'd0; max_a <= 6'd0;
    end else begin
        if (dv && age_v > max_v) max_v <= age_v;
        if (vlost && !(&lost_n)) lost_n <= lost_n + 8'd1;
        if (dv && age_v > 6'd11 && !(&late_v)) late_v <= late_v + 8'd1;
        if (dr) begin if (age_r > max_r) max_r <= age_r; if (age_r > 6'd17 && !(&late_r)) late_r <= late_r + 8'd1; end
        if (dw) begin if (age_w > max_w) max_w <= age_w; if (age_w > 6'd25 && !(&late_w)) late_w <= late_w + 8'd1; end
        if (da && age_a > max_a) max_a <= age_a;
        if (mph == 2'd3 && smp_ce && afly && !(&late_a)) late_a <= late_a + 8'd1;     // slot over, access not done
    end
end

`ifdef DDR3_STRESS
assign dbg_done = s_done;
always @(posedge pclk) dbg_rows <= {
    s_fail[0], s_to[0], s_fail[1], s_to[1], s_fail[2], s_to[2], s_fail[3], s_to[3],
    2'd0, top_rc, {top_rl, top_slot}, s_min, 1'b0, top1, 1'b0, top0, wstep };
`elsif DDR3_TRACE
// The 18 commands up to the READ of the first audio RAM (or VRAM: DDR3_TRACE_V) access that took too long, oldest first, 6 bits each:
// {op, client}. Rows 2 to 8, after 4 bits with the age. Row 1: refreshes owed then, in place of the attempts, and the mclk since the last pause (63: long ago).
reg [107:0] hist = 108'd0, snap = 108'd0, trc = 108'd0;
reg [5:0] sp = 6'd63, trc_sp = 6'd0;
always @(posedge pclk) if (mph == 2'd2) sp <= !run ? 6'd0 : (&sp) ? sp : sp + 6'd1;
reg [3:0] trc_age = 4'd0, trc_owed = 4'd0; reg trc_v = 1'b0, clr2 = 1'b0, vs_q = 1'b0;
`ifdef DDR3_TRACE_V
wire trc_rd = cq == RD && (cqi == V1 || cqi == V2), trc_hit = dv && age_v > 6'd11;
wire [5:0] trc_a = age_v;
`else
wire trc_rd = cq == RD && cqi == ARAM, trc_hit = da && age_a > 6'd15;
wire [5:0] trc_a = age_a;
`endif
always @(posedge pclk) begin
    clr2 <= clr;
    hist <= {hist[101:0], (rfc == 4'd9) ? 6'b001000 : (cq == NOP) ? (vs_q ? 6'b111001 : 6'b111000) : {cq, cqi}};
    vs_q <= vs;
    if (trc_rd) snap <= hist;
    if (clr2) trc_v <= 1'b0; else if (trc_hit && !trc_v) begin trc_v <= 1'b1; trc <= snap; trc_age <= trc_a[3:0]; trc_sp <= sp; trc_owed <= owed; end
end
assign dbg_done = init_done;
always @(posedge pclk) dbg_rows <= {init_done, wr_early, stop_ph, trc_owed, quiet, trc_v, trc_sp, trc_age, trc};
`else
assign dbg_done = init_done;
always @(posedge pclk) dbg_rows <= {
    init_done, wr_early, stop_ph, attempts[3:0], forced,
    lost_n, 8'd0,
    top_rl, top_slot, 1'b0, topq,
    wstep,
    late_v, 2'd0, max_v, late_r, 2'd0, max_r, late_w, 2'd0, max_w, late_a, 2'd0, max_a };
`endif

reg [1:0] rdy_s = 2'd0;
always @(posedge mclk) rdy_s <= {rdy_s[0], init_done};
`ifdef DDR3_STRESS
assign ready = pll_lock;                // keeps the Companion connected while the stress test runs; no game can run
`else
assign ready = rdy_s[1];
`endif
endmodule
