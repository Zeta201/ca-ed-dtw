// Run-length encodes a signed spike stream into a cumulative level, closing a run
// whenever the level changes and presenting (run_value, run_length) for one cycle.

module run_encoder #(
    parameter LEVEL_WIDTH  = 16,
    parameter LENGTH_WIDTH = 16
)(
    input  wire                           clk,
    input  wire                           rst_n,
    input  wire                           sample_valid,
    input  wire                           spike_pos,
    input  wire                           spike_neg,
    input  wire                           flush,       // emit the currently-open run at end of stream

    output reg  signed [LEVEL_WIDTH-1:0]  run_value,
    output reg         [LENGTH_WIDTH-1:0] run_length,
    output reg                            run_valid
);

    reg signed [LEVEL_WIDTH-1:0]  level;
    reg signed [LEVEL_WIDTH-1:0]  run_start_value;
    reg        [LENGTH_WIDTH-1:0] run_len_counter;
    reg                           have_open_run;

    wire signed [LEVEL_WIDTH-1:0] next_level = level + {{(LEVEL_WIDTH-1){1'b0}}, spike_pos}
                                              - {{(LEVEL_WIDTH-1){1'b0}}, spike_neg};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            level           <= {LEVEL_WIDTH{1'b0}};
            run_start_value <= {LEVEL_WIDTH{1'b0}};
            run_len_counter <= {LENGTH_WIDTH{1'b0}};
            have_open_run   <= 1'b0;
            run_value       <= {LEVEL_WIDTH{1'b0}};
            run_length      <= {LENGTH_WIDTH{1'b0}};
            run_valid       <= 1'b0;
        end else begin
            run_valid <= 1'b0; // no completed run by default

            if (flush) begin
                if (have_open_run) begin
                    run_value     <= run_start_value;
                    run_length    <= run_len_counter;
                    run_valid     <= 1'b1;
                end
                have_open_run <= 1'b0;
            end else if (sample_valid) begin
                level <= next_level;

                if (!have_open_run) begin
                    // Opens the stream's first run, with nothing yet to emit.
                    run_start_value <= next_level;
                    run_len_counter <= {{(LENGTH_WIDTH-1){1'b0}}, 1'b1};
                    have_open_run   <= 1'b1;
                end else if (next_level == run_start_value) begin
                    // Continues the run only when the level exactly matches its start value.
                    run_len_counter <= run_len_counter + 1'b1;
                end else begin
                    // Closes the run, emits it, then opens a new one at the new level.
                    run_value       <= run_start_value;
                    run_length      <= run_len_counter;
                    run_valid       <= 1'b1;
                    run_start_value <= next_level;
                    run_len_counter <= {{(LENGTH_WIDTH-1){1'b0}}, 1'b1};
                end
            end
        end
    end

endmodule
