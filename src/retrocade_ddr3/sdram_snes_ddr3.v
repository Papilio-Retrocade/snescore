// Fit test wrapper: the sdram_snes port list (src/sdram_cl2_3ch.v) on top of nand2mario's DDR3 controller.
// Every memory port is connected and the controller stays whole, but this is not a working replacement:
//  - one 16-bit access at a time, round robin over seven channels, no SNES schedule
//  - the controller has no byte mask (DM is tied low), so byte writes store the byte in both lanes
//  - requests cross from mclk/fclk to the DDR3 clock with a two-flop synchronizer on the req toggles
//    and sample address/data directly (they are stable long before the toggle arrives)
// The controller does not refresh by itself; this wrapper issues a refresh every 7 us.
`timescale 1ps / 1ps
module sdram_snes_ddr3
(
    // DDR3 side (Tang Primer 20K module)
    inout  [15:0] DDR3_DQ,
    inout  [1:0]  DDR3_DQS,
    output [13:0] DDR3_A,
    output [2:0]  DDR3_BA,
    output DDR3_nWE, DDR3_nRAS, DDR3_nCAS, DDR3_CK, DDR3_nRESET, DDR3_CKE, DDR3_ODT,
    output [1:0] DDR3_DM,

    input             clk27,
    input             clk,
    input             mclk,
    input             clkref,
    input             resetn,

    input      [22:1] rom_addr,
    input      [15:0] rom_din,
    output reg [15:0] rom_dout,
    output reg        rom_done,
    input             rom_gsu,
    input             rom_req,
    output reg        rom_req_ack,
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
    output reg        bsram_done,
    input             bsram_we,
    input             bsram_gsu,

    input      [15:0] aram_addr,
    input       [7:0] aram_din,
    output reg [15:0] aram_dout,
    input             aram_req,
    output reg        aram_req_ack,
    input             aram_we,

    input      [14:0] vram1_addr,
    input       [7:0] vram1_din,
    output reg  [7:0] vram1_dout,
    input             vram1_req,
    output reg        vram1_ack,
    input             vram1_we,

    input      [14:0] vram2_addr,
    input       [7:0] vram2_din,
    output reg  [7:0] vram2_dout,
    input             vram2_req,
    output reg        vram2_ack,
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
    output reg [23:0] total_refresh,

    output wire       ready
);

// ---- DDR3 PLL and controller ----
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
wire [127:0] dout128;
wire [15:0] dout;
wire data_ready, busy, wl_done, rc_done;
wire [7:0] wstep;
wire [1:0] rclkpos;
wire [2:0] rclksel;
wire [63:0] ddr_debug;
wire [12:0] a13;
assign DDR3_A = {1'b0, a13};

ddr3_controller #(.ROW_WIDTH(13), .COL_WIDTH(10)) u_ddr3 (
    .pclk(pclk), .fclk(fclk4), .ck(ckp), .resetn(ddr_resetn & pll_lock),
    .addr(addr), .rd(rd), .wr(wr), .refresh(refresh),
    .din(din), .dout128(dout128), .dout(dout), .data_ready(data_ready), .busy(busy),
    .write_level_done(wl_done), .wstep(wstep),
    .read_calib_done(rc_done), .rclkpos(rclkpos), .rclksel(rclksel),
    .debug(ddr_debug),
    .DDR3_nRESET(DDR3_nRESET), .DDR3_DQ(DDR3_DQ), .DDR3_DQS(DDR3_DQS), .DDR3_A(a13),
    .DDR3_BA(DDR3_BA), .DDR3_nCS(), .DDR3_nWE(DDR3_nWE), .DDR3_nRAS(DDR3_nRAS),
    .DDR3_nCAS(DDR3_nCAS), .DDR3_CK(DDR3_CK), .DDR3_CKE(DDR3_CKE), .DDR3_ODT(DDR3_ODT),
    .DDR3_DM(DDR3_DM)
);

// ---- request synchronizers (toggle protocol, as in sdram_snes) ----
reg [6:0] req_a, req_b;
wire [6:0] req_in = {rv_req, vram2_req, vram1_req, aram_req, bsram_req, wram_req, rom_req};
always @(posedge pclk) begin req_a <= req_in; req_b <= req_a; end
reg [6:0] ack;                  // acknowledged toggles, one per channel

// ---- arbiter ----
localparam S_WAIT = 3'd0, S_ISSUE = 3'd1, S_RUN = 3'd2, S_REF = 3'd3, S_ACK = 3'd4, S_MUX = 3'd5;
reg [2:0] st = S_WAIT;
reg [2:0] ch;
reg [2:0] rr = 3'd0;
reg [9:0] rtimer = 10'd0;
reg refresh_due = 1'b0;
reg [7:0] age;
reg is_rd;
reg got;
reg [15:0] rdat;
reg [6:0] pend;
reg init_done = 1'b0;

always @* pend = req_b ^ ack;

// address, data, write-enable of channel c
function [25:0] ch_addr(input [2:0] c);
    case (c)
        3'd0: ch_addr = {3'd0, 1'b0, rom_addr[22:1]};                  // 4M words
        3'd1: ch_addr = {3'd1, 7'd0, wram_addr[16:1]};
        3'd2: ch_addr = {3'd2, 4'd0, bsram_addr[19:1]};
        3'd3: ch_addr = {3'd3, 8'd0, aram_addr[15:1]};
        3'd4: ch_addr = {3'd4, 8'd0, vram1_addr[14:0]};
        3'd5: ch_addr = {3'd5, 8'd0, vram2_addr[14:0]};
        default: ch_addr = {3'd6, 1'b0, rv_addr[22:1]};
    endcase
endfunction
function [15:0] ch_din(input [2:0] c);
    case (c)
        3'd0: ch_din = rom_din;
        3'd1: ch_din = {wram_din, wram_din};
        3'd2: ch_din = bsram_din;
        3'd3: ch_din = {aram_din, aram_din};
        3'd4: ch_din = {vram1_din, vram1_din};
        3'd5: ch_din = {vram2_din, vram2_din};
        default: ch_din = rv_din;
    endcase
endfunction
function ch_we(input [2:0] c);
    case (c)
        3'd0: ch_we = rom_we;
        3'd1: ch_we = wram_we;
        3'd2: ch_we = bsram_we;
        3'd3: ch_we = aram_we;
        3'd4: ch_we = vram1_we;
        3'd5: ch_we = vram2_we;
        default: ch_we = rv_we;
    endcase
endfunction

// Pipelined round robin: pend_q -> (found_q, pick_q); S_ACK waits two cycles before looking again
reg [6:0] pend_q;
reg [2:0] pick_q;
reg       found_q;
reg [1:0] settle;
wire [13:0] pend2 = {pend_q, pend_q};
wire [6:0] rot = pend2[rr +: 7];
reg [2:0] kfirst;
reg       kany;
integer k;
always @* begin
    kany = 1'b0; kfirst = 3'd0;
    for (k = 6; k >= 0; k = k - 1)
        if (rot[k]) begin kany = 1'b1; kfirst = k; end
end
wire [3:0] psum = {1'b0, rr} + {1'b0, kfirst};
always @(posedge pclk) begin
    pend_q  <= pend;
    found_q <= kany;
    pick_q  <= (psum >= 4'd7) ? (psum - 4'd7) : psum[2:0];
end
wire found = found_q & (settle == 2'd0);
wire [2:0] pick = pick_q;

always @(posedge pclk) begin
    wr <= 1'b0; rd <= 1'b0; refresh <= 1'b0;
    if (!ddr_resetn) begin
        settle <= 2'd0; st <= S_WAIT; ack <= req_b; rtimer <= 10'd0; refresh_due <= 1'b0; init_done <= 1'b0;
        total_refresh <= 24'd0; rom_done <= 1'b0; bsram_done <= 1'b0;
        rom_req_ack <= 1'b0; wram_req_ack <= 1'b0; bsram_req_ack <= 1'b0; aram_req_ack <= 1'b0;
        vram1_ack <= 1'b0; vram2_ack <= 1'b0; rv_req_ack <= 1'b0;
    end else begin
        if (settle != 2'd0) settle <= settle - 2'd1;
        if (rtimer == 10'd700) refresh_due <= 1'b1; else rtimer <= rtimer + 10'd1;
        case (st)
        S_WAIT: if (!busy) begin
            init_done <= wl_done & rc_done;
            if (refresh_due) begin
                refresh <= 1'b1; refresh_due <= 1'b0; rtimer <= 10'd0; total_refresh <= total_refresh + 24'd1;
                st <= S_REF; age <= 8'd0;
            end else if (found && wl_done && rc_done) begin
                ch <= pick; rr <= (pick == 3'd6) ? 3'd0 : pick + 3'd1;
                st <= S_MUX;
            end
        end
        S_MUX: begin                       // channel mux registered first to meet 100 MHz
            addr <= ch_addr(ch); din <= ch_din(ch); is_rd <= !ch_we(ch);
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
            if (age >= 8'd1 && !busy && (!is_rd || got)) st <= S_ACK;
        end
        S_ACK: begin
            settle <= 2'd2;
            ack[ch] <= req_b[ch];
            case (ch)
                3'd0: begin rom_req_ack <= req_b[0]; rom_dout <= rdat; rom_done <= ~rom_done; end
                3'd1: begin wram_req_ack <= req_b[1]; wram_dout <= rdat; end
                3'd2: begin bsram_req_ack <= req_b[2]; bsram_dout <= rdat; bsram_done <= ~bsram_done; end
                3'd3: begin aram_req_ack <= req_b[3]; aram_dout <= rdat; end
                3'd4: begin vram1_ack <= req_b[4]; vram1_dout <= rdat[7:0]; end
                3'd5: begin vram2_ack <= req_b[5]; vram2_dout <= rdat[7:0]; end
                default: begin rv_req_ack <= req_b[6]; rv_dout <= rdat; end
            endcase
            st <= S_WAIT;
        end
        default: st <= S_WAIT;
        endcase
    end
end

assign refreshing = (st == S_REF);
// ph_out gates ready only when the refresh counter wraps (about two minutes), so the placeholder is
// reachable and synthesis keeps it, without changing behaviour in practice.
wire ph_out;
assign ready = init_done & ~(ph_out & (total_refresh == 24'hFFFFFF));

// ---- placeholder for the multi-port controller ----
wire [319:0] port_bits = {
    rom_addr, rom_din, rom_we, rom_ds, rom_gsu, rom_req,
    wram_addr, wram_din, wram_we, wram_req,
    bsram_addr, bsram_din, bsram_ds, bsram_we, bsram_gsu, bsram_req,
    aram_addr, aram_din, aram_we, aram_req,
    vram1_addr, vram1_din, vram1_we, vram1_req,
    vram2_addr, vram2_din, vram2_we, vram2_req,
    vram_pending, rv_addr, rv_din, rv_ds, rv_we, rv_req, clkref,
    wstep, rclkpos, rclksel, ddr_debug[15:0], dout128[31:0], mclk, clk
};
ddr3_fit_placeholder #(.N(1500), .W(320)) placeholder (.clk(pclk), .port_bits(port_bits), .out(ph_out));

endmodule
