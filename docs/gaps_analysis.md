# AI Accelerator Papers: Gaps and Research Proposals

Dec 5, 2026 · @Dinitha Wijewardhana

## Summary

All five papers exist and were read in full. Held to the bar of a genuinely new architectural technique, three mechanisms survive. **A**, the flagship, is exact, flip-driven maintenance of the spiking attention state (from TriSpark). **B** is a run-length time-warping engine fed by spiking events (from EchoChat). **C** is delay-matched pulse coincidence for ReRAM training (from the ReRAM paper). CASCADE yields a design study rather than a technique, and NIR2FPGA's primitive-level verification becomes infrastructure for A.

A second, shared weakness runs through all five: none reports measured silicon, and each uses a headline metric that cannot be compared with its baselines (detailed under Cross-cutting gaps).

| # | Paper (status) | Most important gap | What it seeds |
| --- | --- | --- | --- |
| 1 | NIR2FPGA (arXiv preprint) | Feed-forward only; three primitives; empirical 6 dB check; no energy | Exactness checking for Technique A |
| 2 | TriSpark (arXiv preprint) | Rebuilds KᵀV from every token each time; 8:16 saves bytes, not compute; 90.5% vs 94.45% | **Technique A** |
| 3 | CASCADE (arXiv preprint) | BF16-only; DRAM dies excluded from cost; no thermal model; energy = throughput/TDP | A design study; refresh elision (medium-low novelty) |
| 4 | EchoChat (Integration, 2026) | 75.5% on 7 keywords; FFT is 93.5% of power; alignment done offline | **Technique B** |
| 5 | ReRAM gate-coincidence (npj Unconv. Comput., 2026) | 10×10 regression only; array-only energy; word-line delay not modelled | **Technique C** |

Each technique comes with a kill test of two to four weeks that needs no RTL. Run it before committing.

## Paper 1: NIR2FPGA

[Rontionov et al. 2026](https://doi.org/10.48550/arXiv.2612.04296) compile a Neuromorphic Intermediate Representation (NIR) graph into a streaming dataflow circuit through three verified steps: discretise, quantise, translate (SpinalHDL to Verilog, PYNQ-Z2). Its idea is primitive-level verification: each primitive's output is compared before and after each transformation. It supports only Affine, LI and LIF, and reports a spiking wavelet encoder (2,840 samples/s) and an MNIST network with 3,636 images/s, 2.8× Spiker+.

**Limitations the authors state**

- Feed-forward, sequential graphs only; recurrent graphs, which NIR supports, are future work.
- No quantisation-aware training; at 6 bits MNIST accuracy falls to 89.08%.
- The discretisation step is delegated to sinabs and never checked against the ODE; a direct ODE solver is future work.

**Flaws and weaknesses found on reading**

- The closeness check is empirical, not a bound: a pass means every primitive beat a heuristic 6 dB SQNR (or a Kistler Γ with ±1-step slack) on the samples tried.
- PTQ calibrates ranges on recordings of the same test dataset used for verification, so the check is not independent of calibration.
- One bit-width B is shared by all variables; only the integer/fraction split adapts. No per-primitive mixed precision is searched.
- Throughput is an upper bound from Icarus simulation that excludes DMA, the ARM side and the Python driver. No power or energy is reported for any design.
- The 2.8× over Spiker+ costs 1.7× the LUTs (13,224 vs 7,612), 66.5 vs 18 BRAMs and 13 vs 0 DSPs at 16 bits.
- The DSP-free LI approximation makes α 38% larger than specified at τ = 5 steps; the check still passes at 15.22 dB, showing the threshold tolerates sizeable model error.
- Only MNIST and one ECG encoder: no convolution, attention, or event-camera workload.

**Future directions the paper opens:** recurrent graphs, QAT, an ODE-level reference, and using NIR as the contract across the whole co-design stack.

## Paper 2: TriSpark

[Yang et al. 2026](https://doi.org/10.48550/arXiv.2612.01314) put ternary spikes {−1, 0, +1} into the Q/K/V branches of SpikingFormer, add one learnable attention scale per block, and prune Q/K/V and MLP weights to RIA-guided 8:16 sparsity. The accelerator extends ExSpike's event-driven design on a PYNQ-Z2. The headline is 10.32 GOPS/W/kLUT, 1.46× ExSpike and about 2.8× FireFly-T.

**Limitations the authors state:** CIFAR-10 only; future work is "larger SNNs and FPGA platforms". Nothing else is acknowledged.

**Flaws and weaknesses found on reading**

- Pruning does not skip compute. The 8:16 decompressor rebuilds a dense 1,152-bit weight row each cycle, so both cores see the same dense stream. The gain is DDR traffic (18.97 to 11.94 MB); with the single-issue engine latency is unchanged and only energy falls.
- The deployed model scores 90.50% on CIFAR-10, below its own binary dense baseline (91.11%) and well below the 94.45% of FireFly-T and ExSpike on SF-4-256. The efficiency lead is bought with about 4 points of accuracy.
- Ternarising more than Q/K/V hurts (87.89% with all ternary), so the benefit of ternary spikes is narrow and empirical.
- The headline metric mixes power sources: TriSpark is measured with a meter, ExSpike by Vivado+SAIF, FireFly-T by a Vivado estimate, across different FPGAs and clocks. GOPS for a spiking network is also not defined (no SOP count, no timestep count).
- The number of timesteps T is never stated, though it sets accuracy, latency and energy.
- TriSpark uses 47 DSPs where ExSpike uses 0–2; folding DSPs into kLUT "equivalents" hides this.
- The text muddles CNN and transformer comparisons ("for spiking CNNs… 2.8× FireFly-T", a transformer).
- 21.3 ms per 32×32 image (about 47 FPS) and no ImageNet-scale or event-camera test.

**Future directions:** exploiting weight zeros in compute, recovering accuracy, scaling to larger models and boards, and a fair, measured comparison protocol.

## Paper 3: CASCADE

[Yoon et al. 2026](https://doi.org/10.48550/arXiv.2611.40808) (SK hynix with Illinois Tech) replace the GPU with a 4×4 array of compute-enabled custom HBM4 chiplets for MoE-LLM decoding. Each logic die gets 22 BF16 TFLOPS against 2.75 TB/s, a ridge point of 8 FLOP/B, and only 128 GB/s UCIe-S links so a cheap organic substrate suffices. Tensor+pipeline or tensor+context parallelism is chosen per workload. Reported: up to 4.65× throughput, 8.26× energy efficiency, and $1,897 vs $3,081 per package against AMMA at 100,000 units.

**Limitations the authors state:** die placement needs a mechanical (warpage) analysis they did not do; results hold "under the evaluated assumptions"; Qwen3-30B-A3B at batch 32 and 12.5K context is slower than Rubin, and decode-heavy latency is 8.3% worse there.

**Flaws and weaknesses found on reading**

- BF16 only. Weights are stored in BF16 because dequantisation would bottleneck the SIMD unit. That choice is what forces 8-Hi stacks (24 GB per chiplet). GPT-OSS is run as "GPT-OSS-120B-BF16", a model family released with 4-bit MX expert weights.
- The cost model excludes DRAM core dies. Stack height is therefore never cost-checked, though the 8-Hi vs 12-Hi choice is a stated design decision.
- "Energy efficiency" is throughput divided by total TDP, not activity-based energy. It favours any low-TDP design regardless of utilisation.
- No thermal analysis. Each chiplet is about 66 W (65.76 W) with compute in the base die under an 8-Hi DRAM stack; DRAM above 85 °C needs doubled refresh.
- Expert routing is synthetic, chosen to maximise distinct experts per batch. Expert parallelism is excluded a priori, so skewed real routing is untested.
- Batch 1–32 and GQA models only; no MLA, no speculative decoding (which raises arithmetic intensity past the 8 FLOP/B ridge), and prefill runs on Rubin with KV hand-off not costed.
- Everything is an in-house Python simulator with no published validation against hardware; PE power comes from scaling a published NPU's TOPS/W.
- Growing to 6×6 cuts energy efficiency to 71–88% of the 4×4, so scale-out has its own cost.

**Future directions:** low-precision paths, real routing, thermal and mechanical sign-off, and activity-based energy accounting.

## Paper 4: EchoChat

[Liang et al. 2026](https://doi.org/10.1016/j.vlsi.2026.102836) (Integration, vol. 111; arXiv version read) build a keyword-spotting accelerator from MFCC features and VQ-DTW template matching, attached to an E203 RISC-V SoC. Audio is decimated to 4 kHz, frames do not overlap, and DTW is cut to a fixed diagonal ("DTW Lite"), i.e. plain Euclidean distance with no time warping. Post-layout in 40 nm: 2.98 ms, 28.33 µW at 400 kHz, 0.28 mm²; FPGA demo at 84.3% on 7 self-recorded commands.

**Limitations the authors state:** accuracy is "slightly lower" than DNN designs; DTW Lite "sacrifices robustness to temporal variations"; power comparisons across nodes are limited. Future work is a high-performance companion accelerator.

**Flaws and weaknesses found on reading**

- The hardware path (DTW Lite, int8) scores 75.53% on 7 keywords, 85.95% on 3, and 88.65% on a binary task (Google Speech Commands). Full DTW is 10 points better, and DNN chips reach 90%+ on 10–12 keywords.
- Accuracy relies on energy-based onset alignment and zero-padding applied in Python. VAD is not in the accelerator, and DTW Lite has no warping to absorb misalignment, so silicon accuracy on streaming audio is likely lower than reported.
- "2.98 ms" is the latency per 32 ms frame (1,192 cycles at 400 kHz), but it is compared with other chips' per-decision latencies (100, 29.5, 16 ms). The comparison is not like for like.
- No energy per decision, the standard KWS figure. The SoC table lists the accelerator at 7.55 mW at 50 MHz, beside the 28.33 µW at 400 kHz.
- The FFT alone is 93.54% of power and 87.88% of area; the rest of the pipeline is nearly free.
- 4 kHz sampling keeps only 0–2 kHz, losing fricative cues; log is a leading-zero count (an integer log2).
- Results are post-layout at the SS corner, not silicon; the FPGA test uses 300 self-recorded clips. No noise sweep beyond a <3.5% false-trigger figure, no false accepts per hour, no streaming detection.
- Templates come from offline k-means; there is no on-device enrolment despite the query-by-example framing.

**Future directions:** an FFT-free front end, warping that is cheap in hardware, on-chip alignment, and enrolment.

## Paper 5: ReRAM gate-coincidence training

[Clerico et al. 2026](https://doi.org/10.1038/s44335-026-00109-w) (IBM Research Zurich; npj Unconventional Computing 3, 62) study the parallel outer-product update of 1T1R CMO/HfOx ReRAM arrays in SPICE with a physics-based compact model. They show the standard half-bias stochastic-pulse scheme collapses with wire resistance: extrapolated update error is 74.1% at 64×64 and 93.9% at 128×128 (0.5 Ω), and Tiki-Taka MNIST falls from about 99% to 64%. Their fix moves the stochastic pulse stream onto the access-transistor gate (word line) and removes half-bias standby, cutting cell current 1.64× and outer-product energy about 20×.

**Limitations the authors state**

- Circuit simulation only; experimental demonstration is "an essential next step".
- Energy counts the active array and excludes peripherals; 4 and 5.4 TOPS/W at 10 and 5 ns pulses are linear-fit projections.
- The IR-drop model is fitted on 8×8 to 24×24 arrays and extrapolated to 128×128.
- Short pulses raise RC-delay concerns; peripheral circuits must be redesigned for the scheme.

**Flaws and weaknesses found on reading**

- The new scheme is shown only on a 10×10 single-layer regression. No network-level (MNIST, Tiki-Taka) result is reported under it, though the SoA failure is shown at network level.
- The MNIST ablation excludes switching stochasticity and device-to-device variation, and the aihwkit model excludes cycle-to-cycle variation.
- Moving the stochastic stream to the word line means each pulse charges a whole word line's gates and wire. That driver energy sits in the excluded peripherals, so whether the 20× survives at system level is open.
- Gate RC along a long word line will stretch or shrink 5–10 ns pulses with distance from the driver, a position-dependent update error of the same kind the paper fixes for IR drop.
- Positive and negative updates run in separate SET and RESET cycles, doubling update time; four-quadrant handling is not described.
- Absence of write disturb is argued from the scheme's design, not measured.

**Future directions:** integrated peripherals, experiment, nanosecond-scale devices ("tens of TOPS/W").

## Cross-cutting gaps

The same four weaknesses recur, and any proposal below gains reviewer credibility by fixing them in its own evaluation.

| Gap | Where it appears |
| --- | --- |
| Headline metric not comparable to baselines | TDP-based tokens/J (CASCADE); GOPS/W/kLUT mixing metered, SAIF and estimated power (TriSpark); per-frame vs per-decision latency (EchoChat); simulator upper-bound throughput (NIR2FPGA); array-only energy (ReRAM) |
| No measured silicon or measured power | All five; only TriSpark meters board power |
| Accuracy traded quietly for efficiency | TriSpark 90.50% vs 94.45%; EchoChat 75.53%; NIR2FPGA 93.95% at 7 bits |
| Toy or synthetic workloads | MNIST, CIFAR-10 32×32, a 10×10 regression, synthetic expert routing |

A practical rule for the new work: report energy per inference (or per token, per decision) from measured or activity-annotated power, accuracy at the reported operating point, and every baseline re-run on the same platform or clearly labelled.

## Novelty test for an architectural technique

Only three of the candidates pass. A new architectural technique here means a hardware structure or dataflow that exploits a property of the workload a dense or sparse GEMM engine cannot see. It must also pass three checks: no prior design uses the mechanism, its benefit follows from a first-order model, and one cheap experiment can kill it before any RTL is written.

| Candidate | Verdict | Reason |
| --- | --- | --- |
| First P1: NIR compiler with error budgets | Fails | A tool, not a mechanism; kept as infrastructure for Technique A |
| First P2: N:M weights × spike events | Fails | Metadata-driven operand selection is how sparse tensor cores already work; an engineering optimisation |
| First P3: cHBM cost/thermal co-design | Fails | A design-space study; no new structure |
| Router-gated any-precision expert streaming (from CASCADE) | Taken | [DPA-MoE](https://doi.org/10.48550/arXiv.2610.21378), [MatMoE](https://doi.org/10.48550/arXiv.2611.01704) and [PagedMoE](https://doi.org/10.48550/arXiv.2611.03173) (all 2026, not read in full) already allocate bit-planes from live gate scores |
| Threshold-proximity adaptive membrane precision (from NIR2FPGA) | Rejected | Low-precision membranes exist ([MINT, Yin et al. 2024](https://doi.org/10.1109/asp-dac58780.2024.10473825), not read in full); an adaptive form stays exact only if the residual is written every step, so it saves reads, not writes |
| **A: exact incremental spiking-attention state** (from TriSpark) | Passes | Exploits the linearity of softmax-free spiking attention; no prior design found |
| **B: run-length elastic matching engine** (from EchoChat) | Passes, medium | The algorithm is known; a hardware engine for it, fed by spiking events, was not found |
| **C: wavefront-aligned coincidence** (from the ReRAM paper) | Passes, medium | Circuit-timing technique; needed only if word-line delay is large, which one SPICE run decides |

The novelty searches were targeted web and arXiv searches, not a systematic review; repeat them before committing.

## Technique A: exact incremental spiking-attention state

**Working title:** Flip-driven attention: exact, event-driven maintenance of the softmax-free spiking attention state.

**The property GEMM engines cannot see.** Spikformer-style attention has no softmax: the output is a spiking neuron applied to Q(KᵀV), which TriSpark computes in exactly that order with a KᵀV buffer. KᵀV is a sum of one outer product per token. Every spiking transformer accelerator found recomputes this d×d state from all N tokens at every timestep. Because the sum is linear and spikes are integers, only tokens whose spikes flipped need to be touched, and the result is bit-exact, not approximate.

```latex
S = \sum_{n=1}^{N} k_n v_n^{\top}, \qquad \Delta S = \sum_{n \in \mathcal{C}} \left( \Delta k_n \, {v'_n}^{\top} + k_n \, \Delta v_n^{\top} \right)
```

Here C is the set of tokens with any flipped spike, and Δk, Δv hold entries in {−1, 0, +1} (in {−2, …, +2} for ternary spikes). With firing densities ρ and per-bit flip rates f, rebuilding S costs about Nρₖρᵥd² operations and the update about N(fₖρᵥ + ρₖfᵥ)d². So the update is cheaper exactly when:

```latex
\frac{f_k}{\rho_k} + \frac{f_v}{\rho_v} < 1
```

**Where the flips are few.** Not necessarily between consecutive timesteps of one static image: a neuron firing every other step flips every step. The target is streaming inference (event cameras, audio, video) where frame k at timestep slot t is compared with frame k−1 at the same slot. The hardware therefore keeps one state per timestep slot and updates it frame to frame.

**Mechanism (the new hardware)**

1. A spike-history store keeps last frame's K and V bitmaps per slot; an XOR change detector emits a queue of changed tokens with their flipped channels.
2. A signed delta outer-product unit scatters ±1 or ±2 updates into an integer state memory. The Δk term updates whole rows and the kΔv term whole columns, so the state memory must be transposable (two-orientation access); its banking is a core design question.
3. A mode arbiter counts the rows of ΔS that changed. For the output stage, qᵀΔS is cheap only when ΔS touches few rows, so the arbiter picks incremental or full output per head per frame.
4. Exactness is an invariant (state equals recomputation) that can be checked formally; the compiler from the first P1 survives as the tool that proves it.

**Sizing.** For TriSpark's TSF-4-384 (12 heads of d = 32, N = 64 tokens, T = 4) the states need about 49,000 counters (about 61 KB at 10 bits) and the spike history about 24 KB. Both fit the 630 KB of BRAM on a PYNQ-Z2.

**Go/no-go experiment (weeks 1–4, no RTL).** Train or download a Spikformer on DVS-Gesture and CIFAR10-DVS, run streaming inference, and log f/ρ for K and V per layer, both slot-aligned across frames and across timesteps. Continue only if the sum is well below 1 (aim for under 0.5) in most attention layers.

**Nearest prior work and the difference.** [Eventful Transformers, Dutson et al. 2023](https://doi.org/10.1109/iccv51070.2023.01551) (not read in full) reuse token computations across video frames in ANN vision transformers, but softmax makes their reuse approximate. Delta networks apply the same idea to matrix-vector products ([DeltaKWS](https://doi.org/10.1109/TCASAI.2024.3507694), not read in full), not to an attention state. Bishop bundles tokens over time for weight reuse, and linear-attention accelerators ([Gupta et al. 2026](https://doi.org/10.48550/arXiv.2603.05931), not read in full) carry a state forward token by token. None maintains a recomputed spiking attention state exactly from spike flips.

**Evaluation.** One RTL design with the arbiter forced to full recompute serves as the TriSpark-style baseline, so the ablation is clean. Report measured board power, energy and latency per frame, synaptic-operation counts, and bit-exact equality with recompute, on DVS-Gesture, CIFAR10-DVS and one audio stream (SHD or Speech Commands with overlapping windows).

**Contributions.** The observation that softmax-free spiking attention admits exact event-driven maintenance; a closed-form condition for when it pays; a datapath with transposable state memory and an adaptive output mode; measured results.

**Risks.** Flip rates may be high in deep layers; the arbiter then falls back to recompute, so the worst case is the baseline plus the detector's cost, which must be reported. Transposable memory on FPGA BRAM may cost a second copy.

**Venues.** IEEE TCAD, IEEE Transactions on Computers, IEEE TCAS-I; conference versions at DAC, ICCAD or HPCA.

&#91;embedded content: Technique A datapath · update path above, output path below\]

The upper path runs once per frame and slot and touches only tokens whose K or V spikes flipped. The lower path decides, per head, whether updating the output is cheaper than recomputing it.

## Technique B: run-length elastic matching engine

**Working title:** Event-driven time warping: a run-length dynamic-time-warping engine fed by a spiking filterbank for microwatt keyword spotting.

**The property GEMM engines cannot see.** A spiking front end (the bandpass-wavelet encoder NIR2FPGA compiled) emits events only when a channel changes. Its feature sequence is therefore piecewise constant, and long stretches of speech-free or steady audio collapse into a few runs. DTW over run-length-encoded sequences can work per run instead of per frame: exactly for binary series and with bounded error for general ones ([AWarp, Mueen et al. 2016](https://doi.org/10.1109/icdm.2016.0046); [Froese et al. 2022](https://doi.org/10.1007/s00453-022-01038-3); both not read in full). Every keyword-spotting chip found, EchoChat included, works frame by frame, and EchoChat gave up warping altogether to save cost, losing 10 points of accuracy.

**Mechanism (the new hardware)**

1. A run encoder per channel group closes a run when the quantised feature moves by more than δ. δ is a new runtime knob that trades energy for accuracy.
2. A linear systolic array holds one template run per processing element (value, length). Input runs stream through, and each element computes the warping cost across a whole block of run × run cells with a closed form, not cell by cell.
3. A streaming subsequence mode (free start on the input side) removes EchoChat's offline onset alignment. A Sakoe–Chiba band and lower-bound early abandon skip hopeless templates.
4. Templates are stored run-length encoded, so on-device enrolment of a user's own keyword writes only a few runs.

Work per second then scales with input runs × template runs, not frames × template frames, and an FFT is no longer needed.

**Go/no-go experiment (weeks 1–3, software only).** On Speech Commands v2, encode with the spiking wavelet bank and with quantised MFCC, sweep δ, and measure runs per second against 100 frames per second, plus accuracy of run-length DTW against full DTW. Continue if runs fall below about 30% of frames at under 1 point of accuracy loss.

**Nearest prior work and the difference.** The run-length algorithms above are software. Hardware DTW accelerators (for example mixed-signal time-domain designs) work per sample, and keyword chips such as [DeltaKWS](https://doi.org/10.1109/TCASAI.2024.3507694) and EchoChat are frame-based. No hardware run-length warping engine, and no coupling of one to spiking encoders, was found.

**Evaluation.** RTL, synthesis and place-and-route in 40 or 28 nm, with power from gate-level activity on real audio. Report accuracy on 12 classes, false accepts per hour on a streaming noise test across SNR, nJ per decision, decision latency and area, against EchoChat (DTW Lite and full DTW) and an MFCC+DSCNN design built in the same flow.

**Risks.** Closed-form block costs are exact only for some distance functions; the error bound must be part of the paper. Wavelet features may underperform MFCC; the run encoder then works on quantised MFCC instead, which keeps the technique intact.

**Venues.** IEEE TCAS-I, IEEE TVLSI, IEEE JETCAS; JSSC with silicon.

## Technique C: wavefront-aligned coincidence

**Working title:** Travelling-wave parallel update: delay-matched pulse coincidence for gate-driven analog training arrays.

**The property the scheme ignores.** Clerico et al. move the stochastic pulse stream onto the word line, i.e. onto a distributed RC line of transistor gates. A pulse launched at column 1 reaches column j late and rounded. For a line of N cells with per-cell resistance r and capacitance c, the Elmore delay is roughly:

```latex
\tau(j) \approx r\,c\left(N j - \tfrac{j^{2}}{2}\right), \qquad \tau(N) \approx \tfrac{1}{2}\, r\,c\,N^{2}
```

The column pulse is launched at the same instant everywhere, so far cells see a shorter coincidence window and get smaller updates, a position-dependent error of the same kind the paper fixed for IR drop. With illustrative values r = 20 Ω and c = 1 fF, a 512-cell word line gives about 2.6 ns, a large share of the 5–10 ns pulses the paper projects and most of any sub-nanosecond pulse.

**Mechanism (the new circuit)**

1. Launch each column's pulse with a programmable delay τ̂(j) matched to the word-line delay, so coincidence windows line up along a travelling wavefront.
2. Calibrate τ̂(j) from a replica word line per tile, the way SRAM sense timing tracks bitline delay.
3. Pre-emphasise word-line drivers so the far-end pulse keeps its width; delay matching alone fixes skew but not rounding.
4. Pipeline successive bits of the stochastic stream along the wave, so update throughput is set by pulse spacing, not by the line's full settling time.

**Go/no-go experiment (weeks 1–2, SPICE only).** With the paper's compact model and realistic gate-line parasitics, simulate 128 to 512-cell word lines with 1–10 ns pulses and measure update error against column position. If the skew-induced error stays below the device's own cycle-to-cycle noise, the technique is not needed and the project should pivot to the tile-level energy study.

**Nearest prior work and the difference.** IR drop is commonly compensated by adjusting pulse amplitude or width ([variability tutorial](https://doi.org/10.48550/arXiv.2204.09543), not read in full). An IBM patent varies pulse durations to reduce unwanted coincidences. Delay-matched launch for coincidence-based update was not found.

**Evaluation.** Update error and Tiki-Taka accuracy (the paper's 784-256-128-10 MLP in aihwkit) versus array size and pulse width, for half-bias, gate-coincidence and wavefront-aligned gate-coincidence, with the energy of drivers and delay lines included.

**Risks.** It is circuit-level and needs device data, ideally a device partner. If word-line delay proves small, the contribution shrinks to the energy study.

**Venues.** IEEE TCAS-I or TCAS-II, IEEE Transactions on Electron Devices, npj Unconventional Computing.

## CASCADE: no mechanism clears the bar yet

The obvious mechanism from CASCADE, gate-score-driven precision for expert weights, is already published (see the novelty table). The strongest remaining candidate is schedule-aware refresh elision, and it is only medium-low in novelty.

**The idea.** A DRAM row that is read is recharged, so it needs no separate refresh within the retention window. In MoE decoding the base-die controller knows the access schedule in advance: at large batch nearly every expert row and every live KV row is read within each decode step (5–12 ms in CASCADE's own results). The controller can certify those rows as refreshed by use and refresh only the rest. This matters most when the logic die heats the stack above 85 °C and refresh doubles, which CASCADE never models.

**Why it is not yet strong.** Skipping refresh for recently accessed rows is [Smart Refresh, Ghosh and Lee 2007](https://doi.org/10.1109/micro.2007.4408251), and retention-aware refresh is [RAIDR, Liu et al. 2012](https://doi.org/10.1109/isca.2012.6237001) (both not read in full). The new parts would be compile-time certification from the decode schedule and the coupling to compute-induced heat. The gain is bounded by refresh overhead, a few percent of bandwidth at normal temperature. It needs row-level refresh control inside the stack.

**Recommendation.** Treat CASCADE as the basis of a design-space study (the earlier P3: precision, stack height, heat and cost priced together), with refresh elision as one evaluated option, not as a technique paper.

## Choosing a technique

For an RTL accelerator researcher, Technique A is the strongest choice: the mechanism is new, it is exact, it runs on the same PYNQ-Z2 class board as TriSpark, and a four-week software experiment decides it before any RTL.

| Technique | Novelty | Fits RTL work | First experiment (kill test) | Needs | Venue |
| --- | --- | --- | --- | --- | --- |
| A: incremental spiking-attention state | High | High | f/ρ of K and V on streaming DVS data, 4 weeks | FPGA board, power meter, GPU for training | IEEE TCAD / TC; DAC, HPCA |
| B: run-length elastic matching | Medium | High | Runs/s vs frames/s and accuracy on Speech Commands, 3 weeks | ASIC flow (PDK), audio data | IEEE TCAS-I / TVLSI; JSSC with silicon |
| C: wavefront-aligned coincidence | Medium | Low–medium | Word-line skew vs pulse width in SPICE, 2 weeks | SPICE, device model, device partner | IEEE TCAS-I / TED |
| CASCADE study with refresh elision | Low as a technique | Low | Refresh share of bandwidth at 85–95 °C in a simulator | Simulator, thermal tool | IEEE TC, ISCA/MICRO as a study |

A and B connect: B's spiking filterbank feeding a spiking-attention audio model gives Technique A a second streaming workload.

## References

The five papers analysed (all read in full; the ReRAM paper through an automatic account of its full-text page, whose Methods were partly cut off and whose supplementary energy method was not seen):

- [Rontionov et al. 2026, NIR2FPGA](https://doi.org/10.48550/arXiv.2612.04296), arXiv preprint
- [Yang et al. 2026, TriSpark](https://doi.org/10.48550/arXiv.2612.01314), arXiv preprint
- [Yoon et al. 2026, CASCADE](https://doi.org/10.48550/arXiv.2611.40808), arXiv preprint
- [Liang et al. 2026, EchoChat](https://doi.org/10.1016/j.vlsi.2026.102836), Integration 111, 102836 (arXiv 2612.01391 read)
- [Clerico et al. 2026, Proving analog in-memory training…](https://doi.org/10.1038/s44335-026-00109-w), npj Unconventional Computing 3, 62

Prior work cited for novelty (records and abstracts only; not read in full):

- [Pedersen et al. 2024, NIR](https://doi.org/10.1038/s41467-024-52259-9); [NIR primitive list](https://neuroir.org/docs/primitives/)
- [Li et al. 2026, FireFly-T](https://doi.org/10.1109/TC.2026.3672901); [Li et al. 2025, FireFly-S](https://doi.org/10.1109/TCSI.2024.3496554); [Xu et al. 2025, Bishop](https://doi.org/10.48550/arXiv.2505.12281); [Yin et al. 2024, LoAS](https://doi.org/10.1109/MICRO61859.2024.00084)
- [Carpegna et al. 2025, Spiker+](https://doi.org/10.1109/TETC.2024.3511676); [Saeedi et al. 2024](https://doi.org/10.1109/DTTIS62212.2024.10780090); [Farahani et al. 2026, Flex-Plorer](https://doi.org/10.48550/arXiv.2602.18140)
- [Jeong et al. 2026, StreamDQ](https://doi.org/10.48550/arXiv.2607.08993); [He et al. 2025, Tasa](https://doi.org/10.48550/arXiv.2508.07252); [Yu et al. 2026, AMMA](https://doi.org/10.48550/arXiv.2604.26103)
- [Gokmen and Vlasov 2016](https://doi.org/10.3389/fnins.2016.00333); [Stecconi et al. 2024](https://doi.org/10.1021/acs.nanolett.3c03697); [Falcone et al. 2025](https://doi.org/10.1002/adfm.202504688); [Rasch et al. 2023](https://doi.org/10.1038/s41467-023-40770-4)
- [Pedersen et al. 2026, spiking bandpass wavelets](https://doi.org/10.48550/arXiv.2605.09770); [Chen et al. 2025, DeltaKWS](https://doi.org/10.1109/TCASAI.2024.3507694); [Bergsma et al. 2021, PEAF](https://doi.org/10.48550/arXiv.2110.03715)

Prior work cited for the three techniques and the novelty test (records and abstracts only; not read in full):

- [Dutson et al. 2023, Eventful Transformers](https://doi.org/10.1109/iccv51070.2023.01551); [Gupta et al. 2026, persistent-state linear attention](https://doi.org/10.48550/arXiv.2603.05931); [Yin et al. 2024, MINT](https://doi.org/10.1109/asp-dac58780.2024.10473825)
- [Kim et al. 2026, DPA-MoE](https://doi.org/10.48550/arXiv.2610.21378); [Wei et al. 2026, MatMoE](https://doi.org/10.48550/arXiv.2611.01704); [Lin et al. 2026, PagedMoE](https://doi.org/10.48550/arXiv.2611.03173)
- [Mueen et al. 2016, AWarp](https://doi.org/10.1109/icdm.2016.0046); [Froese et al. 2022, run-length DTW](https://doi.org/10.1007/s00453-022-01038-3)
- [Variability-aware crossbars tutorial](https://doi.org/10.48550/arXiv.2204.09543)
- [Ghosh and Lee 2007, Smart Refresh](https://doi.org/10.1109/micro.2007.4408251); [Liu et al. 2012, RAIDR](https://doi.org/10.1109/isca.2012.6237001)
