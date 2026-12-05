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

// Implements one processing element of a systolic subsequence-DTW array.
// Computes one DTW cell D[i,j] per cycle, pipelining samples and validity one stage per cycle.

module dtw_pe #(
    parameter COST_WIDTH = 24,
    parameter VALUE_WIDTH = 16
)(
    input  wire                      clk,
    input  wire                      rst_n,
    input  wire                      is_first,
    input  wire signed [VALUE_WIDTH-1:0] template_value,

    input  wire                      valid_in,
    input  wire signed [VALUE_WIDTH-1:0] x_in,
    input  wire        [COST_WIDTH-1:0]  cost_left_in,

    output reg                           valid_out,
    output reg  signed [VALUE_WIDTH-1:0] x_out,
    output reg         [COST_WIDTH-1:0]  cost_reg,
    output wire                          stable
);

    localparam [COST_WIDTH-1:0] INF = {COST_WIDTH{1'b1}};

    reg [COST_WIDTH-1:0] diag_reg;

    wire [VALUE_WIDTH-1:0] abs_diff = (x_in > template_value) ? (x_in - template_value) : (template_value - x_in);
    wire [COST_WIDTH-1:0]  d        = {{(COST_WIDTH-VALUE_WIDTH){1'b0}}, abs_diff};

    wire [COST_WIDTH-1:0] left_val = is_first ? {COST_WIDTH{1'b0}} : cost_left_in;
    wire [COST_WIDTH-1:0] diag_val = is_first ? {COST_WIDTH{1'b0}} : diag_reg;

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

    assign stable = valid_in && (new_cost == cost_reg);

    wire cost_noop = (new_cost == cost_reg);
    wire diag_noop = (left_val == diag_reg);
    wire x_noop    = (x_in == x_out);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cost_reg  <= INF;
            diag_reg  <= INF;
            x_out     <= {VALUE_WIDTH{1'b0}};
            valid_out <= 1'b0;
        end else begin
            valid_out <= valid_in;
            if (valid_in && !cost_noop) cost_reg <= new_cost;
            if (valid_in && !diag_noop) diag_reg <= left_val;
            if (valid_in && !x_noop)    x_out    <= x_in;
        end
    end

endmodule
