# Copyright 2026 Dinitha Wijewardhana
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""
Runs a randomized stress test for the run sequencer's early-exit mechanism.
Builds a fresh Verilog testbench per trial comparing a dense reference array
against a run-driven array, and reports how many random trials pass.
"""

import os
import subprocess

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
RTL_DIR = os.path.dirname(HERE)
SRC_DIR = os.path.join(RTL_DIR, "src")

TB_TEMPLATE = '''
`timescale 1ns/1ps
module stress_tb;
    localparam NUM_PES = {num_pes};
    localparam COST_WIDTH = 24;
    localparam VALUE_WIDTH = 16;
    localparam LENGTH_WIDTH = 16;
    localparam STREAM_LEN = {stream_len};
    localparam NUM_RUNS = {num_runs};

    reg clk, rst_n;
    reg load_template;
    reg [$clog2(NUM_PES)-1:0] load_index;
    reg signed [VALUE_WIDTH-1:0] load_value;

    reg dense_sample_valid;
    reg signed [VALUE_WIDTH-1:0] dense_x_in;
    wire [COST_WIDTH-1:0] dense_final_cost, dense_best_cost_so_far;
    wire dense_all_settled_unused;

    dtw_array #(.NUM_PES(NUM_PES), .COST_WIDTH(COST_WIDTH), .VALUE_WIDTH(VALUE_WIDTH)) array_dense (
        .clk(clk), .rst_n(rst_n),
        .load_template(load_template), .load_index(load_index), .load_value(load_value),
        .sample_valid(dense_sample_valid), .x_in(dense_x_in),
        .final_cost(dense_final_cost), .best_cost_so_far(dense_best_cost_so_far),
        .all_settled(dense_all_settled_unused)
    );

    reg seq_run_valid;
    reg signed [VALUE_WIDTH-1:0] seq_run_value;
    reg [LENGTH_WIDTH-1:0] seq_run_length;
    wire seq_sample_valid;
    wire signed [VALUE_WIDTH-1:0] seq_x_in;
    wire seq_run_busy, seq_cycle_pulse, runs_all_settled;
    wire [COST_WIDTH-1:0] runs_final_cost, runs_best_cost_so_far;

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
    integer tmpl_val, scan_ok, idx, i, r, run_v, run_l;
    integer dense_frames_fed, total_driven_cycles, n_mismatches;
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
        clk=0; rst_n=0; load_template=0; load_index=0; load_value=0;
        dense_sample_valid=0; dense_x_in=0;
        seq_run_valid=0; seq_run_value=0; seq_run_length=0;
        dense_frames_fed=0; total_driven_cycles=0; n_mismatches=0;

        tmpl_file = $fopen("{tmpl_path}", "r");
        stream_file = $fopen("{stream_path}", "r");
        runs_file = $fopen("{runs_path}", "r");

        for (i=0;i<STREAM_LEN;i=i+1) scan_ok = $fscanf(stream_file, "%d", stream_mem[i]);

        repeat(3) @(posedge clk); #1;
        rst_n=1; @(posedge clk); #1;

        idx=0;
        while ($fscanf(tmpl_file, "%d", tmpl_val)==1) begin
            @(negedge clk); load_template=1; load_index=idx[$clog2(NUM_PES)-1:0]; load_value=tmpl_val;
            @(posedge clk); #1; idx=idx+1;
        end
        @(negedge clk); load_template=0; @(posedge clk); #1;

        for (r=0;r<NUM_RUNS;r=r+1) begin
            scan_ok = $fscanf(runs_file, "%d %d", run_v, run_l);
            @(negedge clk); seq_run_valid=1; seq_run_value=run_v; seq_run_length=run_l;
            @(posedge clk); #1;
            // run_sequencer fires the run's first cycle_pulse on this same edge;
            // it must be counted here or every run's first driven cycle is lost.
            if (seq_cycle_pulse) total_driven_cycles=total_driven_cycles+1;
            seq_run_valid=0;

            for (i=0;i<run_l;i=i+1) begin
                feed_one_dense_frame;
                if (seq_cycle_pulse) total_driven_cycles=total_driven_cycles+1;
            end
            while (seq_run_busy) begin
                @(negedge clk); @(posedge clk); #1;
                if (seq_cycle_pulse) total_driven_cycles=total_driven_cycles+1;
            end
            dense_sample_valid=0;

            for (i=0;i<NUM_PES;i=i+1) begin
                if (array_dense.cost_chain[i] !== array_runs.cost_chain[i]) begin
                    n_mismatches = n_mismatches+1;
                end
            end
        end

        if (n_mismatches==0) $display("TRIAL_PASS driven=%0d frames=%0d", total_driven_cycles, dense_frames_fed);
        else $display("TRIAL_FAIL mismatches=%0d", n_mismatches);
        $finish;
    end
endmodule
'''


def run_stress_tests(n_trials=30, seed=123):
    rng = np.random.default_rng(seed)
    results = []

    for trial in range(n_trials):
        n_template_runs = rng.integers(3, 15)
        template_run_vals = rng.integers(-5, 6, size=n_template_runs)
        template_run_lens = rng.integers(1, 8, size=n_template_runs)
        template = np.repeat(template_run_vals, template_run_lens)
        num_pes = len(template)

        n_stream_runs = rng.integers(10, 40)
        stream_run_vals = rng.integers(-5, 6, size=n_stream_runs)
        stream_run_lens = rng.integers(1, 20, size=n_stream_runs)
        stream = np.repeat(stream_run_vals, stream_run_lens)
        stream_len = len(stream)

        d = os.path.join(HERE, f"t{trial}")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "template.txt"), "w") as f:
            f.write("\n".join(str(v) for v in template))
        with open(os.path.join(d, "stream.txt"), "w") as f:
            f.write("\n".join(str(v) for v in stream))
        with open(os.path.join(d, "runs.txt"), "w") as f:
            f.write("\n".join(f"{v} {l}" for v, l in zip(stream_run_vals, stream_run_lens)))

        tb_src = TB_TEMPLATE.format(
            num_pes=num_pes, stream_len=stream_len, num_runs=n_stream_runs,
            tmpl_path=os.path.join(d, "template.txt"),
            stream_path=os.path.join(d, "stream.txt"),
            runs_path=os.path.join(d, "runs.txt"),
        )
        tb_path = os.path.join(d, "tb.v")
        with open(tb_path, "w") as f:
            f.write(tb_src)

        sim_out = os.path.join(d, "sim.out")
        compile_proc = subprocess.run(
            ["iverilog", "-o", sim_out,
             os.path.join(SRC_DIR, "dtw_pe.v"),
             os.path.join(SRC_DIR, "dtw_array.v"),
             os.path.join(SRC_DIR, "run_sequencer.v"),
             tb_path],
            capture_output=True, text=True,
        )
        if compile_proc.returncode != 0 and "error" in compile_proc.stderr.lower():
            results.append((trial, "COMPILE_ERROR", compile_proc.stderr[:200]))
            continue

        run_proc = subprocess.run(["vvp", sim_out], capture_output=True, text=True)
        out = run_proc.stdout
        if "TRIAL_PASS" in out:
            results.append((trial, "PASS", out.strip().split("\n")[-1]))
        else:
            results.append((trial, "FAIL", out.strip()))

    return results


if __name__ == "__main__":
    results = run_stress_tests()
    n_pass = sum(1 for _, status, _ in results if status == "PASS")
    print(f"Randomized stress test {n_pass}/{len(results)} trials passed")
    for trial, status, info in results:
        marker = "ok" if status == "PASS" else "PROBLEM"
        print(f"  trial {trial} {marker} {info}")
