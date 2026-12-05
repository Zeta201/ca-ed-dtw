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

"""Cycle-accurate Python model of dtw_pe.v/dtw_array.v with per-register write suppression added."""

import numpy as np

COST_WIDTH = 24
INF = (1 << COST_WIDTH) - 1


class SystolicArraySim:
    """Mirrors dtw_pe.v/dtw_array.v cycle-by-cycle with optional per-register write suppression via suppress_mode."""

    def __init__(self, template, suppress_mode=False):
        self.template = list(template)
        self.n = len(template)
        self.cost_reg = [INF] * self.n
        self.diag_reg = [INF] * self.n
        self.x_out = [0] * self.n
        self.valid_out = [False] * self.n
        self.suppress_mode = suppress_mode
        self.best_cost_so_far = INF
        self.cost_writes_total = 0
        self.cost_writes_suppressed = 0
        self.diag_writes_total = 0
        self.diag_writes_suppressed = 0
        self.x_writes_total = 0
        self.x_writes_suppressed = 0

    def step(self, sample_valid, x_in):
        n = self.n
        new_cost = [None] * n
        new_diag = [None] * n
        stable = [False] * n
        valid_in = [False] * n
        x_this = [0] * n

        for g in range(n):
            is_first = (g == 0)
            v_in = sample_valid if is_first else self.valid_out[g - 1]
            xin = x_in if is_first else self.x_out[g - 1]
            cost_left_in = 0 if is_first else self.cost_reg[g - 1]
            valid_in[g] = v_in
            x_this[g] = xin

            d = abs(xin - self.template[g])
            left_val = 0 if is_first else cost_left_in
            diag_val = 0 if is_first else self.diag_reg[g]
            chosen_min = min(self.cost_reg[g], left_val, diag_val)
            nc = INF if chosen_min >= INF else chosen_min + d
            new_cost[g] = nc
            new_diag[g] = left_val
            stable[g] = bool(v_in) and (nc == self.cost_reg[g])

        new_valid_out = [False] * n
        new_x_out = [0] * n
        for g in range(n):
            new_valid_out[g] = valid_in[g]
            if valid_in[g]:
                cost_noop = (new_cost[g] == self.cost_reg[g])
                diag_noop = (new_diag[g] == self.diag_reg[g])
                x_noop = (x_this[g] == self.x_out[g])

                self.cost_writes_total += 1
                self.diag_writes_total += 1
                self.x_writes_total += 1

                if cost_noop:
                    self.cost_writes_suppressed += 1
                if diag_noop:
                    self.diag_writes_suppressed += 1
                if x_noop:
                    self.x_writes_suppressed += 1

                if not (self.suppress_mode and cost_noop):
                    self.cost_reg[g] = new_cost[g]
                if not (self.suppress_mode and diag_noop):
                    self.diag_reg[g] = new_diag[g]
                if not (self.suppress_mode and x_noop):
                    new_x_out[g] = x_this[g]
                else:
                    new_x_out[g] = self.x_out[g]
            else:
                new_x_out[g] = self.x_out[g]

        self.valid_out = new_valid_out
        self.x_out = new_x_out

        all_settled = all(stable)
        final_cost = self.cost_reg[-1]
        if self.valid_out[-1] and final_cost < self.best_cost_so_far:
            self.best_cost_so_far = final_cost
        return final_cost, all_settled


def run_dense(template, stream, suppress_mode=False):
    arr = SystolicArraySim(template, suppress_mode=suppress_mode)
    finals = []
    settles = []
    for x in stream:
        fc, settled = arr.step(True, int(x))
        finals.append(fc)
        settles.append(settled)
    return arr, finals, settles


def run_with_run_level_exit(template, runs, suppress_mode=False):
    """Replays run_sequencer.v's run-then-gap drive sequence with optional per-register write suppression via suppress_mode."""
    arr = SystolicArraySim(template, suppress_mode=suppress_mode)
    driven_cycles = 0
    for value, length in runs:
        remaining = length
        while remaining > 0:
            fc, settled = arr.step(True, int(value))
            driven_cycles += 1
            remaining -= 1
            if settled:
                break
        arr.step(False, 0)
    return arr, driven_cycles


def self_test():
    rng = np.random.default_rng(7)
    n_mismatches = 0

    for trial in range(300):
        n_pes = int(rng.integers(3, 25))
        template = rng.integers(-5, 6, size=n_pes)
        stream_len = int(rng.integers(20, 200))
        stream = []
        while len(stream) < stream_len:
            v = int(rng.integers(-5, 6))
            run_len = int(rng.integers(1, 40))
            stream.extend([v] * run_len)
        stream = stream[:stream_len]

        base, base_finals, _ = run_dense(template, stream, suppress_mode=False)
        supp, supp_finals, _ = run_dense(template, stream, suppress_mode=True)

        if base_finals != supp_finals:
            n_mismatches += 1
            print(f"MISMATCH (dense final_cost trace) trial {trial}")
        if base.cost_reg != supp.cost_reg or base.diag_reg != supp.diag_reg or base.x_out != supp.x_out:
            n_mismatches += 1
            print(f"MISMATCH (dense register state) trial {trial}: "
                  f"base.cost_reg={base.cost_reg} supp.cost_reg={supp.cost_reg}")
        if base.best_cost_so_far != supp.best_cost_so_far:
            n_mismatches += 1
            print(f"MISMATCH (dense best_cost_so_far) trial {trial}")

    for trial in range(300):
        n_pes = int(rng.integers(3, 15))
        template = rng.integers(-5, 6, size=n_pes)
        n_runs = int(rng.integers(5, 20))
        runs = [(int(rng.integers(-5, 6)), int(rng.integers(1, 30))) for _ in range(n_runs)]

        base, base_driven = run_with_run_level_exit(template, runs, suppress_mode=False)
        supp, supp_driven = run_with_run_level_exit(template, runs, suppress_mode=True)

        if base.cost_reg != supp.cost_reg or base.diag_reg != supp.diag_reg:
            n_mismatches += 1
            print(f"MISMATCH (run-boundary) trial {trial}: base={base.cost_reg} supp={supp.cost_reg}")
        if base.best_cost_so_far != supp.best_cost_so_far:
            n_mismatches += 1
            print(f"MISMATCH (run-boundary best_cost_so_far) trial {trial}")
        if base_driven != supp_driven:
            n_mismatches += 1
            print(f"MISMATCH (run-level driven-cycle count changed) trial {trial}: "
                  f"base={base_driven} supp={supp_driven}")

    t1_template = [-5, 4, -1, -1, -1, -2, 1, -2]
    t1_runs = [(-5, 25), (-3, 18)]
    base, _ = run_with_run_level_exit(t1_template, t1_runs, suppress_mode=False)
    supp, _ = run_with_run_level_exit(t1_template, t1_runs, suppress_mode=True)
    if base.cost_reg != supp.cost_reg:
        n_mismatches += 1
        print(f"MISMATCH (attempt-1 counterexample, replayed): base={base.cost_reg} supp={supp.cost_reg}")

    t2_template = [2, 1, -5]
    t2_stream = [-3] * 11 + [-4]
    base, base_f, _ = run_dense(t2_template, t2_stream, suppress_mode=False)
    supp, supp_f, _ = run_dense(t2_template, t2_stream, suppress_mode=True)
    if base.cost_reg != supp.cost_reg or base_f != supp_f:
        n_mismatches += 1
        print(f"MISMATCH (attempt-2 counterexample, replayed): base={base.cost_reg} supp={supp.cost_reg}")

    if n_mismatches == 0:
        print("pe_write_suppression.self_test: all checks passed "
              "(300 dense no-gap trials, 300 run-level-exit trials, plus both "
              "attempt-1 and attempt-2 counterexamples replayed and now passing)")
    else:
        raise AssertionError(f"pe_write_suppression.self_test: {n_mismatches} mismatch(es) -- see above")


if __name__ == "__main__":
    self_test()
