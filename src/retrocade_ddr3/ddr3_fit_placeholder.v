// Stand-in for the planned multi-port DDR3 controller, for fit tests only.
// N stages of one syn_keep register fed by one 4-input function of the memory port bits and two other
// stages: about N logic elements and N registers that synthesis must keep. Does nothing useful.
module ddr3_fit_placeholder #(
    parameter N = 1500,
    parameter W = 320                   // width of the port bit vector
) (
    input  clk,
    input  [W-1:0] port_bits,
    output out
);
    reg [N-1:0] r /* synthesis syn_keep=1 */;
    integer i;
    always @(posedge clk) begin
        r[0] <= port_bits[0] ^ r[N-1];
        for (i = 1; i < N; i = i + 1)
            r[i] <= r[i-1] ^ port_bits[(i * 5) % W] ^ (r[(i * 7 + 3) % N] & r[(i * 13 + 5) % N]);
    end
    reg o_q /* synthesis syn_keep=1 */;
    always @(posedge clk) o_q <= ^r[N-1:N-64];
    assign out = o_q;
endmodule
