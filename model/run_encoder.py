"""Run-length encoder for spiking bandpass-wavelet features. Decodes spike
trains into integer levels, then merges adjacent levels within delta into
(value, length) runs for run_dtw.py."""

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
    """Inverse of encode_runs. Used only for validating run-based DTW against
    brute-force dense DTW."""
    out = []
    for value, length in runs:
        out.extend([value] * length)
    return np.array(out, dtype=np.int64)


def compression_ratio(dense_length, runs):
    """Ratio of run count to original frame count, the core Phase 1 metric."""
    return len(runs) / dense_length if dense_length > 0 else 1.0
