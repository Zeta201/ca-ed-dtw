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
Regenerates the Verilog testbench fixture files under rtl/fixtures/ from raw
Speech Commands audio. Testbenches in rtl/tb/ treat these as golden references.
"""

import glob
import os

import numpy as np
import jax.numpy as jnp
from scipy.io import wavfile
from scipy.signal import decimate
import swavelet

import sys
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "model"))
from run_encoder import decode_levels, encode_runs

HERE = os.path.dirname(os.path.abspath(__file__))
DATA_ROOT = os.path.join(HERE, "..", "..", "model", "data", "mini_speech_commands")
OUT_DIR = os.path.join(HERE, "..", "fixtures")
TARGET_SR = 1000
N_CHANNELS = 16


def load_and_decimate(path, target_sr=TARGET_SR):
    sr, data = wavfile.read(path)
    factor = sr // target_sr
    dec = decimate(data.astype(np.float64), factor, ftype="fir", zero_phase=True)
    return jnp.array(dec / (np.abs(dec).max() + 1e-9))


def encode_clip(wav, signal):
    spikes = wav.get_spike_trains(wav.params, signal)
    return np.array(spikes["spike_trains_pos"]), np.array(spikes["spike_trains_neg"])


def pick_active_channel(spike_pos, spike_neg):
    activity = spike_pos.sum(axis=1) + spike_neg.sum(axis=1)
    return int(np.argmax(activity))


def main():
    wav = swavelet.SpikingDoTWavelet(n_channels=N_CHANNELS, dt=1.0 / TARGET_SR)
    files = sorted(glob.glob(os.path.join(DATA_ROOT, "yes", "*.wav")))

    first_clip_path = files[0]
    sig = load_and_decimate(first_clip_path)
    sp, sn = encode_clip(wav, sig)
    ch = pick_active_channel(sp, sn)
    levels = decode_levels(sp[ch : ch + 1], sn[ch : ch + 1])[0]
    runs = encode_runs(levels, delta=0)

    with open(os.path.join(OUT_DIR, "stimulus.txt"), "w") as f:
        for p, n in zip(sp[ch].astype(int), sn[ch].astype(int)):
            f.write(f"{p} {n}\n")
    with open(os.path.join(OUT_DIR, "expected_runs.txt"), "w") as f:
        for v, l in runs:
            f.write(f"{v} {l}\n")
    print(f"run_encoder fixtures: {len(sp[ch])} samples, {len(runs)} runs, channel {ch}")

    template_clip_path = files[0]
    sig_t = load_and_decimate(template_clip_path)
    sp_t, sn_t = encode_clip(wav, sig_t)
    ch_t = pick_active_channel(sp_t, sn_t)
    template_source_levels = decode_levels(sp_t[ch_t : ch_t + 1], sn_t[ch_t : ch_t + 1])[0]

    nz = np.nonzero(np.diff(template_source_levels))[0]
    start = max(0, nz[0] - 5)
    template = template_source_levels[start : start + 40]

    stream_clip_path = files[1]
    sig2 = load_and_decimate(stream_clip_path)
    sp2, sn2 = encode_clip(wav, sig2)
    ch2 = pick_active_channel(sp2, sn2)
    stream_levels = decode_levels(sp2[ch2 : ch2 + 1], sn2[ch2 : ch2 + 1])[0]

    with open(os.path.join(OUT_DIR, "dtw_template.txt"), "w") as f:
        for v in template:
            f.write(f"{int(v)}\n")
    with open(os.path.join(OUT_DIR, "dtw_stream.txt"), "w") as f:
        for v in stream_levels:
            f.write(f"{int(v)}\n")

    n, m = len(stream_levels), len(template)
    D = np.full((n + 1, m + 1), np.inf)
    D[:, 0] = 0.0
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            cost = abs(stream_levels[i - 1] - template[j - 1])
            D[i, j] = cost + min(D[i - 1, j], D[i, j - 1], D[i - 1, j - 1])
    final_cost_trace = D[1:, m]
    best_so_far_trace = np.minimum.accumulate(final_cost_trace)

    INF_SENTINEL = 2**24 - 1
    with open(os.path.join(OUT_DIR, "dtw_expected_trace.txt"), "w") as f:
        for fc, bsf in zip(final_cost_trace, best_so_far_trace):
            fc_i = INF_SENTINEL if not np.isfinite(fc) else int(fc)
            bsf_i = INF_SENTINEL if not np.isfinite(bsf) else int(bsf)
            f.write(f"{fc_i} {bsf_i}\n")

    stream_runs = encode_runs(stream_levels, delta=0)
    with open(os.path.join(OUT_DIR, "dtw_stream_runs.txt"), "w") as f:
        for v, l in stream_runs:
            f.write(f"{v} {l}\n")

    print(f"dtw fixtures: template {len(template)} frames, stream {len(stream_levels)} "
          f"frames, {len(stream_runs)} runs, final answer {int(best_so_far_trace[-1])}")


if __name__ == "__main__":
    main()
