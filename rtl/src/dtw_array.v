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

// Implements a systolic subsequence-DTW array of NUM_PES processing elements, chained via the systolic skew.
// Tracks the running minimum cost at the final PE, the best subsequence match ending anywhere so far.

module dtw_array #(
    parameter NUM_PES     = 8,
    parameter COST_WIDTH  = 24,
    parameter VALUE_WIDTH = 16
)(
    input  wire                           clk,
    input  wire                           rst_n,
    input  wire                           load_template,
    input  wire [$clog2(NUM_PES)-1:0]     load_index,
    input  wire signed [VALUE_WIDTH-1:0]  load_value,

    input  wire                           sample_valid,
    input  wire signed [VALUE_WIDTH-1:0]  x_in,

    output wire [COST_WIDTH-1:0]          final_cost,
    output reg  [COST_WIDTH-1:0]          best_cost_so_far,
    output wire                           all_settled
);

    localparam [COST_WIDTH-1:0] INF = {COST_WIDTH{1'b1}};

    reg signed [VALUE_WIDTH-1:0] template_values [0:NUM_PES-1];

    wire signed [VALUE_WIDTH-1:0] x_chain    [0:NUM_PES-1];
    wire        [COST_WIDTH-1:0]  cost_chain [0:NUM_PES-1];
    wire                          valid_chain [0:NUM_PES-1];
    wire                          stable_chain [0:NUM_PES-1];

    genvar g;
    generate
        for (g = 0; g < NUM_PES; g = g + 1) begin : pe_row
            dtw_pe #(.COST_WIDTH(COST_WIDTH), .VALUE_WIDTH(VALUE_WIDTH)) pe_inst (
                .clk(clk),
                .rst_n(rst_n),
                .is_first(g == 0),
                .template_value(template_values[g]),
                .valid_in(g == 0 ? sample_valid : valid_chain[g-1]),
                .x_in(g == 0 ? x_in : x_chain[g-1]),
                .cost_left_in(g == 0 ? {COST_WIDTH{1'b0}} : cost_chain[g-1]),
                .valid_out(valid_chain[g]),
                .x_out(x_chain[g]),
                .cost_reg(cost_chain[g]),
                .stable(stable_chain[g])
            );
        end
    endgenerate

    assign final_cost = cost_chain[NUM_PES-1];

    wire [NUM_PES-1:0] stable_bits;
    generate
        for (g = 0; g < NUM_PES; g = g + 1) begin : stable_bit_row
            assign stable_bits[g] = stable_chain[g];
        end
    endgenerate
    assign all_settled = &stable_bits;

    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            best_cost_so_far <= INF;
            for (i = 0; i < NUM_PES; i = i + 1)
                template_values[i] <= {VALUE_WIDTH{1'b0}};
        end else begin
            if (load_template)
                template_values[load_index] <= load_value;

            if (valid_chain[NUM_PES-1] && final_cost < best_cost_so_far)
                best_cost_so_far <= final_cost;
        end
    end

endmodule
