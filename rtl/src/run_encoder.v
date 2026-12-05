// Copyright 2026 Dinitha Wijewardhana
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

// Encodes a signed spike stream into a cumulative level, closing a run whenever
// the level changes and presenting (run_value, run_length) for one cycle.

module run_encoder #(
    parameter LEVEL_WIDTH  = 16,
    parameter LENGTH_WIDTH = 16
)(
    input  wire                           clk,
    input  wire                           rst_n,
    input  wire                           sample_valid,
    input  wire                           spike_pos,
    input  wire                           spike_neg,
    input  wire                           flush,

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
            run_valid <= 1'b0;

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
                    run_start_value <= next_level;
                    run_len_counter <= {{(LENGTH_WIDTH-1){1'b0}}, 1'b1};
                    have_open_run   <= 1'b1;
                end else if (next_level == run_start_value) begin
                    run_len_counter <= run_len_counter + 1'b1;
                end else begin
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
