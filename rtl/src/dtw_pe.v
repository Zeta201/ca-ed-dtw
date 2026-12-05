// One processing element of a systolic subsequence-DTW array.
// Computes one DTW cell D[i,j] per cycle, pipelining samples and validity one stage per cycle.

module dtw_pe #(
    parameter COST_WIDTH = 24,
    parameter VALUE_WIDTH = 16
)(
    input  wire                      clk,
    input  wire                      rst_n,
    input  wire                      is_first,          // true for the leftmost PE (template position 0)
    input  wire signed [VALUE_WIDTH-1:0] template_value,

    input  wire                      valid_in,
    input  wire signed [VALUE_WIDTH-1:0] x_in,
    input  wire        [COST_WIDTH-1:0]  cost_left_in,   // neighbor's cost_reg (ignored if is_first)

    output reg                           valid_out,      // forwarded to the next PE, one cycle later
    output reg  signed [VALUE_WIDTH-1:0] x_out,          // forwarded to the next PE, one cycle later
    output reg         [COST_WIDTH-1:0]  cost_reg,       // this PE's D[i,j], read directly by the next PE
    output wire                          stable          // this cycle's update would not change cost_reg at all
);

    localparam [COST_WIDTH-1:0] INF = {COST_WIDTH{1'b1}};  // sentinel "infinity"

    reg [COST_WIDTH-1:0] diag_reg;   // delayed cost_left_in, i.e. D[i-1,j-1] this cycle

    wire [VALUE_WIDTH-1:0] abs_diff = (x_in > template_value) ? (x_in - template_value) : (template_value - x_in);
    wire [COST_WIDTH-1:0]  d        = {{(COST_WIDTH-VALUE_WIDTH){1'b0}}, abs_diff};

    // PE 0 ties left/diag to the free-start boundary (D[i,0]=0, D[0,j]=inf for j>=1) instead of a real neighbor.
    wire [COST_WIDTH-1:0] left_val = is_first ? {COST_WIDTH{1'b0}} : cost_left_in;
    wire [COST_WIDTH-1:0] diag_val = is_first ? {COST_WIDTH{1'b0}} : diag_reg;

    // Computes min(up, left, diag). Saturates so INF + d cannot wrap around.
    function [COST_WIDTH-1:0] min3;
        input [COST_WIDTH-1:0] a, b, c;
        reg   [COST_WIDTH-1:0] m;
        begin
            m = (a < b) ? a : b;
            m = (m < c) ? m : c;
            min3 = m;
        end
    endfunction

    wire [COST_WIDTH-1:0] chosen_min = min3(cost_reg, left_val, diag_val);
    wire [COST_WIDTH-1:0] new_cost   = (chosen_min == INF) ? INF : (chosen_min + d);

    // Flags convergence so the sequencer can skip the remainder of a constant-input run.
    assign stable = valid_in && (new_cost == cost_reg);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cost_reg  <= INF;
            // Resets to INF, not 0, since D[0,j-1] is infinite except at the true origin (handled via is_first).
            diag_reg  <= INF;
            x_out     <= {VALUE_WIDTH{1'b0}};
            valid_out <= 1'b0;
        end else begin
            valid_out <= valid_in;  // propagates every cycle, even when invalid
            if (valid_in) begin
                diag_reg <= left_val;
                cost_reg <= new_cost;
                x_out    <= x_in;
            end
        end
    end

endmodule
