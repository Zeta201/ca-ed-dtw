// Baseline variant of run_sequencer.v that always drives a run to its full
// length, never consulting all_settled, for comparing early-exit savings.
module run_sequencer_no_earlyexit #(
    parameter VALUE_WIDTH  = 16,
    parameter LENGTH_WIDTH = 16
)(
    input  wire                           clk,
    input  wire                           rst_n,
    input  wire                           run_valid,
    input  wire signed [VALUE_WIDTH-1:0]  run_value,
    input  wire        [LENGTH_WIDTH-1:0] run_length,
    output reg                            sample_valid,
    output reg  signed [VALUE_WIDTH-1:0]  x_in,
    output reg                            run_busy
);
    reg [LENGTH_WIDTH-1:0] remaining;
    reg have_run;
    reg signed [VALUE_WIDTH-1:0] latched_value;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sample_valid <= 0; x_in <= 0; run_busy <= 0;
            remaining <= 0; have_run <= 0; latched_value <= 0;
        end else begin
            sample_valid <= 0;
            if (!have_run) begin
                run_busy <= run_valid;
                if (run_valid) begin
                    latched_value <= run_value;
                    remaining <= run_length - 1'b1;
                    have_run <= (run_length > 1);
                    sample_valid <= 1'b1;
                    x_in <= run_value;
                end
            end else begin
                if (remaining == 0) begin
                    have_run <= 0; run_busy <= 0;
                end else begin
                    sample_valid <= 1'b1;
                    x_in <= latched_value;
                    remaining <= remaining - 1'b1;
                end
            end
        end
    end
endmodule
