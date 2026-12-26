// DDR3 PHY for the Tang Primer 20K module: start-up, write leveling, one command per pclk, pipelined reads and writes.
// From nand2mario's ddr3_controller (ddr3-tang-primer-20k, Apache-2.0, see LICENSE-ddr3-tang-primer-20k), reworked for the
// Papilio Retrocade: every command comes from the user logic, so accesses to different banks can overlap.
//
// Runs at tCK 2.5..3.3 ns with CL6 CWL5 (SNES: 345.6 MHz, 2.894 ns). pclk = CK / 4.
//
// Command timing, in pclk, for commands given on the op port (register edge to register edge, tCK 2.894 ns):
//   ACT -> READ/WRITE same bank  1  (5 tCK)      READ -> WRITE  2      WRITE -> READ  4
//   ACT -> ACT same bank         5  after a read, and 6 after the WRITE command
//   REFRESH -> ACT              10  all banks must be closed: 3 after the last READ, 6 after the last WRITE
module ddr3_phy
#(
    // Main clock frequency, 75Mhz~100Mhz (DDR3 nominal clock 300Mhz~400Mhz)
    parameter         ROW_WIDTH = 13,
    parameter         COL_WIDTH = 10,
    parameter         BANK_WIDTH = 3,

    // Time delays in nCK (tCK=2.5ns for DDR-800, 1.875ns for DDR-1066).
    parameter CAS  = 6,     // CL6: MR0[6,5,4,2] = 0100
    parameter CWL  = 5,     // MR2[5:3] = 000
    parameter MRD  = 8,     // >= 4 cycles, mode register set delay
    parameter MOD  = 12     // 12nCK/15ns, cycles after MRS before any other command
)
(
    // DDR3 side interface
    inout [15:0]      DDR3_DQ,
    inout [1:0]       DDR3_DQS,
    output[ROW_WIDTH-1:0]  DDR3_A,
    output[BANK_WIDTH-1:0] DDR3_BA,

    output            DDR3_nRAS,
    output            DDR3_nCAS,
    output            DDR3_nWE,

    output            DDR3_nCS,     // always 0
    output            DDR3_CK,      // from an OSER8 on the command clock
    output     reg    DDR3_CKE,     
    output            DDR3_nRESET,    // reset pin
    output     [1:0]  DDR3_DM,      // always 0
    output            DDR3_ODT,     // always 1
    
    // System side interface
    input             pclk,         // primary clock (rd, wr, etc), e.g. 100Mhz
    input             fclk,         // fast clock (4*pclk), e.g. 400Mhz
    input             resetn,
    // One command per pclk, taken while ready is high. ACT and REFRESH go out in CK slot 1, READ and WRITE in slot 2, and the
    // address stays for the whole pclk, so one CK of skew between the two HCLK trees does no harm.
    input       [2:0] op,           // {RAS#, CAS#, WE#}: 011 ACT, 101 READ, 100 WRITE, 001 REFRESH, 010 PRECHARGE, 111 none
    input [BANK_WIDTH-1:0] ba,
    input [ROW_WIDTH-1:0]  a,       // READ: A12 = 1 (BL8), WRITE: A12 = 0 (BC4); A10 = 1 closes the bank afterwards
    input      [15:0] din,          // with WRITE: one word, written to column a[9:0]
    input       [1:0] be,           // with WRITE: byte enables
    output    [127:0] dout128,      // slots 0..7 from the top; the wrapper knows from the training when to look at which slot
    input             flush,        // hold the DQS blocks and clear the read FIFOs. No read or write may be on its way.
    output reg        ready = 1'b0, // start-up and write leveling done

    // Write leveling. This is done after mode registers are set.
    output            write_level_done,  // 1 means write leveling is successful for this DQS
    output reg [15:0] wstep,        // write delay steps, 8 bits for each DQS. this is result of write leveling.

    // Read gate for each byte lane: {lane 1, lane 0} x {delay in CK (5 bits), quarter CK (2 bits)}, taken over on rc_load.
    // Pulse rc_load only while idle and give it 16 pclk.
    input      [13:0] rc_val,
    input             rc_load,
    input             stop_en,      // 1: stop fclk while the SERDES reset is released (0 = old behaviour, diagnostic only)
    input       [1:0] stop_ph,      // which of the four fclk edges in a pclk the clock restarts on
    input             adj_hold,     // 1: stop the DQS clocks while calibration changes WSTEP or RCLKSEL
    input             dll_hold,     // 1: keep the DLL step still once the SERDES run
    input             wr_early,     // 1: write data and DQS go out one tCK earlier than CWL5 after a WRITE in slot 3
    input             ck_inv,       // 0: CK rises half a tCK after a command changes, 1: together with it
    output            phy_up,       // DLL locked and SERDES start sequence finished
    input       [7:0] dll_off,      // added to the DLL step used by the DQS blocks (0 except in the reset stress test)
    output      [7:0] dll_step,     // DLL step in use, for debug
    
    output [63:0] debug
);

// More timing parameters
localparam WLMRD= 44;       // Write leveling wait time before DQS pulse
    localparam USEC = 100;      // a microsecond in pclk cycles (pclk <= 100 MHz)

// Wait until DLL locked to do anything
wire dlllock;
wire rst_lock_n;                // released only after the SERDES start sequence below
reg resetn_delay;
assign DDR3_nRESET = rst_lock_n & resetn_delay;

// SERDES start sequence.
// Every OSER8/OSER8_MEM/IDES8_MEM/DQS block has its own divide-by-4 counter on fclk that starts when its RESET
// is released. The release crosses the chip on a long net and cannot meet recovery at 2.5 ns, so with a running
// fclk some blocks start one edge later than others, and which ones depends on placement and luck. Stop fclk,
// release RESET everywhere, then restart fclk: all counters start on the same edge.
// The DDR3 pins sit on two HCLK trees (banks 4/5 and 6/7), so there is one clock gate for each tree.
reg [1:0] lock_s = 2'b00;
reg [7:0] sq = 8'd0;
reg phy_run = 1'b0;
reg serdes_rst = 1'b1 /* synthesis syn_keep=1 */;
reg stop_p = 1'b0;
always @(posedge pclk) begin
    lock_s <= {lock_s[0], resetn & dlllock};
    if (!lock_s[1]) begin
        sq <= 8'd0; phy_run <= 1'b0; serdes_rst <= 1'b1; stop_p <= 1'b0;
    end else if (!phy_run) begin
        sq <= sq + 8'd1;
        if (sq == 8'd32)  stop_p <= stop_en;
        if (sq == 8'd64)  serdes_rst <= 1'b0;
        if (sq == 8'd96)  stop_p <= 1'b0;
        if (sq == 8'd128) phy_run <= 1'b1;
    end
end
assign rst_lock_n = phy_run;
assign phy_up = phy_run;

reg [3:0] stop_sr = 4'd0;
// The selected phase goes through its own four registers on the way to each gate. Both gates must stop and restart on the
// same fclk edge: one edge apart, the address bits on banks 6/7 are a clock off (A7 turns on write leveling) and nothing
// works. See the multicycle constraints in snestang.sdc.
reg stop_m = 1'b0;
reg [2:0] stop_mb = 3'd0 /* synthesis syn_preserve=1 */;
reg [2:0] stop_ml = 3'd0 /* synthesis syn_preserve=1 */;
reg stop_b = 1'b0 /* synthesis syn_preserve=1 */;
reg stop_l = 1'b0 /* synthesis syn_preserve=1 */;
always @(posedge fclk) begin
    stop_sr <= {stop_sr[2:0], stop_p};
    stop_m  <= stop_sr[stop_ph];
    stop_mb <= {stop_mb[1:0], stop_m};
    stop_ml <= {stop_ml[1:0], stop_m};
    stop_b  <= stop_mb[2];
    stop_l  <= stop_ml[2];
end
wire fclk_b, fclk_l;
DHCEN u_gate_b (.CLKIN(fclk), .CE(stop_b), .CLKOUT(fclk_b));    // banks 4/5: DQ, DQS, DM, commands, BA, rest of A
DHCEN u_gate_l (.CLKIN(fclk), .CE(stop_l), .CLKOUT(fclk_l));    // banks 6/7: A0 A3 A4 A5 A7 A9 A11
localparam [15:0] A_LEFT = 16'b0000_1010_1011_1001;
assign DDR3_ODT = 1'b1;     // Use dynamic ODT

// Tri-state DQ inout signals (double DDR3_CK speed)
reg [15:0] dq_out [7:0];    // DQ output data
reg [0:3] dq_oen;           // out_enable_n for dq_out[1:0], [3:2], [5:4], [7:6]
wire [15:0] dq_in [7:0];    // DQ input data
reg [0:7] dqs_out;          // DQS output
reg [0:3] dqs_oen;          // out_enable_n for dqs_out[1:0], [3:2], [5:4], [7:6]
reg [0:7] dm_out[0:1];       // [byte lane]
reg wr1 = 1'b0, wr2 = 1'b0;
reg [1:0] wcol1, wcol2, wbe1, wbe2;
reg [15:0] wd1, wd2;
integer l;

// Bit lengths
typedef logic [7:0] BYTE;
typedef logic [3:0] NIB;
typedef logic [4:0] FIVEB;

// Output signals
reg nRAS[3:0], nCAS[3:0], nWE[3:0];
reg [ROW_WIDTH-1:0] A;
reg [2:0] BA;
assign DDR3_nCS = 1'b0;

assign dout128 = {dq_in[0], dq_in[1], dq_in[2], dq_in[3], dq_in[4], dq_in[5], dq_in[6], dq_in[7]};
// Our main FSM state
reg [3:0] state;                   
localparam RST_WAIT = 4'd0;
localparam CKE_WAIT = 4'b1;
localparam CONFIG = 4'd2;
localparam ZQCL = 4'd3;
localparam RUN = 4'd4;
localparam WRITE_LEVELING = 4'd8;
reg [4:0] cycle;        // step within operation (config/read/write) 
assign debug = {60'd0, state};
reg tick;               // pulse after tick_counter cycles
reg [16:0] tick_counter = 17'd50_000;   

// RAS# CAS# WE#
localparam CMD_SetModeReg=3'b000;
localparam CMD_AutoRefresh=3'b001;
localparam CMD_PreCharge=3'b010;
localparam CMD_BankActivate=3'b011;
localparam CMD_Write=3'b100;
localparam CMD_Read=3'b101;
localparam CMD_ZQCL=3'b110;
localparam CMD_NOP=3'b111;

// Mode registers are {BA[2:0], A[12:0]}, total 16 bits
localparam [1:0] M_BL = 2'b01;      // burst length BC4 or 8 on the fly
localparam [3:0] M_CAS = 4'b0100;   // 6 cycles
localparam [2:0] M_CWL = 3'b000;    // 5 cycles
localparam [2:0] M_WR = 3'b010;     // 6 cycles
localparam M_DLLReset = 1'b1;
localparam M_RTT_NOM = 3'b000;      // Disabled, RTT_NOM is only needed for multi-rank systems
localparam M_RTT_WR = 2'b01;        // RTT_WR = 60ohm (2: 120ohm)
localparam M_RTT_WR_off = 2'b00;    //
localparam M_DRIVE = 2'b00;         // 00: low drive strength, 01: high
localparam M_AL = 2'b0;             // AL=0
wire [15:0] MR0 = 
//15 14 13 12    11 10 9   8           7     6 5 4       3     2         1 0
  {3'b000, 1'b0, M_WR,     M_DLLReset, 1'b0, M_CAS[3:1], 1'b0, M_CAS[0], M_BL};
wire [15:0] MR1 = 
//15 14 13 12:10 9             8 7   6             5           4 3   2             1           0   
  {3'b001, 3'b0, M_RTT_NOM[2], 2'b0, M_RTT_NOM[1], M_DRIVE[1], M_AL, M_RTT_NOM[0], M_DRIVE[0], 1'b0};
wire [15:0] MR2 =
//15 14 13 12 11 10 9          8 7 6 5 4 3  2 1 0
  {3'b010, 2'b0, M_RTT_WR_off, 3'b0, M_CWL, 3'b0};
wire [15:0] MR2_RTT_WR =        // Dynamic ODT is applied after write leveling
  {3'b010, 2'b0, M_RTT_WR,     3'b0, M_CWL, 3'b0};
// We use dynamic ODT because it allows ODT pin to be tied to 1. 
// RTT_WR will be automatically applied when there is a write.
// See: Micron TN-41-13: DDR3 Point-to-Point Design Support
wire [15:0] MR3 = {3'b011, 13'b0};

// Write leveling
reg wlevel_done = 1'b0;
reg [3:0] wlevel_cnt = 3'b0;
assign write_level_done = wlevel_done;

reg [3:0] dqs_read0 = 4'b0, dqs_read1 = 4'b0;
reg dqs_hold = 1'b0;
// WSTEP and RCLKSEL move clocks that feed a divide-by-4 counter in every OSER8_MEM and in the DQS block. Changing them
// with the clock running can glitch it and leave one DQ bit a phase off. Stop the DQS clocks with HOLD around a change.
reg [3:0] adj = 4'd0;
reg [1:0] adj_w = 2'b00;                // write leveling: lanes that need one more step
reg [6:0] gate0 = 7'd0, gate1 = 7'd0;
reg [1:0] wl_ok = 2'b00;
wire [1:0] wl_now = wl_ok | {DDR3_DQ[8], DDR3_DQ[0]};
`ifdef SIM
localparam WLEVEL_COUNT=2;
`else
localparam WLEVEL_COUNT=1;          // test this many times before a wstep passes write leveling
`endif

//
// DDR3 state machine
//
always @(posedge pclk) begin    
  if (rst_lock_n) begin
    cycle <= cycle == 5'd31 ? 5'd31 : cycle + 4'd1;
    tick <= tick_counter == 16'd1;
    tick_counter <= tick_counter == 0 ? 0 : tick_counter - 16'd1;

    // defaults
    {nRAS[0], nCAS[0], nWE[0]} <= CMD_NOP; {nRAS[1], nCAS[1], nWE[1]} <= CMD_NOP;
    {nRAS[2], nCAS[2], nWE[2]} <= CMD_NOP; {nRAS[3], nCAS[3], nWE[3]} <= CMD_NOP;
    dm_out[0] <= 8'hFF; dm_out[1] <= 8'hFF;
    dqs_oen[0:3] <= 4'b1111;
    dq_oen[0:3] <= 4'b1111;
    dqs_hold <= flush;
    if (adj != 4'd0) begin
        adj <= adj - 4'd1;
        dqs_hold <= adj_hold && adj > 4'd8;                 // held for 4 pclk, then 8 pclk to restart
        if (adj == 4'd10) begin
            if (adj_w[0]) wstep[7:0]  <= wstep[7:0]  + 8'd1;
            if (adj_w[1]) wstep[15:8] <= wstep[15:8] + 8'd1;
            if (adj_w == 2'b00) {gate1, gate0} <= rc_val;
        end
        cycle <= cycle;
    end else if (rc_load) begin                 // only while idle
        adj <= 4'd13; adj_w <= 2'b00;
    end else casex ({state, cycle})
        // RESET off after 200 us 
        {RST_WAIT, 5'bxxxxx} : if (tick) begin
            resetn_delay <= 1'b1;
`ifdef SIM
            tick_counter <= 17'd19;
`else
            tick_counter <= 500 * USEC + 20;
`endif
            state <= CKE_WAIT;
        end
        
        // CKE on after 500 us before 
        {CKE_WAIT, 5'bxxxxx} : begin
            if (tick_counter == 16'd15)
                DDR3_CKE <= 1'b1;       // tXPR (120ns) between CKE and MRS
            if (tick) begin
                state <= CONFIG;
                cycle <= 0;
            end
        end

        // Mode Register Config sequence
        //  cycle  //0 \___/ ...___//4 \___/ ... __//8 \___/ ...___//12\___/ ...___//16\___/ ...___//28\___/ ...___/1024+28\___
        //  cmd                    |  MR0  |       |  MR1  |       |  MR2  |       |  MR3  |       | ZQCL  |       | _Next_|
        //                         '---- MRD=4 ----'----  MRD=4 ---'----  MRD=4 ---'-----MOD=12----'--tZQCL+tDLLK--'
        {CONFIG, FIVEB'(0)} : begin
            {nRAS[1], nCAS[1], nWE[1]} <= CMD_SetModeReg;
            {BA, A[12:0]} <= MR2;
        end
        {CONFIG, FIVEB'(MRD/4)} : begin
            {nRAS[1], nCAS[1], nWE[1]} <= CMD_SetModeReg;
            {BA, A[12:0]} <= MR3;
        end
        {CONFIG, FIVEB'(MRD/2)} : begin
            {nRAS[1], nCAS[1], nWE[1]} <= CMD_SetModeReg;
            {BA, A[12:0]} <= MR1;
        end
        {CONFIG, FIVEB'(MRD*3/4)} : begin
            {nRAS[1], nCAS[1], nWE[1]} <= CMD_SetModeReg;
            {BA, A[12:0]} <= MR0;
        end
        {CONFIG, FIVEB'(MRD*3/4+MOD/4+1)} : begin
            {nRAS[1], nCAS[1], nWE[1]} <= CMD_ZQCL;
            A[10] <= 1'b1;            // long ZQ calibration
`ifdef SIM
            tick_counter <= 16'd2;      // 1024 nCK (256 clk), set to 2 for simulation
`else
            tick_counter <= 16'd512 + 2;
`endif
            state <= ZQCL;
        end

        // ZQ calibration
        {ZQCL, 5'bxxxxx} : if (tick) begin
            state <= WRITE_LEVELING;
            cycle <= 0;
        end

        // One command per pclk
        {RUN, 5'bxxxxx}: begin
            if (op[2:1] == 2'b10) {nRAS[2], nCAS[2], nWE[2]} <= op;     // READ, WRITE
            else                  {nRAS[1], nCAS[1], nWE[1]} <= op;
            BA <= ba; A <= a;
        end

        // Write Leveling
        // After tWLDQSEN(25nck), drive DQS low. After tWLMRD (40nCK), pulse DQS, then after tWLO (7.2ns) feedback is provide on prime DQ
        {WRITE_LEVELING, FIVEB'(0)}: begin
            $display("Entering WRITE LEVELING");
            // enter write leveling mode
            {nRAS[1], nCAS[1], nWE[1]} <= CMD_SetModeReg;
            // MR1[9,6,2]=001, RTT_NOM=60ohm, as dynamic ODT is not available in write leveling
            {BA, A[12:0]} <= MR1 | 8'b1000_0100;      // MR1[7] is write-leveling                    
            wlevel_cnt <= 0;
`ifdef SIM
            wstep <= 16'h1818;     // quick start write leveling for simulation
`endif
        end
        {WRITE_LEVELING, FIVEB'(WLMRD/4-1)}, {WRITE_LEVELING, FIVEB'(WLMRD/4+1)},
        {WRITE_LEVELING, FIVEB'(WLMRD/4+2)}, {WRITE_LEVELING, FIVEB'(WLMRD/4+3)},
        {WRITE_LEVELING, FIVEB'(WLMRD/4+4)}, {WRITE_LEVELING, FIVEB'(WLMRD/4+5)}: begin
            dqs_out[0:7] <= 8'b0;               // bring down DQS
            dqs_oen[0:3] <= 4'b0;
        end
        {WRITE_LEVELING, FIVEB'(WLMRD/4)}: begin
            $display("wstep=%d", wstep);
            dqs_out[0:7] <= 8'b1010_1010;       // provide a test pulse
            dqs_oen[0:3] <= 4'b0;                    
        end
        {WRITE_LEVELING, FIVEB'(WLMRD/4+6)}: begin             // SERDES round trip + feedback time tWLO=7.5ns
            dqs_out[0:7] <= 8'b0;
            dqs_oen[0:3] <= 4'b0;

            wl_ok <= wl_now;                    // a lane stays where it first saw CK high
            if (wl_now != 2'b11) begin
                adj <= 4'd13; adj_w <= ~wl_now;
                wlevel_cnt <= 0;
                cycle <= FIVEB'(WLMRD/4-1);    // loop
            end else begin
                wlevel_cnt <= wlevel_cnt + 1'b1;
                // test WLEVEL_COUNT times before we commit
                if (wlevel_cnt == NIB'(WLEVEL_COUNT-1'b1)) begin
                    $display("Write leveling process finished.");
                    wlevel_done <= 1'b1;
                    // Exit write leveling mode
                    {nRAS[1], nCAS[1], nWE[1]} <= CMD_SetModeReg;
                    {BA, A[12:0]} <= MR1;      // A[7] is write-leveling
                end else
                    cycle <= FIVEB'(WLMRD/4-1);
            end     
        end
        {WRITE_LEVELING, FIVEB'((WLMRD+MRD)/4+6)}: begin
            // Turn on dynamic ODT
            {nRAS[1], nCAS[1], nWE[1]} <= CMD_SetModeReg;
            {BA, A[12:0]} <= MR2_RTT_WR;
        end
        {WRITE_LEVELING, FIVEB'((WLMRD+MRD+MOD)/4+6)}: begin
            state <= RUN;                       // the wrapper does the read training
            ready <= 1'b1;
        end

    endcase

    // Write data. The burst covers the four words around the column; DM lets only the wanted one through. The first part goes
    // out one pclk after the WRITE command and the second part after that, so writes can follow each other every pclk.
    wr1 <= state == RUN && op == CMD_Write; wcol1 <= a[1:0]; wd1 <= din; wbe1 <= be;
    wr2 <= wr1; wcol2 <= wcol1; wd2 <= wd1; wbe2 <= wbe1;
    if (wr1 | wr2) begin
        dm_out[0] <= 8'hFF; dm_out[1] <= 8'hFF;
        for (l = 0; l < 2; l = l + 1) begin
            if (wr_early) begin
                if (wr1) begin
                    dm_out[l][5] <= !(wcol1 == 2'd0 && wbe1[l]); dm_out[l][6] <= !(wcol1 == 2'd1 && wbe1[l]);
                    dm_out[l][7] <= !(wcol1 == 2'd2 && wbe1[l]);
                end
                if (wr2) dm_out[l][0] <= !(wcol2 == 2'd3 && wbe2[l]);
            end else begin
                if (wr1) dm_out[l][7] <= !(wcol1 == 2'd0 && wbe1[l]);
                if (wr2) begin
                    dm_out[l][0] <= !(wcol2 == 2'd1 && wbe2[l]); dm_out[l][1] <= !(wcol2 == 2'd2 && wbe2[l]);
                    dm_out[l][2] <= !(wcol2 == 2'd3 && wbe2[l]);
                end
            end
        end
        if (wr_early) begin
            dqs_oen <= {~wr2, 1'b1, ~wr1, ~wr1};           dq_oen <= {~wr2, 1'b1, ~wr1, ~wr1};
            dqs_out <= {wr2, 3'b000, 4'b1010};
        end else begin
            dqs_oen <= {~wr2, ~wr2, 1'b1, ~wr1};           dq_oen <= {~wr2, ~wr2, 1'b1, ~wr1};
            dqs_out <= {wr2, 1'b0, wr2, 1'b0, 4'b0010};
        end
        for (l = 0; l < 4; l = l + 1) dq_out[l] <= wd2;
        for (l = 4; l < 8; l = l + 1) dq_out[l] <= wd1;
    end
  end else if (~rst_lock_n) begin
        ready <= 1'b0;
        DDR3_CKE <= 1'b0;
       {nRAS[0], nCAS[0], nWE[0]} <= CMD_NOP;
       {nRAS[1], nCAS[1], nWE[1]} <= CMD_NOP;
       {nRAS[2], nCAS[2], nWE[2]} <= CMD_NOP;
       {nRAS[3], nCAS[3], nWE[3]} <= CMD_NOP;
`ifdef SIM
        tick_counter <= 16'd1;          // initial 500us delay, 140ns in simulation
`else
        tick_counter <= 16'd60_000;     // initial 500us delay
`endif
        tick <= 0;
        cycle <= 0; adj <= 4'd0;
        wlevel_cnt <= 0; wlevel_done <= 1'b0; wstep <= 16'd0; wl_ok <= 2'b00; adj_w <= 2'b00;
        {gate1, gate0} <= 14'd0;
        resetn_delay <= 1'b0;       // cause extra 200us reset for DDR3
        state <= RST_WAIT;
  end
end

// READ opens the DQS gate for 4 CK. It has to be open for exactly the four strobes of a burst: then the FIFO pointers stay
// right from one read to the next. The gate can be placed in steps of a quarter CK; the wrapper finds the place (rc_load).
reg [8:0] rdp = 9'd0;                   // READ commands of the last 9 pclk
always @(posedge pclk) rdp <= {rdp[7:0], ready && op == CMD_Read};
wire g0a = rdp[gate0[6:4]], g0b = rdp[gate0[6:4] + 4'd1];
wire g1a = rdp[gate1[6:4]], g1b = rdp[gate1[6:4] + 4'd1];
integer gk;
always @(posedge pclk) for (gk = 0; gk < 4; gk = gk + 1) begin
    dqs_read0[gk] <= (gk >= gate0[3:2]) ? g0a : g0b;
    dqs_read1[gk] <= (gk >= gate1[3:2]) ? g1a : g1b;
end

//
// SERDES IOLOGIC for DDR3
//
wire [7:0] dllstep;
reg dll_freeze = 1'b0;               // keep the DLL step still once the SERDES run, for the same reason
always @(posedge pclk) dll_freeze <= dll_hold && lock_s[1] && (phy_run || sq >= 8'd16);
assign dll_step = dllstep;

`ifdef SIM
// DLL simulation takes too long to lock (33600 cycles). So let's cheat.
assign dllstep = 8'd25;
assign dlllock = 1'b1;
`else
// SCAL_EN=="false" means constant output of 
// Every DLL step is about 0.025 ns. For 100Mhz, dllstep should be roughly 0.625/0.025=25
DLL #(
    .SCAL_EN("true"), .CODESCAL("101")     // 68-degree phase shift
//    .SCAL_EN("false")                     // 90° phase shift
) dll(
    .CLKIN(fclk), .RESET(~resetn), .STOP(0), 
    .UPDNCNTL(dll_freeze), .STEP(dllstep), .LOCK(dlllock)
);
`endif

wire [2:0] dqs_waddr[1:0], dqs_raddr[1:0];
wire clk_dqsr[1:0];
wire [2:0] lane_sel[1:0];
wire [3:0] lane_read[1:0];
assign lane_sel[0] = {1'b0, gate0[1:0]};
assign lane_sel[1] = {1'b0, gate1[1:0]};
assign lane_read[0] = dqs_read0;
assign lane_read[1] = dqs_read1;
wire clk_dqsw[1:0];
wire clk_dqsw270[1:0];
generate
    // ck is fclk delayed 90 degrees with PLL
    // DQSR90 is DQSIN delayed DLLSTEP.
    // DQSW0 is fclk delayed WSTEP
    // DQSW270 is fclk delayed WSTEP+DLLSTEP+180-degrees.
    for (genvar i0 = 0; i0 < 2; i0++) begin : gen_dqs_controller
        DQS #(
            .DQS_MODE("X4"), .HWL("false")       // HWL is related to WL&RL
            // .DQS_MODE("X4"), .HWL("true")   
        ) u_dqs (
            .FCLK(fclk_b), .PCLK(pclk), .DQSIN(DDR3_DQS[i0]), .RESET(serdes_rst), .HOLD(dqs_hold), 
            .RLOADN(1'b0), .WLOADN(1'b0), .RMOVE(1'b0), .WMOVE(1'b0),
            .DLLSTEP(dllstep + dll_off), .WSTEP(wstep[8*i0 +: 8]),        // 0.625/0.025
            .RCLKSEL(lane_sel[i0]), .READ(lane_read[i0]),
            .DQSR90(clk_dqsr[i0]), .WPOINT(dqs_waddr[i0]), .RPOINT(dqs_raddr[i0]), 
            .DQSW0(clk_dqsw[i0]), .DQSW270(clk_dqsw270[i0]), .RBURST()
        );
    end
endgenerate

// 2*CK speed in/out for data(DQ), data strobe(DQS) and data mask(DM)
wire [15:0] dq_buf, dq_buf_oen;        // I/O buffer internal use
generate
    for (genvar i1 = 0; i1 < 16; i1++) begin : gen_dq
        OSER8_MEM #(.TCLK_SOURCE("DQSW270")) oser_dq(
            .D0(dq_out[0][i1]), .D1(dq_out[1][i1]), .D2(dq_out[2][i1]), .D3(dq_out[3][i1]), 
            .D4(dq_out[4][i1]), .D5(dq_out[5][i1]), .D6(dq_out[6][i1]), .D7(dq_out[7][i1]), 
            .TX0(dq_oen[0]), .TX1(dq_oen[1]), .TX2(dq_oen[2]), .TX3(dq_oen[3]), 
            .FCLK(fclk_b), .PCLK(pclk), .TCLK(clk_dqsw270[i1/8]), .RESET(serdes_rst), 
            .Q0(dq_buf[i1]), .Q1(dq_buf_oen[i1])
        );
        assign DDR3_DQ[i1] = dq_buf_oen[i1] ? 1'bz : dq_buf[i1];

        // The fifo is for clock domain crossing from DQS to fclk
        IDES8_MEM iser_dq(
            .D(DDR3_DQ[i1]), .ICLK(clk_dqsr[i1/8]), .FCLK(fclk_b), .PCLK(pclk), .CALIB(1'b0), .RESET(serdes_rst), 
            .Q0(dq_in[0][i1]), .Q1(dq_in[1][i1]), .Q2(dq_in[2][i1]), .Q3(dq_in[3][i1]), 
            .Q4(dq_in[4][i1]), .Q5(dq_in[5][i1]), .Q6(dq_in[6][i1]), .Q7(dq_in[7][i1]), 
            .WADDR(dqs_waddr[i1/8]), .RADDR(dqs_raddr[i1/8])
        );
    end
endgenerate

// DQS[1:0], DM[1:0]
wire [1:0] dqs_buf, dqs_buf_oen;
wire [1:0] dqs_buf_delayed;
generate
    for (genvar i2 = 0; i2 < 2; i2++) begin : gen_dqs
        // DQS is output using the DQSW0
        OSER8_MEM oser_dqs(
             .D0(dqs_out[0]), .D1(dqs_out[1]), .D2(dqs_out[2]), .D3(dqs_out[3]), 
             .D4(dqs_out[4]), .D5(dqs_out[5]), .D6(dqs_out[6]), .D7(dqs_out[7]), 
             .TX0(dqs_oen[0]), .TX1(dqs_oen[1]), .TX2(dqs_oen[2]), .TX3(dqs_oen[3]), 
             .FCLK(fclk_b), .PCLK(pclk), .TCLK(clk_dqsw[i2]), .RESET(serdes_rst), 
             .Q0(dqs_buf[i2]), .Q1(dqs_buf_oen[i2])
        );
        assign DDR3_DQS[i2] = dqs_buf_oen[i2] ? 1'bz : dqs_buf[i2];

        // DM is aligned with DQ
        OSER8_MEM #(.TCLK_SOURCE("DQSW270")) oser_dm(
            .D0(dm_out[i2][0]), .D1(dm_out[i2][1]), .D2(dm_out[i2][2]), .D3(dm_out[i2][3]),
            .D4(dm_out[i2][4]), .D5(dm_out[i2][5]), .D6(dm_out[i2][6]), .D7(dm_out[i2][7]),
            .FCLK(fclk_b), .PCLK(pclk), .TCLK(clk_dqsw270[i2]), .RESET(serdes_rst), .Q0(DDR3_DM[i2])
        );
    end
endgenerate

// Memory clock. It leaves through the same kind of serializer and clock tree as the commands, so the command to CK
// timing at the DRAM is fixed by the hardware. A PLL phase output would reach the pin over general routing, with a
// delay that changes in every build.
OSER8 oser_ck(
    .D0(ck_inv), .D1(~ck_inv), .D2(ck_inv), .D3(~ck_inv), .D4(ck_inv), .D5(~ck_inv), .D6(ck_inv), .D7(~ck_inv),
    .FCLK(fclk_b), .PCLK(pclk), .RESET(serdes_rst), .Q0(DDR3_CK)
);

// CK speed output for nRAS, nCAS, nWE
OSER8 oser_nras(
    .D0(nRAS[0]), .D1(nRAS[0]), .D2(nRAS[1]), .D3(nRAS[1]), 
    .D4(nRAS[2]), .D5(nRAS[2]), .D6(nRAS[3]), .D7(nRAS[3]), 
    .FCLK(fclk_b), .PCLK(pclk), .RESET(serdes_rst), .Q0(DDR3_nRAS)
);
OSER8 oser_ncas(
    .D0(nCAS[0]), .D1(nCAS[0]), .D2(nCAS[1]), .D3(nCAS[1]), 
    .D4(nCAS[2]), .D5(nCAS[2]), .D6(nCAS[3]), .D7(nCAS[3]), 
    .FCLK(fclk_b), .PCLK(pclk), .RESET(serdes_rst), .Q0(DDR3_nCAS)
);
OSER8 oser_nwe(
    .D0(nWE[0]), .D1(nWE[0]), .D2(nWE[1]), .D3(nWE[1]), 
    .D4(nWE[2]), .D5(nWE[2]), .D6(nWE[3]), .D7(nWE[3]), 
    .FCLK(fclk_b), .PCLK(pclk), .RESET(serdes_rst), .Q0(DDR3_nWE)
);

// Address lines (CK speed)
generate
    for (genvar i3 = 0; i3 < ROW_WIDTH; i3++) begin: gen_a
        if (A_LEFT[i3]) begin : g_left
        OSER8 oser_a(
            .D0(A[i3]), .D1(A[i3]), .D2(A[i3]), .D3(A[i3]), 
            .D4(A[i3]), .D5(A[i3]), .D6(A[i3]), .D7(A[i3]), 
            .FCLK(fclk_l), .PCLK(pclk), .RESET(serdes_rst), .Q0(DDR3_A[i3])
        );
        end else begin : g_bot
        OSER8 oser_a(
            .D0(A[i3]), .D1(A[i3]), .D2(A[i3]), .D3(A[i3]), 
            .D4(A[i3]), .D5(A[i3]), .D6(A[i3]), .D7(A[i3]), 
            .FCLK(fclk_b), .PCLK(pclk), .RESET(serdes_rst), .Q0(DDR3_A[i3])
        );
        end
    end
endgenerate

// BA lines (CK speed)
generate
    for (genvar i4 = 0; i4 < 3; i4++) begin: gen_ba
        OSER8 oser_ba(
            .D0(BA[i4]), .D1(BA[i4]), .D2(BA[i4]), .D3(BA[i4]), 
            .D4(BA[i4]), .D5(BA[i4]), .D6(BA[i4]), .D7(BA[i4]), 
            .FCLK(fclk_b), .PCLK(pclk), .RESET(serdes_rst), .Q0(DDR3_BA[i4])
        );
    end
endgenerate

endmodule