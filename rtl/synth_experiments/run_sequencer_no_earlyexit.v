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

// Provides a baseline variant of run_sequencer.v that always drives a run to
// its full length, never consulting all_settled, for comparing early-exit savings.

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
