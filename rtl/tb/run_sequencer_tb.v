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

// Proves run_sequencer.v's early-exit optimization preserves exact correctness
// by running a dense reference array alongside a run-driven array on the same real audio.

`timescale 1ns/1ps

module run_sequencer_tb;

    localparam NUM_PES     = 40;
    localparam COST_WIDTH  = 24;
    localparam VALUE_WIDTH = 16;
    localparam LENGTH_WIDTH = 16;
    localparam STREAM_LEN  = 1000;
    localparam NUM_RUNS    = 138;

    reg clk, rst_n;

    reg load_template;
    reg [$clog2(NUM_PES)-1:0] load_index;
    reg signed [VALUE_WIDTH-1:0] load_value;

    reg dense_sample_valid;
    reg signed [VALUE_WIDTH-1:0] dense_x_in;
    wire [COST_WIDTH-1:0] dense_final_cost;
    wire [COST_WIDTH-1:0] dense_best_cost_so_far;
    wire dense_all_settled_unused;

    dtw_array #(.NUM_PES(NUM_PES), .COST_WIDTH(COST_WIDTH), .VALUE_WIDTH(VALUE_WIDTH)) array_dense (
        .clk(clk), .rst_n(rst_n),
        .load_template(load_template), .load_index(load_index), .load_value(load_value),
        .sample_valid(dense_sample_valid), .x_in(dense_x_in),
        .final_cost(dense_final_cost), .best_cost_so_far(dense_best_cost_so_far),
        .all_settled(dense_all_settled_unused)
    );

    reg  seq_run_valid;
    reg  signed [VALUE_WIDTH-1:0] seq_run_value;
    reg  [LENGTH_WIDTH-1:0] seq_run_length;
    wire seq_sample_valid;
    wire signed [VALUE_WIDTH-1:0] seq_x_in;
    wire seq_run_busy;
    wire seq_cycle_pulse;
    wire runs_all_settled;
    wire [COST_WIDTH-1:0] runs_final_cost;
    wire [COST_WIDTH-1:0] runs_best_cost_so_far;

    run_sequencer #(.VALUE_WIDTH(VALUE_WIDTH), .LENGTH_WIDTH(LENGTH_WIDTH)) seq (
        .clk(clk), .rst_n(rst_n),
        .run_valid(seq_run_valid), .run_value(seq_run_value), .run_length(seq_run_length),
        .all_settled(runs_all_settled),
        .sample_valid(seq_sample_valid), .x_in(seq_x_in),
        .run_busy(seq_run_busy), .cycle_pulse(seq_cycle_pulse)
    );

    dtw_array #(.NUM_PES(NUM_PES), .COST_WIDTH(COST_WIDTH), .VALUE_WIDTH(VALUE_WIDTH)) array_runs (
        .clk(clk), .rst_n(rst_n),
        .load_template(load_template), .load_index(load_index), .load_value(load_value),
        .sample_valid(seq_sample_valid), .x_in(seq_x_in),
        .final_cost(runs_final_cost), .best_cost_so_far(runs_best_cost_so_far),
        .all_settled(runs_all_settled)
    );

    always #5 clk = ~clk;

    integer tmpl_file, stream_file, runs_file;
    integer tmpl_val, stream_val;
    integer run_v, run_l;
    integer scan_ok;
    integer idx, i, r;
    integer dense_frames_fed;
    integer total_driven_cycles;
    integer n_checkpoints, n_mismatches;
    reg signed [VALUE_WIDTH-1:0] stream_mem [0:STREAM_LEN-1];

    task feed_one_dense_frame;
        begin
            @(negedge clk);
            dense_sample_valid = 1;
            dense_x_in = stream_mem[dense_frames_fed];
            dense_frames_fed = dense_frames_fed + 1;
            @(posedge clk); #1;
        end
    endtask

    initial begin
        clk = 0; rst_n = 0;
        load_template = 0; load_index = 0; load_value = 0;
        dense_sample_valid = 0; dense_x_in = 0;
        seq_run_valid = 0; seq_run_value = 0; seq_run_length = 0;
        dense_frames_fed = 0; total_driven_cycles = 0;
        n_checkpoints = 0; n_mismatches = 0;

        tmpl_file   = $fopen("fixtures/dtw_template.txt", "r");
        stream_file = $fopen("fixtures/dtw_stream.txt", "r");
        runs_file   = $fopen("fixtures/dtw_stream_runs.txt", "r");
        if (tmpl_file == 0 || stream_file == 0 || runs_file == 0) begin
            $display("ERROR: could not open input files");
            $finish;
        end

        for (i = 0; i < STREAM_LEN; i = i + 1)
            scan_ok = $fscanf(stream_file, "%d", stream_mem[i]);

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
        @(negedge clk); load_template = 0; @(posedge clk); #1;

        for (r = 0; r < NUM_RUNS; r = r + 1) begin
            scan_ok = $fscanf(runs_file, "%d %d", run_v, run_l);

            @(negedge clk);
            seq_run_valid  = 1;
            seq_run_value  = run_v;
            seq_run_length = run_l;
            @(posedge clk); #1;
   
            if (seq_cycle_pulse) total_driven_cycles = total_driven_cycles + 1;
            seq_run_valid = 0;

            for (i = 0; i < run_l; i = i + 1) begin
                feed_one_dense_frame;
                if (seq_cycle_pulse) total_driven_cycles = total_driven_cycles + 1;
            end
            while (seq_run_busy) begin
                @(negedge clk); @(posedge clk); #1;
                if (seq_cycle_pulse) total_driven_cycles = total_driven_cycles + 1;
            end

            dense_sample_valid = 0;

            n_checkpoints = n_checkpoints + 1;
            for (i = 0; i < NUM_PES; i = i + 1) begin
                if (array_dense.cost_chain[i] !== array_runs.cost_chain[i]) begin
                    $display("FAIL run #%0d (value=%0d length=%0d): cost_chain[%0d] dense=%0d runs=%0d",
                              r, run_v, run_l, i, array_dense.cost_chain[i], array_runs.cost_chain[i]);
                    n_mismatches = n_mismatches + 1;
                end
            end
        end

        $display("---");
        $display("Runs processed: %0d, checkpoints: %0d", NUM_RUNS, n_checkpoints);
        if (n_mismatches == 0)
            $display("RESULT: PASS -- run-driven array state matched dense reference exactly at every run boundary");
        else
            $display("RESULT: FAIL -- %0d mismatch(es)", n_mismatches);
        $display("Dense frames fed: %0d, array cycles actually driven (run side): %0d", dense_frames_fed, total_driven_cycles);
        $display("Cycle reduction: %0d / %0d = %.1f%% of frame count", total_driven_cycles, dense_frames_fed,
                  100.0 * total_driven_cycles / dense_frames_fed);

        $fclose(tmpl_file);
        $fclose(stream_file);
        $fclose(runs_file);
        $finish;
    end

endmodule
