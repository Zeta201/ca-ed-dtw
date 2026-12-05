// Drives dtw_array with run_encoder's runs, ending a run early once the array
// reports all_settled, since further cycles under the same input would be redundant.

module run_sequencer #(
    parameter VALUE_WIDTH  = 16,
    parameter LENGTH_WIDTH = 16
)(
    input  wire                           clk,
    input  wire                           rst_n,

    input  wire                           run_valid,
    input  wire signed [VALUE_WIDTH-1:0]  run_value,
    input  wire        [LENGTH_WIDTH-1:0] run_length,

    input  wire                           all_settled,     // combinational, lags one cycle behind the value just driven

    output reg                            sample_valid,    // to dtw_array
    output reg  signed [VALUE_WIDTH-1:0]  x_in,            // to dtw_array
    output reg                            run_busy,        // still driving a run
    output reg                            cycle_pulse      // pulses once per cycle actually driven into the array
);

    reg [LENGTH_WIDTH-1:0] remaining;      // real cycles left in this run if never settling early
    reg                    have_run;
    reg                    just_started;   // true only on a run's first driven cycle
    reg signed [VALUE_WIDTH-1:0] latched_value;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sample_valid  <= 1'b0;
            x_in          <= {VALUE_WIDTH{1'b0}};
            run_busy      <= 1'b0;
            cycle_pulse   <= 1'b0;
            remaining     <= {LENGTH_WIDTH{1'b0}};
            have_run      <= 1'b0;
            just_started  <= 1'b0;
            latched_value <= {VALUE_WIDTH{1'b0}};
        end else begin
            cycle_pulse  <= 1'b0;
            sample_valid <= 1'b0;

            if (!have_run) begin
                run_busy <= run_valid;
                if (run_valid) begin
                    // Drives this run's first cycle unconditionally. all_settled is stale leftover state from before this run.
                    latched_value <= run_value;
                    remaining     <= run_length - 1'b1;
                    have_run      <= (run_length > 1);  // a length-1 run finishes after this one cycle
                    just_started  <= (run_length > 1);
                    sample_valid  <= 1'b1;
                    x_in          <= run_value;
                    cycle_pulse   <= 1'b1;
                end
            end else if (just_started) begin
                // Second driven cycle of this run. all_settled now validly reflects the first cycle's result.
                just_started <= 1'b0;
                if (all_settled || remaining == 0) begin
                    have_run <= 1'b0;
                    run_busy <= 1'b0;
                end else begin
                    sample_valid <= 1'b1;
                    x_in         <= latched_value;
                    cycle_pulse  <= 1'b1;
                    remaining    <= remaining - 1'b1;
                end
            end else begin
                // Steady-state continuation. all_settled reflects the cycle just driven.
                if (all_settled || remaining == 0) begin
                    have_run <= 1'b0;
                    run_busy <= 1'b0;
                end else begin
                    sample_valid <= 1'b1;
                    x_in         <= latched_value;
                    cycle_pulse  <= 1'b1;
                    remaining    <= remaining - 1'b1;
                end
            end
        end
    end

endmodule
