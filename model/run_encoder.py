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

"""Decodes spiking bandpass-wavelet features into integer levels, then merges
adjacent levels within delta into (value, length) runs for run_dtw.py."""

import numpy as np


def decode_levels(spike_pos, spike_neg):
    """Takes spike_pos/spike_neg as [n_channels, T] binary arrays and returns [n_channels, T] integer levels."""
    return np.cumsum(spike_pos.astype(np.int64) - spike_neg.astype(np.int64), axis=-1)


def encode_runs(levels, delta=0):
    """Takes a 1D integer array of levels for a single channel. A run continues
    while |levels[t] - run_start_value| <= delta. Returns a list of
    (value, length) tuples, where value is the run's starting level, not an average."""
    if len(levels) == 0:
        return []
    runs = []
    run_start_value = levels[0]
    run_length = 1
    for t in range(1, len(levels)):
        if abs(int(levels[t]) - int(run_start_value)) <= delta:
            run_length += 1
        else:
            runs.append((int(run_start_value), run_length))
            run_start_value = levels[t]
            run_length = 1
    runs.append((int(run_start_value), run_length))
    return runs


def encode_all_channels(spike_pos, spike_neg, delta=0):
    """Returns a list of per-channel run lists, each a list of (value, length) tuples."""
    levels = decode_levels(spike_pos, spike_neg)
    return [encode_runs(levels[c], delta=delta) for c in range(levels.shape[0])]


def runs_to_dense(runs):
    """Reverses encode_runs, expanding runs back into a dense array for validating
    run-based DTW against brute-force dense DTW."""
    out = []
    for value, length in runs:
        out.extend([value] * length)
    return np.array(out, dtype=np.int64)


def compression_ratio(dense_length, runs):
    """Computes the ratio of run count to original frame count, the core Phase 1 metric."""
    return len(runs) / dense_length if dense_length > 0 else 1.0
