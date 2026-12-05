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
Runs a phase 1 go/no-go kill test on real Speech Commands audio (mini_speech_commands subset).
Decimates audio to 1 kHz to keep the O(n*m) dense DTW reference tractable in Python,
discarding speech energy above roughly 500 Hz as an accepted limitation.
"""

import glob
import os
import time

import numpy as np
import jax.numpy as jnp
from scipy.io import wavfile
from scipy.signal import decimate

import swavelet
from run_encoder import encode_all_channels, runs_to_dense, compression_ratio
from run_dtw import dense_dtw, subsequence_dtw
from run_trie import RunPrefixTrie
from confidence_controller import ConfidenceAdaptiveController

DATA_ROOT = "data/mini_speech_commands"
CLASSES = ["down", "go", "left", "no", "right", "stop", "up", "yes"]
TARGET_SR = 1000
N_CHANNELS = 16
N_TEMPLATES_PER_CLASS = 2
N_TEST_STREAMS_PER_CLASS = 2
DELTAS = [0, 1, 2, 4]


def load_and_decimate(path, target_sr=TARGET_SR):
    sr, data = wavfile.read(path)
    factor = sr // target_sr
    assert sr % target_sr == 0, f"sample rate {sr} not evenly divisible by target {target_sr}"
    decimated = decimate(data.astype(np.float64), factor, ftype="fir", zero_phase=True)
    decimated = decimated / (np.abs(decimated).max() + 1e-9)
    return jnp.array(decimated)


def encode_clip(wav, signal):
    spikes = wav.get_spike_trains(wav.params, signal)
    return np.array(spikes["spike_trains_pos"]), np.array(spikes["spike_trains_neg"])


def pick_active_channel(spike_pos, spike_neg):
    """Picks the channel with the most spike activity. A hardcoded index can be
    dead for a given dt/filterbank config and silently produce a trivial match."""
    activity = spike_pos.sum(axis=1) + spike_neg.sum(axis=1)
    return int(np.argmax(activity))


def main():
    wav = swavelet.SpikingDoTWavelet(n_channels=N_CHANNELS, dt=1.0 / TARGET_SR)

    class_files = {}
    for cls in CLASSES:
        files = sorted(glob.glob(os.path.join(DATA_ROOT, cls, "*.wav")))
        class_files[cls] = files
    print(f"Loaded file lists for {len(CLASSES)} classes, "
          f"{sum(len(v) for v in class_files.values())} total files available.")

    print(f"\nEncoding {N_TEMPLATES_PER_CLASS} template(s) + {N_TEST_STREAMS_PER_CLASS} "
          f"test stream(s) per class at {TARGET_SR} Hz, {N_CHANNELS} channels...")
    t0 = time.time()
    templates = {}
    test_streams = {}
    for cls in CLASSES:
        templates[cls] = []
        test_streams[cls] = []
        for f in class_files[cls][:N_TEMPLATES_PER_CLASS]:
            sig = load_and_decimate(f)
            sp, sn = encode_clip(wav, sig)
            templates[cls].append((sp, sn))
        for f in class_files[cls][N_TEMPLATES_PER_CLASS:N_TEMPLATES_PER_CLASS + N_TEST_STREAMS_PER_CLASS]:
            sig = load_and_decimate(f)
            sp, sn = encode_clip(wav, sig)
            test_streams[cls].append((sp, sn))
    print(f"Encoding done in {time.time() - t0:.1f}s.")

    all_activity = np.zeros(N_CHANNELS)
    for cls in CLASSES:
        for sp, sn in templates[cls]:
            all_activity += sp.sum(axis=1) + sn.sum(axis=1)
    print(f"Total spike activity per channel across all templates: {all_activity.astype(int).tolist()}")
    dead_channels = [c for c in range(N_CHANNELS) if all_activity[c] == 0]
    if dead_channels:
        print(f"Channels {dead_channels} are dead (zero spikes) at this dt/filterbank config -- "
              f"excluded from the representative-channel choice below.")

    print("\n=== Phase 1a: run-length vs. frame-based (real audio) ===")
    template_channel = {}
    for cls in CLASSES:
        sp0, sn0 = templates[cls][0]
        template_channel[cls] = pick_active_channel(sp0, sn0)
    print(f"  Representative (most-active) channel per class: {template_channel}")

    for delta in DELTAS:
        ratios = []
        rel_cost_increases = []
        for cls in CLASSES:
            ch = template_channel[cls]
            sp_t, sn_t = templates[cls][0]
            template_runs = encode_all_channels(sp_t, sn_t, delta=0)[ch]
            template_dense = runs_to_dense(template_runs)
            for sp, sn in test_streams[cls]:
                runs = encode_all_channels(sp, sn, delta=delta)[ch]
                runs0 = encode_all_channels(sp, sn, delta=0)[ch]
                n_frames = sp.shape[1]
                ratios.append(compression_ratio(n_frames, runs))

                dense_full = runs_to_dense(runs0)
                dense_coarse = runs_to_dense(runs)
                cost_full, _ = subsequence_dtw(dense_full, template_dense)
                cost_coarse, _ = subsequence_dtw(dense_coarse, template_dense)
                if cost_full > 1e-6:
                    rel_cost_increases.append((cost_coarse - cost_full) / cost_full)
                else:
                    rel_cost_increases.append(0.0 if cost_coarse <= 1e-6 else float("inf"))
        print(f"  delta={delta}: mean runs/frames={np.mean(ratios):.4f}  "
              f"mean relative DTW-cost increase vs delta=0={np.mean(rel_cost_increases):+.2%}")

    print(f"\n=== Phase 1b: trie-sharing across {len(CLASSES) * N_TEMPLATES_PER_CLASS} real templates ===")
    trie = RunPrefixTrie(eps=1)
    for cls in CLASSES:
        ch = template_channel[cls]
        for i, (sp, sn) in enumerate(templates[cls]):
            run_values = [v for v, _ in encode_all_channels(sp, sn, delta=0)[ch]]
            trie.insert(f"{cls}_{i}", run_values)
    independent, shared, reduction = trie.compute_reduction()
    print(f"  independent work units={independent}  trie nodes={shared}  reduction={reduction:.1%}")

    print("\n=== Phase 1c: confidence-adaptive delta on a real match (yes-class stream vs yes-class template) ===")

    cls = "yes"
    ch = template_channel[cls]
    sp_t, sn_t = templates[cls][0]
    template_dense = runs_to_dense(encode_all_channels(sp_t, sn_t, delta=0)[ch])
    sp, sn = test_streams[cls][0]
    stream_dense = runs_to_dense(encode_all_channels(sp, sn, delta=0)[ch])
    n, m = len(stream_dense), len(template_dense)
    D = np.full((n + 1, m + 1), np.inf)
    D[:, 0] = 0.0
    for i in range(1, n + 1):
        for j in range(1, m + 1):
            cost = abs(stream_dense[i - 1] - template_dense[j - 1])
            D[i, j] = cost + min(D[i - 1, j], D[i, j - 1], D[i - 1, j - 1])
    best_partial_per_t = D[:, m]
    finite_costs = best_partial_per_t[np.isfinite(best_partial_per_t)]
    rejection_threshold = float(np.percentile(finite_costs, 90))
    ctrl = ConfidenceAdaptiveController(delta_min=0, delta_max=6, rejection_threshold=rejection_threshold)
    print(f"  (calibrated rejection_threshold={rejection_threshold:.1f}, "
          f"observed cost range=[{finite_costs.min():.1f}, {finite_costs.max():.1f}])")
    sample_ts = np.linspace(0, n, 8, dtype=int)[1:]
    for t in sample_ts:
        cost = best_partial_per_t[min(t, n)]
        if np.isfinite(cost):
            conf = ctrl.confidence(cost)
            delta = ctrl.delta_for(cost)
            print(f"  t={t:4d}  best_full_match_cost_so_far={cost:7.2f}  "
                  f"confidence={conf:.2f}  adaptive_delta={delta:.2f}")

    print("\nPhase 1 kill test complete.")


if __name__ == "__main__":
    main()
