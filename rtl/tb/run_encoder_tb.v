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

// Verifies run_encoder.v's output against a Python golden reference
// (code/technique_b/run_encoder.py) run on real encoded audio.

`timescale 1ns/1ps

module run_encoder_tb;

    localparam LEVEL_WIDTH  = 16;
    localparam LENGTH_WIDTH = 16;

    reg                     clk;
    reg                     rst_n;
    reg                     sample_valid;
    reg                     spike_pos;
    reg                     spike_neg;
    reg                     flush;

    wire signed [LEVEL_WIDTH-1:0]  run_value;
    wire        [LENGTH_WIDTH-1:0] run_length;
    wire                           run_valid;

    run_encoder #(.LEVEL_WIDTH(LEVEL_WIDTH), .LENGTH_WIDTH(LENGTH_WIDTH)) dut (
        .clk(clk), .rst_n(rst_n),
        .sample_valid(sample_valid), .spike_pos(spike_pos), .spike_neg(spike_neg),
        .flush(flush),
        .run_value(run_value), .run_length(run_length), .run_valid(run_valid)
    );

    always #5 clk = ~clk;

    integer stim_file, exp_file;
    integer pos_in, neg_in;
    integer exp_value, exp_length;
    integer scan_ok;
    integer n_runs_checked;
    integer n_mismatches;
    integer stim_lines_read;

    initial begin
        clk = 0;
        rst_n = 0;
        sample_valid = 0;
        spike_pos = 0;
        spike_neg = 0;
        flush = 0;
        n_runs_checked = 0;
        n_mismatches = 0;
        stim_lines_read = 0;

        stim_file = $fopen("fixtures/stimulus.txt", "r");
        exp_file  = $fopen("fixtures/expected_runs.txt", "r");
        if (stim_file == 0) begin
            $display("ERROR: could not open rtl/stimulus.txt");
            $finish;
        end
        if (exp_file == 0) begin
            $display("ERROR: could not open rtl/expected_runs.txt");
            $finish;
        end

        repeat (3) @(posedge clk); #1;
        rst_n = 1;
        @(posedge clk); #1;

        while ($fscanf(stim_file, "%d %d", pos_in, neg_in) == 2) begin
            @(negedge clk);
            sample_valid = 1;
            spike_pos = pos_in;
            spike_neg = neg_in;
            stim_lines_read = stim_lines_read + 1;
            @(posedge clk); #1;

            if (run_valid) begin
                scan_ok = $fscanf(exp_file, "%d %d", exp_value, exp_length);
                if (scan_ok != 2) begin
                    $display("FAIL: RTL emitted a run but no more expected runs remain (stream position %0d)", stim_lines_read);
                    n_mismatches = n_mismatches + 1;
                end else begin
                    n_runs_checked = n_runs_checked + 1;
                    if (run_value !== exp_value[LEVEL_WIDTH-1:0] || run_length !== exp_length[LENGTH_WIDTH-1:0]) begin
                        $display("FAIL: run #%0d mismatch -- RTL (value=%0d length=%0d) vs expected (value=%0d length=%0d)",
                                  n_runs_checked, run_value, run_length, exp_value, exp_length);
                        n_mismatches = n_mismatches + 1;
                    end
                end
            end
        end

        @(negedge clk);
        sample_valid = 0;
        flush = 1;
        @(posedge clk); #1;
        @(negedge clk);
        flush = 0;

        if (run_valid) begin
            scan_ok = $fscanf(exp_file, "%d %d", exp_value, exp_length);
            if (scan_ok != 2) begin
                $display("FAIL: final flush emitted a run but no more expected runs remain");
                n_mismatches = n_mismatches + 1;
            end else begin
                n_runs_checked = n_runs_checked + 1;
                if (run_value !== exp_value[LEVEL_WIDTH-1:0] || run_length !== exp_length[LENGTH_WIDTH-1:0]) begin
                    $display("FAIL: final run mismatch -- RTL (value=%0d length=%0d) vs expected (value=%0d length=%0d)",
                              run_value, run_length, exp_value, exp_length);
                    n_mismatches = n_mismatches + 1;
                end
            end
        end else begin
            $display("FAIL: expected a final run from flush, but run_valid was not asserted");
            n_mismatches = n_mismatches + 1;
        end

        scan_ok = $fscanf(exp_file, "%d %d", exp_value, exp_length);
        if (scan_ok == 2) begin
            $display("FAIL: expected more runs than RTL produced (next expected: value=%0d length=%0d)",
                      exp_value, exp_length);
            n_mismatches = n_mismatches + 1;
        end

        $display("---");
        $display("Stimulus samples processed: %0d", stim_lines_read);
        $display("Runs checked: %0d", n_runs_checked);
        if (n_mismatches == 0)
            $display("RESULT: PASS -- all %0d runs matched the Python golden reference exactly", n_runs_checked);
        else
            $display("RESULT: FAIL -- %0d mismatch(es)", n_mismatches);

        $fclose(stim_file);
        $fclose(exp_file);
        $finish;
    end

endmodule
