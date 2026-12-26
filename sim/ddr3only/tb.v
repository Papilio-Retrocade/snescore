`timescale 1ps/1ps
module ddr3only_pll(input clkin, output reg clkout=0, output reg clkoutd=0, output lock);
 assign lock=1; always begin #1447 clkout=1; #1447 clkout=0; end
 integer n=0; reg d=0; always @(posedge clkout) begin n<=(n+1)%4; if(n==0) d<=1; if(n==2) d<=0; end always @(d) clkoutd<=#300 d; 
endmodule
module tb; reg busy=0; integer LEN=0, WS=3; initial begin busy=$test$plusargs("BUSY"); if(!$value$plusargs("LEN=%d",LEN)) LEN=0; end integer PHI=0; initial if(!$value$plusargs("PHI=%d",PHI)) PHI=0; reg ena = 1'b1; reg cw=0, rep=0; wire cwn; integer cc=0,len=6; reg qold=0; integer mode=0; initial if($test$plusargs("QOLD")) qold=1; wire qt = qold || mode==2; reg fs=0; reg [3:0] fsd=0; integer FP=900; initial if(!$value$plusargs("FP=%d",FP)) FP=900; integer fsc=0, fsl=300; reg rsm_en=1; wire rsm = rsm_en && !fs && |fsd; wire idl; reg [1:0] alt=0; reg clk27=0,rn=0; always #18518 clk27=~clk27; wire pclk,mclk,lk,rdy;
 wire [15:0] dq; wire [1:0] dqs; wire [13:0] A; wire [2:0] BA; wire nWE,nRAS,nCAS,CK,nRST,CKE,ODT; wire [1:0] DM;
 wire [15:0] #(`TDLY) dqx = 16'bz;
 wire [1:0] dqsn=~dqs;
 reg [22:1] ra=0; reg [15:0] rd=0; reg rq=0,rwe=0; wire [15:0] rq_d; wire rak;
 reg [16:0] wa=0; reg [7:0] wd=0; reg wq=0,wwe=0; wire [15:0] wq_d; wire wak;
 reg [15:0] aa=0; reg [7:0] ad=0; reg ace=1,aoe=1,awe=1,oe=0; wire [15:0] aq_d;
 reg [14:0] v1a=0,v2a=0; reg [7:0] v1d=0,v2d=0; reg v1w=1,v2w=1; wire [7:0] v1o,v2o;
 reg dck=0; reg dot=0,sys=0,smp=0; wire [127:0] rows;
 sdram_snes_ddr3only dut(.DDR3_DQ(dq),.DDR3_DQS(dqs),.DDR3_A(A),.DDR3_BA(BA),.DDR3_nWE(nWE),.DDR3_nRAS(nRAS),.DDR3_nCAS(nCAS),.DDR3_CK(CK),.DDR3_nRESET(nRST),.DDR3_CKE(CKE),.DDR3_ODT(ODT),.DDR3_DM(DM),
  .clk27(clk27),.pclk(pclk),.mclk(mclk),.pll_lock(lk),.resetn(rn),.dot_clk(dck),.sys_ce(sys),.smp_ce(smp),
  .rom_addr(ra),.rom_din(rd),.rom_dout(rq_d),.rom_req(rq),.rom_req_ack(rak),.rom_we(rwe),.rom_ds(2'b11),
  .wram_addr(wa),.wram_din(wd),.wram_dout(wq_d),.wram_req(wq),.wram_req_ack(wak),.wram_we(wwe),
  .bsram_addr(20'd0),.bsram_din(16'd0),.bsram_ds(2'd0),.bsram_req(1'b0),.bsram_we(1'b0),
  .aram_addr(aa),.aram_din(ad),.aram_dout(aq_d),.aram_ce_n(ace),.aram_oe_n(aoe),.aram_we_n(awe),
  .vram1_addr(v1a),.vram1_din(v1d),.vram1_dout(v1o),.vram_oe_n(oe & ena),.vram_idle(idl),.vram_quiet(qt),.run(ena),.resume(rsm),.vram1_we_n(v1w | ~ena),
  .vram2_addr(v2a),.vram2_din(v2d),.vram2_dout(v2o),.vram2_we_n(v2w | ~ena),.stat_clr(1'b0),.dbg_rows(rows),.ready(rdy));




 // shadow memories, small address sets
 reg [15:0] R[0:1023]; reg [7:0] W[0:1023], AR[0:1023], V1[0:1023], V2[0:1023];
 function [22:1] fr(input [9:0] n); fr={n,n,n[1:0]}; endfunction
 function [16:0] fw(input [9:0] n); fw={n[6:0],n}; endfunction
 function [15:0] fa(input [9:0] n); fa={n[5:0],n}; endfunction
 function [14:0] fv(input [9:0] n); fv={n[4:0],n}; endfunction
 integer i,ev=0,er=0,ew=0,ea=0,nv=0,nr=0,nw=0,na=0; integer CPU=6;
 
 // loader-like fill through the real ports
 task fill; for(i=0;i<1024;i=i+1) begin @(posedge mclk); #1000 ra=fr(i);rd=i*40503+7;R[i]=i*40503+7;rwe=1;rq=~rq; wa=fw(i);wd=i*91+3;W[i]=i*91+3;wwe=1;wq=~wq; aa=fa(i);ad=i*57+9;AR[i]=i*57+9;ace=0;aoe=1;awe=0;oe=1;
   v1a=fv(i);v1d=i*13+1;V1[i]=i*13+1;v1w=0; v2a=fv(i);v2d=i*29+5;V2[i]=i*29+5;v2w=0; repeat(12) @(posedge mclk); #1000 v1w=1;v2w=1;awe=1;ace=1; repeat(2) @(posedge mclk); end oe=0; endtask
 reg [9:0] vn1,vn2,rnn,wn,an,vl1=0,vl2=0,rl_=0,wl_=0,al_=0; reg vr1=0,vr2=0,rr=0,wr_=0,ar=0; integer tov=1000, dc=0,ac=0,alen=5,dlen=4,line=0;
 reg run=0;
 // PPU: strobe high in the last mclk of a dot; addresses register one mclk later; data taken at the next strobe edge
 always @(posedge mclk) if(run && ena) begin
   tov = mode==2 ? 0 : tov+1; dot<=#1000 (dc==dlen-2); if(dc==dlen-1) dck<=#1000 1; if(dc==1) dck<=#1000 0;
   if(dc==dlen-1) begin dc<=0; line=line+1; dlen=(line%341==323||line%341==327)?6:4;
     if(vr1&&tov>300) begin nv=nv+1; if(v1o!==V1[vl1]) begin ev=ev+1; if(ev<6) $display("%0t V1 %h got %h want %h",$time,vl1,v1o,V1[vl1]); end end
     if(vr2&&tov>300) begin nv=nv+1; if(v2o!==V2[vl2]) begin ev=ev+1; if(ev<6) $display("%0t V2 %h got %h want %h",$time,vl2,v2o,V2[vl2]); end end end
   else dc<=dc+1;
   if(dot && mode!=2) begin vn1=$random; vn2=(mode==1)?$random:vn1; if(busy ? (line%341)>324 : (line%100)<45) begin vn1=vl1; vn2=vl2; end vr1=(vn1!=vl1); vr2=(vn2!=vl2);
     v1a<=#1000 'bx; v2a<=#1000 'bx; v1a<=#`TPPU fv(vn1); vl1=vn1; v2a<=#`TPPU fv(vn2); vl2=vn2; end
   if(mode==2) begin vr1=0;vr2=0; end end
 // CPU: every len mclk a ROM read and/or a WRAM access
 always @(posedge mclk) if(run && cw) begin cc<=0; rep=1; sys<=#1000 0; end else if(run && ena) begin
   sys<=#1000 (cc==len-2);
   if(cc==len-1) begin cc<=0; rep=0;
     if(rr) begin nr=nr+1; if(rq_d!==R[rl_]||rak!=rq) begin er=er+1; if(er<6) $display("%0t ROM %h got %h want %h ack %b",$time,rl_,rq_d,R[rl_],rak==rq); end end
     if(wr_) begin nw=nw+1; if((wa[0]?wq_d[15:8]:wq_d[7:0])!==W[wl_]||wak!=wq) begin ew=ew+1; if(ew<6) $display("%0t WRAM %h got %h want %h",$time,wl_,wq_d,W[wl_]); end end
     len = (mode==2)?8:LEN!=0?LEN:($random&1)?6:8; end
   else cc<=cc+1;
   if(cc==0 && !rep) begin rr=0; wr_=0; alt=$random;
     if(mode==2?alt[0]:(len==6||$random&1)) begin rnn=$random; if(rnn!=rl_) begin ra<=#1000 fr(rnn); rwe<=#1000 0; rq<=#1000 ~rq; rl_=rnn; rr=1; end end
     if(len==8 && !(mode==2&&alt[0])) begin wn=$random; if(wn!=wl_) begin wl_=wn; wa<=#1000 fw(wn); if($random&3) begin wwe<=#1000 1; wd<=#1000 wn+cc+nr; W[wn]=wn+cc+nr; end else begin wwe<=#1000 0; wr_=1; end wq<=#1000 ~wq; end end
   end
   // DMA to VRAM in blank: one byte per 8 mclk
   if(mode!=2) oe<=#1000 0; else if(rep) ; else if(cc==0) begin oe<=#1000 $random; v1a<=#1000 $random; v2a<=#1000 $random; end else if(cc==2) oe<=#1000 1;
   if(mode==2 && cc==3 && !rep) begin vn1=$random; if(nr&1) begin V1[vn1]=nr; v1a<=#1000 fv(vn1); v1d<=#1000 'bx; v1d<=#40000 nr; v1w<=#1000 0; end else begin V2[vn1]=nr; v2a<=#1000 fv(vn1); v2d<=#1000 'bx; v2d<=#40000 nr; v2w<=#1000 0; end end
   if(cc==len-1) begin v1w<=#1000 1; v2w<=#1000 1; end
 end
 // APU
 always @(posedge mclk) if(run && ena) begin
   smp<=#1000 (ac==alen-2);
   if(ac==alen-1) begin ac<=0; if(ar) begin na=na+1; if((aa[0]?aq_d[15:8]:aq_d[7:0])!==AR[al_]) begin ea=ea+1; if(ea<6) $display("%0t ARAM %h got %h want %h",$time,al_,aq_d,AR[al_]); end end
     // the next slot starts here
     alen=($random%4==0)?6:5; ar=0; an=$random; al_=an; aa<=#1000 'bx; aa<=#20000 fa(an); ace<=#1000 0; aoe<=#1000 1; awe<=#1000 1;
     case($random&3) 0: begin awe<=#1000 0; ad<=#1000 an+na; AR[an]=an+na; end 1: ace<=#1000 1; default: begin aoe<=#1000 0; ar=1; end endcase end
   else ac<=ac+1; end
 integer lost=0; always @(posedge pclk) if(dut.vlost&&run) lost=lost+1; assign idl = mode==2||!run; integer ph,sd; integer tr=0; always @(posedge pclk) if(run && dut.rop==3'b001) tr=tr+1;
 task chg(input integer m); begin @(posedge mclk); while(!(ena && v1w && v2w && cc==0)) @(posedge mclk); #500 force qt = qold; repeat(16) @(posedge mclk); while(!(ena && v1w && v2w && cc==0)) @(posedge mclk); #500 mode=m; release qt; if(m!=2 && $test$plusargs("OWE")) begin repeat(200) @(posedge mclk); @(negedge pclk) force dut.owed=4'd5; @(negedge pclk) release dut.owed; end end endtask
 task show; $display("mode %0d: V %0d/%0d R %0d/%0d W %0d/%0d A %0d/%0d | max v %0d r %0d w %0d a %0d late %0d %0d %0d %0d | refresh %0d forced %0d owed %0d lostw %0d",mode,ev,nv,er,nr,ew,nw,ea,na,dut.max_v,dut.max_r,dut.max_w,dut.max_a,dut.late_v,dut.late_r,dut.late_w,dut.late_a,tr,dut.forced,dut.owed,lost); endtask
 initial begin if(!$value$plusargs("PH=%d",ph)) ph=0; if(!$value$plusargs("SEED=%d",sd)) sd=1; sd=$random(sd); force dut.rstcnt=16'hFFFF; force dut.bs=4'd12; force dut.init_done=1'b1; force dut.rl=2'd1; if($test$plusargs("OLD")) force dut.vhold=1'b0; #1000000 rn=1; wait(rdy); $display("%0t ready",$time); #100000 fill; repeat(50) @(posedge mclk); cc=PHI; run=1;
  mode=2; #(64'd7000000000) show; chg(0); #(64'd4000000000) show; chg(1); #(64'd4000000000) show; chg(2); #(64'd4000000000) show; chg(1); #(64'd4000000000) show; hist; $finish; end
`include "probe.v"

integer hn=0, hl=0; always @(posedge mclk) begin if(run && cw && dut.hold) hn=hn+1; end
 initial begin #(64'd22000000000); $display("held %0d mclk",hn); end
// now and then the console is paused for one mclk (wait state)
reg [9:0] lfsr_ = 10'h155; always @(posedge mclk) begin lfsr_ <= {lfsr_[8:0], lfsr_[9]^lfsr_[6]}; ena <= !cwn && !(fsc>=FP || |fsd[2:0]); cw <= cwn; end
assign cwn = run && ena && cc==len-2 && ((lfsr_[3:0]==4'd3 && !busy) || dut.hold || rak!=rq || wak!=wq || dut.vram_wr_open);
// the frame sync: now and then a long pause that ends 4 mclk after its announcement
initial if($test$plusargs("NOSOON")) rsm_en=0;
always @(posedge mclk) if(run) begin fsd<=#1000 {fsd[2:0],fs}; if(fsc==FP) fs<=#1000 1; if(fsc==FP+fsl) begin fs<=#1000 0; fsc<=0; fsl<=300+($random&255); end else fsc<=fsc+1; end


integer oh[0:15]; integer oi; initial for(oi=0;oi<16;oi=oi+1) oh[oi]=0;
always @(posedge pclk) if(run && mode!=2) oh[dut.owed]=oh[dut.owed]+1;
initial if($test$plusargs("QUICK")) begin #(64'd13500000000); show; for(oi=0;oi<16;oi=oi+1) $write("%0d ",oh[oi]); $display(""); $finish; end
endmodule
