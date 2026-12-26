 // worst cases: what went out in the 26 pclk before a late access
 reg [5:0] hop[0:31]; integer h,cnt=0; integer hr[0:31],ha[0:31],hv[0:31],hw[0:31]; initial for(h=0;h<32;h=h+1) begin hr[h]=0;ha[h]=0;hv[h]=0;hw[h]=0; end
 always @(posedge pclk) if(run) begin for(h=31;h>0;h=h-1) hop[h]=hop[h-1]; hop[0]={dut.rop,dut.rix};
  if(dut.dr) hr[dut.age_r[4:0]]=hr[dut.age_r[4:0]]+1; if(dut.da) ha[dut.age_a[4:0]]=ha[dut.age_a[4:0]]+1; if(dut.dv) hv[dut.age_v[4:0]]=hv[dut.age_v[4:0]]+1; if(dut.dw) hw[dut.age_w[4:0]]=hw[dut.age_w[4:0]]+1;
  if(((dut.dr&&dut.age_r>17)||(dut.da&&dut.age_a>14)||(dut.dv&&dut.age_v>11)) && cnt<24) begin cnt=cnt+1; $write("%0t LATE v%0d r%0d a%0d :",$time,dut.dv?dut.age_v:0,dut.dr?dut.age_r:0,dut.da?dut.age_a:0);
   for(h=27;h>=0;h=h-1) if(hop[h][5:3]==7) $write(" -"); else if(hop[h][5:3]==1) $write(" REF"); else $write(" %s%0d",hop[h][5:3]==3?"A":hop[h][5:3]==5?"r":"w",hop[h][2:0]); $write("\n"); end end
 task hist; for(h=8;h<30;h=h+1) $display("H %0d: v %0d r %0d w %0d a %0d",h,hv[h],hr[h],hw[h],ha[h]); endtask
