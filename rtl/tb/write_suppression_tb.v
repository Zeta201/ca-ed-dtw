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

// Confirms in RTL the per-register write-suppression rate that model/pe_write_suppression.py
// predicted in Python, using run_sequencer_tb.v's drive sequence plus per-PE hierarchical probes.

`timescale 1ns/1ps

module write_suppression_tb;

    localparam NUM_PES     = 40;
    localparam COST_WIDTH  = 24;
    localparam VALUE_WIDTH = 16;
    localparam LENGTH_WIDTH = 16;
    localparam NUM_RUNS    = 138;

    reg clk, rst_n;
    reg load_template;
    reg [$clog2(NUM_PES)-1:0] load_index;
    reg signed [VALUE_WIDTH-1:0] load_value;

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

    wire probe_valid_in  [0:NUM_PES-1];
    wire probe_cost_noop [0:NUM_PES-1];
    wire probe_diag_noop [0:NUM_PES-1];
    wire probe_x_noop    [0:NUM_PES-1];
    genvar gi;
    generate
        for (gi = 0; gi < NUM_PES; gi = gi + 1) begin : probe
            assign probe_valid_in[gi]  = array_runs.pe_row[gi].pe_inst.valid_in;
            assign probe_cost_noop[gi] = array_runs.pe_row[gi].pe_inst.cost_noop;
            assign probe_diag_noop[gi] = array_runs.pe_row[gi].pe_inst.diag_noop;
            assign probe_x_noop[gi]    = array_runs.pe_row[gi].pe_inst.x_noop;
        end
    endgenerate

    integer tmpl_file, runs_file;
    integer tmpl_val, scan_ok, idx, i, r, run_v, run_l;
    integer total_driven_cycles;

    integer cost_writes_total, cost_writes_suppressed;
    integer diag_writes_total, diag_writes_suppressed;
    integer x_writes_total,    x_writes_suppressed;

    task sample_suppression;
        integer p;
        begin
            for (p = 0; p < NUM_PES; p = p + 1) begin
                if (probe_valid_in[p]) begin
                    cost_writes_total = cost_writes_total + 1;
                    if (probe_cost_noop[p])
                        cost_writes_suppressed = cost_writes_suppressed + 1;

                    diag_writes_total = diag_writes_total + 1;
                    if (probe_diag_noop[p])
                        diag_writes_suppressed = diag_writes_suppressed + 1;

                    x_writes_total = x_writes_total + 1;
                    if (probe_x_noop[p])
                        x_writes_suppressed = x_writes_suppressed + 1;
                end
            end
        end
    endtask

    initial begin
        clk=0; rst_n=0; load_template=0; load_index=0; load_value=0;
        seq_run_valid=0; seq_run_value=0; seq_run_length=0;
        total_driven_cycles=0;
        cost_writes_total=0; cost_writes_suppressed=0;
        diag_writes_total=0; diag_writes_suppressed=0;
        x_writes_total=0;    x_writes_suppressed=0;

        tmpl_file = $fopen("fixtures/dtw_template.txt", "r");
        runs_file = $fopen("fixtures/dtw_stream_runs.txt", "r");
        if (tmpl_file == 0 || runs_file == 0) begin
            $display("ERROR: could not open input files");
            $finish;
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
        @(negedge clk); load_template = 0; @(posedge clk); #1;

        for (r = 0; r < NUM_RUNS; r = r + 1) begin
            scan_ok = $fscanf(runs_file, "%d %d", run_v, run_l);

            @(negedge clk);
            seq_run_valid  = 1;
            seq_run_value  = run_v;
            seq_run_length = run_l;
            @(posedge clk); #1;
            if (seq_cycle_pulse) begin
                total_driven_cycles = total_driven_cycles + 1;
                sample_suppression;
            end
            seq_run_valid = 0;

            for (i = 0; i < run_l; i = i + 1) begin
                @(negedge clk); @(posedge clk); #1;
                if (seq_cycle_pulse) begin
                    total_driven_cycles = total_driven_cycles + 1;
                    sample_suppression;
                end
            end
            while (seq_run_busy) begin
                @(negedge clk); @(posedge clk); #1;
                if (seq_cycle_pulse) begin
                    total_driven_cycles = total_driven_cycles + 1;
                    sample_suppression;
                end
            end
        end

        $display("---");
        $display("Driven cycles: %0d", total_driven_cycles);
        $display("Final best_cost_so_far: %0d (must match the already-verified 52)", runs_best_cost_so_far);
        $display("---");
        $display("cost_reg: %0d/%0d writes suppressed (%.1f%%)",
                  cost_writes_suppressed, cost_writes_total,
                  100.0 * cost_writes_suppressed / cost_writes_total);
        $display("diag_reg: %0d/%0d writes suppressed (%.1f%%)",
                  diag_writes_suppressed, diag_writes_total,
                  100.0 * diag_writes_suppressed / diag_writes_total);
        $display("x_out:    %0d/%0d writes suppressed (%.1f%%)",
                  x_writes_suppressed, x_writes_total,
                  100.0 * x_writes_suppressed / x_writes_total);

        if (runs_best_cost_so_far !== 52) begin
            $display("RESULT: FAIL -- best_cost_so_far does not match the already-verified value");
        end else begin
            $display("RESULT: PASS -- matches the already-verified best_cost_so_far=52 with write suppression active");
        end

        $fclose(tmpl_file);
        $fclose(runs_file);
        $finish;
    end

endmodule
