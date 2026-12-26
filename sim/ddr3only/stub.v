`timescale 1ps/1ps
// Ideal memory behind the PHY interface, with the read latency found on the board (L = 8), and the bank rules checked in pclk.
module ddr3_phy #(parameter ROW_WIDTH=13, COL_WIDTH=10, BANK_WIDTH=3)(inout [15:0] DDR3_DQ, inout [1:0] DDR3_DQS, output [12:0] DDR3_A, output [2:0] DDR3_BA,
 output DDR3_nRAS,DDR3_nCAS,DDR3_nWE,DDR3_nCS,DDR3_CK,DDR3_CKE,DDR3_nRESET, output [1:0] DDR3_DM, output DDR3_ODT, input pclk,fclk,resetn, input [2:0] op,ba, input [12:0] a, input [15:0] din, input [1:0] be,
 output [127:0] dout128, input flush, output reg ready=1, output write_level_done, output reg [15:0] wstep=0, input [13:0] rc_val, input rc_load,stop_en, input [1:0] stop_ph, input adj_hold,dll_hold,wr_early,ck_inv, output phy_up, input [7:0] dll_off, output [7:0] dll_step, output [63:0] debug);
 reg [15:0] mem[0:(1<<21)-1]; reg [12:0] row[0:7]; reg [7:0] opn=0; integer la[0:7], rdy[0:7]; integer t=0,k,lw=-99,lr=-99,rf=-99,bad=0; reg [15:0] q[0:7];
 function [20:0] ix(input [2:0] b, input [12:0] r, input [9:0] c); ix={b,r[7:0]^{3'd0,r[12:8]},c}; endfunction
 initial for(k=0;k<8;k=k+1) begin la[k]=-99; rdy[k]=-99; q[k]=0; end
 assign dout128={8{q[7]}};
 task err(input [79:0] s); begin bad=bad+1; if(bad<20) $display("%0t RULE %0s op %b ba %0d",$time,s,op,ba); end endtask
 always @(posedge pclk) begin t=t+1; for(k=7;k>0;k=k-1) q[k]<=q[k-1];
  if(op!=7 && t<rf+10) err("REF");
  case(op) 3'b011: begin if(opn[ba]) err("OPEN"); if(t<rdy[ba]) err("ACT"); opn[ba]=1; row[ba]=a; la[ba]=t; end
  3'b101: begin if(!opn[ba]) err("RDCL"); if(t<lw+4) err("WTR"); q[0]<=mem[ix(ba,row[ba],a[9:0])]; opn[ba]=0; rdy[ba]=(t+3>la[ba]+5)?t+3:la[ba]+5; lr=t; end
  3'b100: begin if(!opn[ba]) err("WRCL"); if(t<lr+2) err("RTW"); if(be[0]) mem[ix(ba,row[ba],a[9:0])][7:0]=din[7:0]; if(be[1]) mem[ix(ba,row[ba],a[9:0])][15:8]=din[15:8]; opn[ba]=0; rdy[ba]=t+6; lw=t; end
  3'b001: begin if(opn!=0) err("REFO"); for(k=0;k<8;k=k+1) if(t<rdy[k]) err("REFB"); rf=t; end default:; endcase end
endmodule
