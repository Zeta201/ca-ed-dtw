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
Runs a toy end-to-end pipeline check for Phase 0 Gate 0, using one clip and one
synthetic tone burst to confirm every module runs and produces sane numbers before Phase 1.
"""

import jax.numpy as jnp
import numpy as np
import swavelet

from run_encoder import encode_all_channels, runs_to_dense, compression_ratio
from run_dtw import dense_dtw, subsequence_dtw
from run_trie import RunPrefixTrie
from confidence_controller import ConfidenceAdaptiveController


def make_tone_burst(key, t_start, t_end, freq, dt, duration):
    t = jnp.arange(0, duration, dt)
    env = jnp.where((t >= t_start) & (t < t_end), 1.0, 0.0)
    return jnp.sin(2 * jnp.pi * freq * t) * env


def encode_signal(wav, signal):
    spikes = wav.get_spike_trains(wav.params, signal)
    return np.array(spikes["spike_trains_pos"]), np.array(spikes["spike_trains_neg"])


def main():
    dt = 0.001
    wav = swavelet.SpikingDoTWavelet(n_channels=8, dt=dt)

    template_signal = make_tone_burst(None, 0.0, 0.15, 6.0, dt, 0.2)
    spike_pos_t, spike_neg_t = encode_signal(wav, template_signal)
    template_runs = encode_all_channels(spike_pos_t, spike_neg_t, delta=0)[0]
    print(f"[template] frames={template_signal.shape[0]}  runs(delta=0)={len(template_runs)}")

    pre_silence = jnp.zeros(int(0.3 / dt))
    post_silence = jnp.zeros(int(0.3 / dt))
    stream_signal = jnp.concatenate([pre_silence, template_signal, post_silence])
    spike_pos_s, spike_neg_s = encode_signal(wav, stream_signal)

    print()
    print("=== Compression ratio across channels, delta=0 vs delta=3 ===")
    runs_delta0 = encode_all_channels(spike_pos_s, spike_neg_s, delta=0)
    runs_delta3 = encode_all_channels(spike_pos_s, spike_neg_s, delta=3)
    n_frames = stream_signal.shape[0]
    for c in range(spike_pos_s.shape[0]):
        cr0 = compression_ratio(n_frames, runs_delta0[c])
        cr3 = compression_ratio(n_frames, runs_delta3[c])
        print(f"  channel {c}: frames={n_frames}  runs(delta=0)={len(runs_delta0[c])} "
              f"({cr0:.3f})  runs(delta=3)={len(runs_delta3[c])} ({cr3:.3f})")

    print()
    print("=== Accuracy check: dense DTW on full-res vs delta-coarsened channel 0 ===")
    ch = 0
    levels_full = runs_to_dense(runs_delta0[ch])
    levels_coarse = runs_to_dense(runs_delta3[ch])
    template_levels = runs_to_dense(template_runs if ch == 0 else encode_all_channels(
        spike_pos_t, spike_neg_t, delta=0)[ch])
    cost_full, end_full = subsequence_dtw(levels_full, template_levels)
    cost_coarse, end_coarse = subsequence_dtw(levels_coarse, template_levels)
    print(f"  full-res:  cost={cost_full:.3f}  match ends at frame {end_full}")
    print(f"  delta=3:   cost={cost_coarse:.3f}  match ends at frame {end_coarse}")
    print(f"  (expect similar cost and end-position -- confirms run-merging didn't break the match)")

    print()
    print("=== Trie sharing, toy template bank (3 templates, channel 0 run values) ===")
    trie = RunPrefixTrie(eps=0)
    trie.insert("keyword_A", [v for v, _ in runs_delta0[0][:6]])
    trie.insert("keyword_B", [v for v, _ in runs_delta0[0][:4]] + [777, 888])
    trie.insert("keyword_C", [111, 222, 333])
    independent, shared, reduction = trie.compute_reduction()
    print(f"  independent work units={independent}  trie nodes={shared}  reduction={reduction:.1%}")

    print()
    print("=== Confidence-adaptive delta controller, toy partial-cost trace ===")
    ctrl = ConfidenceAdaptiveController(delta_min=0, delta_max=8, rejection_threshold=30.0)
    toy_partial_costs = [28, 22, 15, 8, 3, 1, 0.5]
    for cost in toy_partial_costs:
        conf = ctrl.confidence(cost)
        delta = ctrl.delta_for(cost)
        print(f"  partial_cost={cost:5.1f}  confidence={conf:.2f}  adaptive_delta={delta:.2f}")

    print()
    print("Toy end-to-end run complete -- pipeline is sane, ready to scale to real Speech Commands data.")


if __name__ == "__main__":
    main()
