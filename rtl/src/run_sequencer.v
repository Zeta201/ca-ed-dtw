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

// Drives dtw_array with run_encoder's runs, ending a run early once the array reports all_settled.

module run_sequencer #(
    parameter VALUE_WIDTH  = 16,
    parameter LENGTH_WIDTH = 16
)(
    input  wire                           clk,
    input  wire                           rst_n,

    input  wire                           run_valid,
    input  wire signed [VALUE_WIDTH-1:0]  run_value,
    input  wire        [LENGTH_WIDTH-1:0] run_length,

    input  wire                           all_settled,

    output reg                            sample_valid,
    output reg  signed [VALUE_WIDTH-1:0]  x_in,
    output reg                            run_busy,
    output reg                            cycle_pulse
);

    reg [LENGTH_WIDTH-1:0] remaining;
    reg                    have_run;
    reg                    just_started;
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
                    latched_value <= run_value;
                    remaining     <= run_length - 1'b1;
                    have_run      <= (run_length > 1);
                    just_started  <= (run_length > 1);
                    sample_valid  <= 1'b1;
                    x_in          <= run_value;
                    cycle_pulse   <= 1'b1;
                end
            end else if (just_started) begin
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
