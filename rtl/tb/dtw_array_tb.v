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

// Verifies dtw_array.v by checking every cycle's final_cost and best_cost_so_far
// against a Python-computed reference trace on real data.

`timescale 1ns/1ps

module dtw_array_tb;

    localparam NUM_PES     = 40;
    localparam COST_WIDTH  = 24;
    localparam VALUE_WIDTH = 16;
    localparam STREAM_LEN  = 1000;
    localparam [COST_WIDTH-1:0] INF = {COST_WIDTH{1'b1}};

    reg clk, rst_n;
    reg load_template;
    reg [$clog2(NUM_PES)-1:0] load_index;
    reg signed [VALUE_WIDTH-1:0] load_value;
    reg sample_valid;
    reg signed [VALUE_WIDTH-1:0] x_in;

    wire [COST_WIDTH-1:0] final_cost;
    wire [COST_WIDTH-1:0] best_cost_so_far;

    wire all_settled_unused;

    dtw_array #(.NUM_PES(NUM_PES), .COST_WIDTH(COST_WIDTH), .VALUE_WIDTH(VALUE_WIDTH)) dut (
        .clk(clk), .rst_n(rst_n),
        .load_template(load_template), .load_index(load_index), .load_value(load_value),
        .sample_valid(sample_valid), .x_in(x_in),
        .final_cost(final_cost), .best_cost_so_far(best_cost_so_far),
        .all_settled(all_settled_unused)
    );

    always #5 clk = ~clk;

    integer tmpl_file, stream_file, exp_file;
    integer tmpl_val;
    integer scan_ok;
    integer idx;
    integer i, t;
    integer n_checked;
    integer n_mismatches;
    integer exp_final_val, exp_best_val;

    reg signed [VALUE_WIDTH-1:0] stream_mem [0:STREAM_LEN-1];
    reg [COST_WIDTH-1:0] exp_final_mem [0:STREAM_LEN-1];
    reg [COST_WIDTH-1:0] exp_best_mem  [0:STREAM_LEN-1];

    initial begin
        clk = 0; rst_n = 0; load_template = 0; load_index = 0; load_value = 0;
        sample_valid = 0; x_in = 0;
        n_checked = 0; n_mismatches = 0;

        tmpl_file   = $fopen("fixtures/dtw_template.txt", "r");
        stream_file = $fopen("fixtures/dtw_stream.txt", "r");
        exp_file    = $fopen("fixtures/dtw_expected_trace.txt", "r");
        if (tmpl_file == 0 || stream_file == 0 || exp_file == 0) begin
            $display("ERROR: could not open one or more input files");
            $finish;
        end

        for (i = 0; i < STREAM_LEN; i = i + 1) begin
            scan_ok = $fscanf(stream_file, "%d", stream_mem[i]);
            scan_ok = $fscanf(exp_file, "%d %d", exp_final_val, exp_best_val);
            exp_final_mem[i] = exp_final_val[COST_WIDTH-1:0];
            exp_best_mem[i]  = exp_best_val[COST_WIDTH-1:0];
        end

        repeat (3) @(posedge clk); #1;
        rst_n = 1;
        @(posedge clk); #1;

        idx = 0;
        while ($fscanf(tmpl_file, "%d", tmpl_val) == 1) begin
            @(negedge clk);
            load_template = 1;
            load_index = idx[$clog2(NUM_PES)-1:0];
            load_value = tmpl_val;
            @(posedge clk); #1;
            idx = idx + 1;
        end
        @(negedge clk);
        load_template = 0;
        @(posedge clk); #1;

        for (t = 0; t < STREAM_LEN + NUM_PES - 1; t = t + 1) begin
            @(negedge clk);
            if (t < STREAM_LEN) begin
                sample_valid = 1;
                x_in = stream_mem[t];
            end else begin
                sample_valid = 0;
            end
            @(posedge clk); #1;

            if (t >= NUM_PES - 1) begin
                i = t - (NUM_PES - 1);
                n_checked = n_checked + 1;
                if (final_cost !== exp_final_mem[i]) begin
                    $display("FAIL input-index %0d (cycle %0d): final_cost=%0d expected=%0d", i, t, final_cost, exp_final_mem[i]);
                    n_mismatches = n_mismatches + 1;
                end
                if (i >= 1 && best_cost_so_far !== exp_best_mem[i-1]) begin
                    $display("FAIL input-index %0d (cycle %0d): best_cost_so_far=%0d expected=%0d", i, t, best_cost_so_far, exp_best_mem[i-1]);
                    n_mismatches = n_mismatches + 1;
                end
            end
        end

        @(negedge clk); sample_valid = 0; @(posedge clk); #1;
        if (best_cost_so_far !== exp_best_mem[STREAM_LEN-1]) begin
            $display("FAIL final best_cost_so_far=%0d expected=%0d", best_cost_so_far, exp_best_mem[STREAM_LEN-1]);
            n_mismatches = n_mismatches + 1;
        end else begin
            $display("Final best_cost_so_far matched expected: %0d", best_cost_so_far);
        end

        $display("---");
        $display("Cycles checked: %0d", n_checked);
        if (n_mismatches == 0)
            $display("RESULT: PASS -- final_cost and best_cost_so_far matched the Python reference every cycle");
        else
            $display("RESULT: FAIL -- %0d mismatch(es)", n_mismatches);
        $display("Final best_cost_so_far: %0d", best_cost_so_far);

        $fclose(tmpl_file);
        $fclose(stream_file);
        $fclose(exp_file);
        $finish;
    end

endmodule
