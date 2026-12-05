# CA-ED-DTW: Convergence-Aware Event-Driven Dynamic Time Warping

## Overview

CA-ED-DTW is a hardware architecture for elastic time-series matching that eliminates redundant recurrence computation when its input contains temporally repeated feature frames. It targets keyword-spotting (KWS) accelerators built on spiking audio front ends, where the input stream is naturally piecewise-constant: a spiking encoder emits a new feature value only when the underlying signal changes, so long stretches of silence or steady sound arrive as a single repeated value.

The architecture combines run-length encoding of the input stream with a systolic Dynamic Time Warping (DTW) matching array, and adds a new mechanism on top of both: a distributed, array-wide convergence detector that proves, cycle by cycle, when the array's internal state has reached a fixed point under a repeated input value. Once every processing element (PE) in the array reports no change, every further cycle of that repeated input is provably redundant and is skipped. The mechanism is correct by construction, not heuristic, and is verified in this repository against an independent dense reference implementation, both on real audio and on randomized synthetic trials.

On a one-second real speech recording, the matching array needed only 452 of 1,000 possible driven cycles to produce an output identical to a conventional dense, frame-by-frame design, a 45.2% reduction in driven array cycles.

## Problem and Motivation

Dynamic Time Warping is a standard technique for matching a reference template against a streaming input under non-linear temporal alignment, widely used in keyword-spotting and query-by-example audio matching. A hardware DTW array is typically realized as a systolic chain of PEs, one per template position, with one input sample consumed per clock cycle.

This design is frame-rate bound: the array performs one full recurrence update per PE on every cycle regardless of whether the input has changed. When the audio front end is a spiking encoder, this is a structural mismatch. Spiking front ends are event-driven by design: they report activity only when a signal crosses a threshold, and are silent otherwise. On real speech, a large fraction of the input stream is therefore a single value held for many consecutive cycles. A conventional DTW array still performs a full update on every one of those cycles, repeatedly recomputing a value that does not change, which is pure overhead relative to the information content of the input.

This matters specifically for always-on KWS hardware, where the matching array is active continuously and silence dominates the duty cycle. A mechanism that lets the array go idle during repeated input, while remaining exactly equivalent to the dense computation, directly reduces the number of cycles the array's arithmetic needs to be active.

## Proposed Architecture

CA-ED-DTW consists of the following components.

**Spiking audio feature representation.** A spiking wavelet encoder (`swavelet`, used as the Python-side front end in this repository) converts raw audio into a multi-channel event stream. Each channel's decoded signal level is piecewise constant between events.

**Run-length encoding.** The piecewise-constant signal from a chosen channel is encoded into a run-length representation, a sequence of (value, length) pairs, implemented in `model/run_encoder.py` and in hardware in `rtl/src/run_encoder.v`.

**DTW matching array.** A systolic array of PEs (`rtl/src/dtw_pe.v`, instantiated by `rtl/src/dtw_array.v`), one per template position, implementing the standard subsequence DTW recurrence with a free-start boundary condition on the input side. Each PE holds a cost register and computes the usual three-way minimum recurrence against its stored template value and its neighbors' state.

**Run-aware input sequencer.** `rtl/src/run_sequencer.v` consumes (value, length) run events and drives the array's input accordingly, holding the input constant for the duration of a run.

**Per-PE convergence detection.** Each PE in `rtl/src/dtw_pe.v` computes a `stable` signal: whether this cycle's recurrence update would leave its own cost register unchanged.

**Array-wide fixed-point detection and early termination.** `rtl/src/dtw_array.v` reduces every PE's `stable` signal into a single `all_settled` signal. When the entire array reports `all_settled` simultaneously, the run sequencer terminates the current run early, skipping the remainder of its length with no change to the final result.

```mermaid
flowchart LR
    A[Raw audio] --> B[Spiking wavelet encoder]
    B --> C[Run length encoder]
    C --> D[Run sequencer]
    D -->|x_in, sample_valid| E[Systolic DTW array]
    E -->|all_settled| D
    E --> F[Best match cost]
```

## Key Technical Contribution

Run-length encoding and systolic DTW arrays are both established techniques individually. Neither is presented here as a contribution on its own. The contribution of this work is the convergence-aware early termination mechanism layered on top of them, which is new in the following specific sense: existing run-aware or event-driven matching designs reduce the number of input samples that must be fetched or compared, but still execute a fixed number of recurrence steps per run. CA-ED-DTW instead detects, from the array's own internal state, when further recurrence steps under the current input have become redundant, and stops performing them.

The correctness of this mechanism rests on a deterministic state-transition argument. The array's state update is a pure function S(t+1) = F(S(t), x(t)), with no hidden state and no external nondeterminism. If, at some cycle, every PE's update leaves its own cost register unchanged, and the input value is held constant by the sequencer (which it is, by construction, for the rest of the current run), then applying the same update function to the same state and the same input produces the same result again. By induction, this holds for every remaining cycle of the run.

The array-wide condition is necessary, not a simplification. A single PE's cost register remaining unchanged does not by itself guarantee that PE's other internal state (specifically its stored diagonal predecessor term) will remain unchanged on the next cycle, because that term is derived from the left neighbor's cost register, not from the PE's own. The diagonal term is only guaranteed stable if the left neighbor is simultaneously stable, which is exactly what the array-wide AND-reduction over all PEs' `stable` signals guarantees. A per-PE stability check without this array-wide reduction would not be sufficient to prove correctness.

## Experimental Results

All results below are measured directly from RTL simulation or gate-level synthesis in this repository, not estimated.

| Measurement | Value |
|---|---|
| Original dense input length | 1,000 frames |
| Run-driven array cycles actually needed | 452 cycles |
| Driven-cycle reduction | 45.2% |
| Real-audio verification checkpoints | 138 run boundaries, exact match at all 138 |
| Randomized RTL trials | 30 trials, exact match at all 30 |
| Baseline PE synthesis (no detector) | 729 cells, 65 flip-flops |
| Enhanced PE synthesis (with detector) | 813 cells, 65 flip-flops |
| Detector logic overhead per PE | 84 cells, 0 flip-flops (approximately 11.5% combinational increase) |
| Array-level 40-input AND reduction | 39 cells, 0 flip-flops |
| Early-exit sequencer overhead | 8 cells, 0 flip-flops, relative to a run-aware sequencer without early exit |
| Per-register write suppression: `cost_reg` writes suppressed | 40.0% (of 12,358 valid-PE-cycles within the 452 driven cycles) |
| Per-register write suppression: `diag_reg` writes suppressed | 41.9% |
| Per-register write suppression: `x_out` writes suppressed | 68.9% |
| Write-suppression synthesis overhead per PE | 78 cells, 0 flip-flops (≈9.6% combinational increase over the 813-cell detector-equipped PE) |

The real-audio evaluation uses one 1-second Speech Commands recording processed through the spiking wavelet front end described above. The driven-cycle reduction (45.2%) is a measurement of array activity, specifically the number of cycles in which the matching array's registers were updated with a new input value, compared against the number of frames in the uncompressed dense input. It is not a measurement of wall-clock latency, total system throughput, or power. The write-suppression percentages are a measurement of how often an already-enabled register write turns out to be a no-op (new value equals the value already held), measured directly from RTL simulation (`rtl/tb/write_suppression_tb.v`) rather than estimated; they are an *opportunity rate*, not a measured power reduction -- realizing a power benefit from them depends on toggle-activity-aware simulation or a power-aware synthesis flow, neither of which has been run. The synthesis figures are gate-level cell and flip-flop counts from the open-source Yosys synthesis flow, mapped to a generic cell library, and do not represent a specific foundry process; no technology-specific timing closure or power measurement has been performed, since no licensed standard-cell library or static timing analysis tool was available during this work.

## Correctness and Verification

Correctness is established using a dual-array methodology rather than relying on the fixed-point argument alone. A dense reference array processes the full, uncompressed input one frame per cycle with no early termination, serving as ground truth. A second array of identical design is driven by the run sequencer from run-length-encoded input, with early termination active. After each run completes, every PE's internal cost register is compared directly between the two arrays, not just the final output.

On the real-audio example, this comparison was performed at all 138 run boundaries present in the test stream, with an exact match at every checkpoint. A second, independent randomized test generates 30 trials with randomly sized templates (3 to 15 runs) and streams (10 to 40 runs) and random values, repeating the same dual-array register-level comparison; all 30 trials matched exactly.

This testing demonstrates exact agreement on the cases evaluated and is supported by the deterministic state-transition argument above. It does not constitute a formal, exhaustive proof covering all possible inputs, and no model-checking or formal equivalence tool was used to verify the design.

## Implementation and Repository Structure

```
docs/
    gaps_analysis.md
    action_plan.md

model/
    run_encoder.py             Python reference: signal to run-length encoding
    run_dtw.py                 Dense (brute-force) DTW reference implementation
    run_length_dtw.py          Closed-form DTW computed directly on run-length data
    run_trie.py                Exploratory mechanism, not part of the core architecture
    confidence_controller.py   Exploratory mechanism, not part of the core architecture
    pe_write_suppression.py    Per-register write-suppression reference, implemented in rtl/src/dtw_pe.v
    experiments/               Exploratory and evaluation scripts
    requirements.txt           Python dependencies

rtl/
    src/
        run_encoder.v          Hardware run-length encoder
        dtw_pe.v               Single DTW processing element, with convergence detector
        dtw_array.v            Systolic array of PEs, with array-wide fixed-point detection
        run_sequencer.v        Run-driven input sequencer with early termination
    tb/                        Verilog testbenches, one per source module, plus write_suppression_tb.v
    fixtures/                  Real-audio-derived test vectors used by the testbenches
    tools/
        generate_test_vectors.py   Regenerates fixtures from raw audio
    synth_experiments/         Minimal variant designs used to isolate synthesis overhead
    stress/
        generate_and_run_stress_tests.py   Randomized RTL trial generator and runner
```

`run_trie.py` and `confidence_controller.py` implement mechanisms that were evaluated and are not part of the architecture described above; they are retained in the repository for completeness but are not used by the RTL. `pe_write_suppression.py` was validated the same way and, unlike those two, was carried into the RTL: `dtw_pe.v` now suppresses a register write whenever the value about to be written already equals the value held, decided independently per register on every cycle (see Experimental Results above and `docs/action_plan.md` for the full derivation, including two stronger designs that were tried first and disproven by testing). Sakoe-Chiba banding was investigated the same way (see `docs/action_plan.md`) but, given the area cost it would require, was decided against; its reference implementation has been removed rather than kept around unmaintained.

## Reproducing Results

### Python environment

```
cd model
python3.12 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
```

### Test data

The real-audio test fixtures in `rtl/fixtures/` are already committed to this repository. Regenerating them from raw audio requires the Speech Commands subset used during development:

```
cd model
mkdir -p data
curl -L -o data/mini_speech_commands.zip https://storage.googleapis.com/download.tensorflow.org/data/mini_speech_commands.zip
cd data && unzip mini_speech_commands.zip
```

```
source model/venv/bin/activate
python3 rtl/tools/generate_test_vectors.py
```

### RTL simulation

Each testbench can be run independently with Icarus Verilog from the `rtl/` directory:

```
cd rtl
iverilog -o /tmp/sim.out src/run_encoder.v tb/run_encoder_tb.v && vvp /tmp/sim.out
iverilog -o /tmp/sim.out src/dtw_pe.v src/dtw_array.v tb/dtw_array_tb.v && vvp /tmp/sim.out
iverilog -o /tmp/sim.out src/dtw_pe.v src/dtw_array.v src/run_sequencer.v tb/run_sequencer_tb.v && vvp /tmp/sim.out
iverilog -o /tmp/sim.out src/dtw_pe.v src/dtw_array.v src/run_sequencer.v tb/write_suppression_tb.v && vvp /tmp/sim.out
```

### Randomized RTL trials

```
source model/venv/bin/activate
python3 rtl/stress/generate_and_run_stress_tests.py
```

### Synthesis overhead comparison

Requires Yosys:

```
cd rtl
yosys -p "read_verilog synth_experiments/dtw_pe_baseline.v; synth -top dtw_pe_baseline; stat"
yosys -p "read_verilog synth_experiments/dtw_pe_pre_write_suppression.v; synth -top dtw_pe_pre_write_suppression; stat"
yosys -p "read_verilog src/dtw_pe.v; synth -top dtw_pe; stat"
```

The first two commands isolate the convergence detector's own overhead (`dtw_pe_baseline.v` has neither the detector nor write suppression; `dtw_pe_pre_write_suppression.v` has the detector but not write suppression). The last is today's `dtw_pe.v`, with both.

## Limitations

The architecture has been evaluated on one real audio recording and on randomized synthetic data; evaluation across a larger and more diverse audio dataset has not yet been performed. Technology-specific timing closure and power measurement have not been performed; the synthesis results reported above are gate-level cell counts from a generic, non-technology-mapped synthesis flow. The measured driven-cycle reduction is a reduction in array activity, not an established reduction in energy or power; realizing an energy benefit from the reported cycle reduction depends on clock-gating behavior that has not yet been confirmed in either the RTL or a target synthesis flow. The worst-case number of cycles before the array reaches a fixed point is not bounded for adversarial input; the mechanism falls back to executing a run's full length in that case, preserving correctness but not guaranteeing a speedup. The per-register write-suppression figures (40.0%/41.9%/68.9%) are measured no-op-write opportunity rates from RTL simulation, not a measured power reduction; as with the driven-cycle reduction above, realizing a power benefit depends on clock-gating behavior (explicit integrated-clock-gating cells or synthesis inferring them from the narrowed write-enables) that has not been confirmed in a target synthesis flow.

## License

This project is licensed under the Apache License, Version 2.0. See `LICENSE` for the full text. Every source file carries the corresponding copyright and license header.
