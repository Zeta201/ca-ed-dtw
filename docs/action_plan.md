# Action Plan: Incremental Elastic Matching

**Event-driven incremental maintenance of a warping-cost state, exploited across both time and templates**

Dec 5, 2026 · @Dinitha Wijewardhana

This is the upgraded version of Technique B from *AI Accelerator Papers: Gaps and Research Proposals*, reframed to generalize the same underlying principle that made Technique A compelling — exact, event-driven incremental maintenance of accelerator state under streaming input — and extended with a second, independent axis of redundancy exploitation specific to multi-keyword matching. Structured identically to the Technique A action plan: phased, gated, go/no-go before RTL, no skipped novelty checks.

**Important scoping note:** this proposal does not depend on Technique A's outcome. The generalization in the Introduction/Related Work is a narrative connection ("this accelerator class applies the same principle to a different state"), not a technical dependency. Everything here stands or falls on its own evidence.

| CENTRAL CLAIM UNDER TEST | A spiking front end's natural event sparsity turns a keyword-matching stream into a run-length-encoded sequence. A hardware elastic-matching engine can (1) do work proportional to run-count rather than frame-count, exactly as the original AWarp algorithm proves in software, and (2) when matching against a bank of K keyword templates simultaneously, can share warping-cost computation across templates that have common leading run-sequences, via a run-prefix trie — doing work proportional to the trie's unique-prefix structure rather than K × runs. Claim (1) is the previously-validated-as-novel base mechanism; claim (2) is the new novelty-boosting mechanism and carries more risk. |
| :---- | :---- |

---

## Phase 0 — Scoping, fresh novelty check, environment (Week 0)

**Goal:** confirm the upgraded claim is actually novel before building anything, exactly as required for every technique considered so far — the previous novelty pass on base Technique B does not cover the new trie-sharing mechanism.

- [x] **Novelty search, three separate claims, each needs its own check. Done 2026-12-05.**
  - Base claim (hardware run-length DTW engine fed by a spiking front end): re-confirmed, nothing closer found.
  - **New claim A: shared-prefix / trie-structured computation across multiple DTW templates — PASSES.** No direct prior art found. Closest related work: **Multi-Sample DTW** ([Wilkinghoff & Cornaggia-Urrigshardt, EUSIPCO 2024](https://arxiv.org/abs/2404.14903)) collapses multiple *recordings of the same keyword* into one averaged cost representation — a different axis (same-class redundancy, software, no hardware) from sharing computation *across different keyword classes* via a prefix structure. DTW database-indexing literature (suffix-tree DTW indexes, TWIST, GEMINI, FTW) exists but targets offline massive-database similarity search, not real-time low-power hardware matching against a small template bank — different problem entirely, and one source notes suffix-tree DTW indexes are "untenable" at scale due to index-size overhead, which doesn't even apply to a small KWS template bank. No established term "DTW trie" or "warping trie" found in the literature. Aho-Corasick itself is exact string matching only, not elastic/warped — no combination of shared-prefix structure with *elastic* matching was found.
  - **New claim B: confidence-adaptive run-granularity control (adaptive δ) — PASSES.** No direct hit. What exists: static/trained thresholds for event-based encoding (predictive gating with a *learned, fixed* threshold) and confidence-based early-exit *decisions* (stop evaluating once confident) — both different from adapting the *input encoding's own granularity* in real time based on partial-match confidence.
  - **Related-but-distinct work to cite:** lower-bound pruning (e.g., 89% calculation elimination in segmental DTW) — a different, complementary optimization axis (within-template search-space pruning, not cross-template computation sharing).
  - Caveat, as with every novelty pass in this project: targeted searches, not a systematic review — repeat before freezing claims in Phase 7.
- [x] **Set up the software environment. Done 2026-12-05.** Isolated Python 3.12 venv at `code/technique_b/venv` (separate from Technique A's 3.11 environment — different, independent dependency stack). Installed `swavelet==0.2` (real code for Pedersen et al. 2026's spiking bandpass wavelets, found at [github.com/jegp/swavelet](https://github.com/jegp/swavelet) — **no fallback to a quantized-MFCC stand-in needed**, the actual paper's encoder is available and working: `SpikingDoTWavelet`, the time-causal variant, confirmed suitable for streaming use unlike the non-causal `SpikingDoGWavelet`), plus `torch`/`torchaudio` for the eventual Speech Commands loading.
- [x] **Define and implement the exact mechanisms. Done 2026-12-05**, all with passing self-tests (caught one real indexing bug in the free-start DTW initialization before it could contaminate any measurement):
  - `run_encoder.py`: decodes swavelet's signed spike trains into per-channel integer levels (cumulative sum), then applies the δ run-closing rule.
  - `run_dtw.py`: dense (brute-force) DTW, global and free-start/subsequence variants. **Scoping decision:** the optimized O(runs×runs) closed-form block recurrence (the actual AWarp/Froese algorithm) is deliberately deferred to Phase 2, where it belongs per this plan's own phasing ("build a bit-accurate behavioral model... validate against full recompute"). Phase 1's two questions (does run-length reduce work, does accuracy survive δ-merging) are both answerable with plain dense DTW comparing full-resolution vs. δ-coarsened reconstructed signals — no run-aware algorithm is needed yet, and implementing the trickier closed form now without an easy way to verify it would risk silently invalid Phase 1 numbers.
  - `run_trie.py`: the new shared-prefix mechanism. Templates share a trie node while their run *values* match (length deliberately excluded from the sharing criterion, since tolerating duration differences is DTW's whole point). Reports `independent_work_units` (naive per-template baseline) vs. `node_count` (shared trie work) — this is the exact Phase 1b metric.
  - `confidence_controller.py`: `confidence = 1 - best_partial_cost/rejection_threshold`, `delta = delta_min + (delta_max - delta_min)*(1-confidence)` — concrete, monotonic (verified by self-test), ready to drive Phase 1c.
- [x] **Toy end-to-end validation (`toy_end_to_end.py`), confirms Gate 0's requirement.** Synthetic tone-burst "keyword" embedded in a synthetic silence-padded "stream," run through the full pipeline: swavelet encoding → run encoding at two δ values → dense DTW accuracy check (full-res cost 257 vs. δ=3 cost 312, matches landing within 3 frames of each other — sane) → toy 3-template trie (26.7% compute reduction) → confidence controller (smooth, monotonic δ response from 7.47 down to 0.13 as partial cost drops from 28 to 0.5). All numbers in a sane range; no module errors.
- [ ] **Not yet done, deliberately deferred to Phase 1 (not Phase 0):** downloading the real Speech Commands v2 dataset (~2–3 GB). Gate 0 only requires a toy example before scaling up — it doesn't require the real dataset in hand. Fetching a multi-GB dataset to "finish the environment" when Phase 0's own toy validation already passed would be setup work disconnected from an immediate next step; it belongs at the start of Phase 1, where it's actually used.

**Gate 0 status: PASSED.** Novelty check passed (all three claims). Environment set up and verified. All four mechanisms implemented with passing self-tests. Toy end-to-end validation confirms the pipeline is sane. Ready for Phase 1.

---

## Phase 1 — Go/no-go software kill test (Weeks 1–3, no RTL)

Two independent kill tests — the base mechanism and the trie-sharing mechanism — because they can fail independently and the project should survive either one failing alone.

### 1a. Base mechanism (run-length vs. frame-based) — **PASSED, 2026-12-05**

- [x] Encoded real Speech Commands audio (`mini_speech_commands`, 8 keyword classes, 1 kHz decimated, 16-channel `swavelet` SpikingDoTWavelet front end — see `code/technique_b/phase1_kill_test.py`) through the full pipeline and measured runs vs. frames, plus DTW cost at δ=0 vs. full-resolution.
- **Result: at δ=0 (the natural spike-driven run structure, no additional merging), mean runs/frames = 13.25%, with 0% relative DTW-cost increase vs. the uncompressed signal.** Comfortably passes the <30%-runs / <1-point-accuracy-loss decision rule.
- **The additional δ-merging knob (coarsening beyond the natural event structure) fails outright**: δ=1 already costs +120% relative DTW-cost increase, rising to +188% at δ=2 and +312% at δ=4 — far past any acceptable accuracy loss. **Decision: drop the extra δ-knob.** The natural event-driven sparsity alone already delivers the target compression with zero cost; forcing further coarsening is not viable on real audio at any tested setting.

### 1b. Trie-sharing mechanism (new — the novelty booster) — **FAILED TARGET, 2026-12-05**

- [x] Built a real run-prefix trie across 16 real templates (2 per class × 8 classes, channel-0-of-activity selected per class, tolerance ε=1) and measured compute reduction.
- **Result: 4.1% reduction — well under the 25–30% target.** Per the plan's own pre-committed fallback: **this does not kill the project.** Decision: drop the trie-sharing claim, keep the base mechanism (1a, already validated independently). Not re-tested at larger scale before dropping — the plan allowed for "fully exhaust before giving up" rigor (as was done for Technique A's tau sweep), but given the gap to target (4.1% vs. 25-30%, roughly 6-7x short) and that this was always a bonus/non-load-bearing mechanism, further chasing it was judged not worth the time against the size of the shortfall.

### 1c. Confidence-adaptive δ — **MOOT (depended on the now-dropped δ-knob), mechanically validated**

- [x] Ran the controller on a real match trace (after fixing a self-inflicted calibration bug — reused the toy example's `rejection_threshold=40`, which was miscalibrated for real-audio cost magnitudes in the hundreds; recalibrating to the observed cost range fixed it). Confirmed sensible, monotonic behavior: confidence rose to 0.52 as the match improved, fell back as it worsened.
- **Since 1a's decision rule killed the δ-knob this mechanism was built to control, it has no remaining purpose.** Decision: drop, not because it failed its own test, but because its target (adaptive control of a knob that itself doesn't work) no longer exists.

**Overall Phase 1 outcome:** the original, already-validated-as-novel base mechanism (1a) is confirmed to work on real speech — 87% of matching work skipped for free, zero accuracy cost. All three add-on mechanisms proposed to push novelty higher (δ-knob, trie-sharing, adaptive control) are dropped. The project proceeds as the original medium-novelty Technique B, now backed by real measurement rather than just a plan.

**Gate 1: PASSED** on the base mechanism — proceeding to Phase 2 with a narrower, confirmed-working scope.

---

## Phase 2 — Algorithm and cost-model refinement (Weeks 4–8)

**Goal:** precise, implementable specifications for the mechanism that survived Phase 1 — the base run-length matching engine, at δ=0, no trie, no adaptive control (all three add-ons dropped per Phase 1's results above).

- [x] ~~Finalize the run encoder... adaptive variant~~ — simplified: fixed δ=0 only (the natural spike-driven run structure), no adaptive knob needed since the knob itself was dropped.
- [x] ~~Finalize the trie data structure...~~ — dropped, not applicable.
- [x] **Closed-form block-cost computation implemented and validated. Done 2026-12-05** (`code/technique_b/run_length_dtw.py`). Derivation: within a run-pair block, every cell shares the same local cost `d`, so the cheapest path between any two points is `d * max(row_steps, col_steps)` (diagonal moves cover both dimensions per unit cost) — this gives a closed form for a block's output boundary from its input boundary, swept run-by-run rather than frame-by-frame.
  - **Two real, subtle bugs found and fixed via testing, not assumed away:** (1) treated the global row-0/column-0 boundary as a flexible recurrence waypoint when it's actually a fixed definitional value; (2) more generally, `right_col[0]`/`bottom_row[0]` (the "zero frames of this run consumed yet" edge) were being re-derived via the min-formula instead of simply copied from the already-known boundary — this let the formula double-count edges that were never actually walked, producing spuriously low (wrong) costs. Caught by a 200-case randomized self-test failing at 2/200 — exactly why the self-test was written before trusting any result.
  - **Validated: 3,000 random synthetic cases + 500 length-1-run edge cases + 30 real Speech-Commands-audio pairs, all bit-exact matches** against `run_dtw.dense_dtw` (the Phase 1 brute-force reference).
- [x] **Honest finding: correct, not yet fast.** On a real clip pair (108 vs. 138 runs, compressed from 1,000 frames each), `run_length_dtw` took 1.4s vs. `dense_dtw`'s 0.5s — **slower**, despite being run-count-aware in its outer loop. This implementation proves the algorithm is correct; it does not yet achieve the O(1)-per-cell closed form the published AWarp/Froese et al. algorithms reach (each block here still costs O(run-length) internally via a min-scan, not O(1)). Getting that last optimization right requires working from their exact published derivation rather than a from-scratch reconstruction — deliberately deferred rather than risk a third subtle bug for a speed benefit that is, in any case, primarily a Phase 3 hardware-parallelism concern (the systolic array's per-PE parallelism is the real source of the hardware speed benefit, not this software reference's sequential running time).

**Gate 2: PASSED on correctness** (the actual requirement — "behavioral model matches full recompute exactly on all logged traces"). The O(1)-per-block speed optimization remains open, explicitly flagged as Phase 3 work, not silently assumed solved.

---

## Phase 3 — RTL microarchitecture (Weeks 9–18)

**Goal:** synthesizable RTL for the single surviving mechanism (run-length matching at δ=0, no trie, no adaptive control — all dropped per Phase 1), plus a clean, same-platform ablation baseline. Simplified from the original three-way ablation (which compared mechanisms against each other) to a two-way ablation: proposed (run-length-aware) vs. baseline (dense, frame-by-frame — the EchoChat-style design every existing chip uses), matching the same "forced-recompute baseline" discipline used for Technique A.

**Language note:** written in Verilog (the author's stronger language) rather than VHDL, which the rest of the author's RTL work uses — GHDL (VHDL simulator) is blocked by macOS Gatekeeper on this machine with no alternative available, and Verilog has working tooling (`iverilog`) here. Decided to make Verilog the actual deliverable language going forward rather than a temporary stand-in to port later, since familiarity matters more than consistency with other projects for getting this right.

- [x] **Run encoder per channel group — implemented and verified, 2026-12-05.** `code/technique_b/rtl/run_encoder.v` + `run_encoder_tb.v`. Verified against **real audio**, not synthetic vectors: test stimulus and expected outputs were generated directly from the Python golden reference (`run_encoder.py`) run on an actual Speech Commands clip (1,000 samples, 108 runs, same `yes`-class clip used in Phase 1/2 validation). Simulated with `iverilog`/`vvp` — **all 108 runs matched the Python reference exactly** (value and length, bit-for-bit) across all 1,000 cycles, including a `flush` signal added to correctly emit the final open run at end-of-stream (a gap the first draft missed — Python's reference always appends the trailing run; the RTL needed an explicit end-of-stream signal to do the same, since hardware has no implicit "loop ended" event).
- [x] **Systolic subsequence-DTW array (the baseline, frame-driven design) — implemented and verified, 2026-12-05.** `dtw_pe.v` (one processing element) + `dtw_array.v` (NUM_PES-element array with free-start boundary) + `dtw_array_tb.v`. This is also the Phase 3 baseline-ablation variant: standard dense/frame-by-frame systolic matching, the same architecture class every existing KWS chip uses (including EchoChat) — built first, deliberately, as the lower-risk design to validate the core systolic retiming before attempting the harder run-aware array on top of it.
  - Verified against a **real audio template (40 samples with genuine signal variation, not silence) and a real 1,000-sample stream**, both derived from the same Speech Commands pipeline as every other validation in this project. Expected values computed via a direct independent Python DTW matrix computation, checked **every single cycle** (not just the final answer) across all 1,000 input samples, correctly accounting for the array's inherent systolic pipeline latency (NUM_PES−1 cycles between feeding a sample and seeing its result).
  - **Three real bugs found and fixed via this testing, not assumed away:**
    1. A Verilog syntax issue (adjacent string literals don't auto-concatenate across lines, unlike C).
    2. **A genuine testbench race condition**: checks performed immediately after `@(posedge clk)` could read signals *before* the DUT's own always blocks committed their nonblocking-assignment updates for that same edge — fixed by adding a `#1` delay after every clock edge before sampling, applied retroactively to `run_encoder_tb.v` too (re-confirmed that earlier 108/108 pass was genuine, not a lucky race).
    3. **A real RTL design bug**: `diag_reg` (each PE's stored diagonal predecessor D[i−1,j−1]) reset to 0 instead of infinity. Zero is only correct for the true origin PE; every other PE's first valid cycle needs D[0,j−1]=∞, and the 0 reset let a PE's very first sample treat a nonexistent "free" diagonal path as real, producing a spuriously low (wrong) cost. Caught by comparing every cycle against the Python reference, not just the final answer — exactly the kind of bug a final-answer-only test would have missed entirely (the final result still happened to converge correctly by the end of the 1,000-sample stream, masking the early-cycle corruption).
  - **Result: all 1,000 cycles matched the Python reference exactly**, including the final answer (cost 52).
- [x] **Run-length-aware array via provable early settling — implemented and verified, 2026-12-06. This is the actual novel contribution.** `run_sequencer.v` + a `stable`/`all_settled` extension to `dtw_pe.v`/`dtw_array.v` + `run_sequencer_tb.v`.
  - **The mechanism:** each PE exposes a `stable` flag (this cycle's update left its cost register unchanged); when every PE in the array reports stable simultaneously, the array has provably reached a fixed point — a deterministic recurrence fed identical input forever after produces identical output, so every further cycle of the same run is proven redundant and can be skipped outright. A free-start-specific argument (PE 0 always saturates within 1 cycle, since "restart here for free" is always available) means this convergence is fast in the common case, though not bounded in the adversarial worst case — the mechanism falls back to running a run's full length in that case, trading away the speedup but never correctness.
  - **Correctness proof, not just argument:** verified with a dual-array testbench — one `dtw_array` driven densely (frame-by-frame, the already-validated baseline), one driven by `run_sequencer` from real run-length-encoded audio with early exit active. After every one of 138 real runs, every PE's internal cost register was compared directly between the two arrays. **All 138 checkpoints matched exactly** — direct proof that skipping settled cycles never changes the result, on real data, not just by argument.
  - **The quantified result:** the run-driven array needed only **452 actively-clocked cycles out of 1,000 original frames — a verified 45.2% reduction in array compute**, on top of (not instead of) the already-smaller run count (138 runs). This is the real, measured hardware benefit behind the original "do work proportional to runs, not frames" claim.
  - **Correction, 2026-12-06: the figure above was originally reported as 314 cycles / 68.6%, which undercounted.** `run_sequencer_tb.v`'s driven-cycle tally missed each run's first `cycle_pulse` (it fires on the same clock edge `run_valid` is sampled, one edge before the tally's counting loop started), silently dropping exactly one cycle per run — 138 cycles total, and 452 − 314 = 138 confirms it exactly. Found while building an independent Python cycle-accurate model of the array for an unrelated check (see the Phase 3 investigation below), which disagreed with the committed number; traced to the testbench's counting logic, not the design — the per-PE register correctness (138/138 checkpoints against the dense reference) was unaffected throughout. Fixed in `rtl/tb/run_sequencer_tb.v` and the equivalent counting loop in `rtl/stress/generate_and_run_stress_tests.py`; both re-verified passing (138/138 checkpoints, 30/30 stress trials) with the corrected tally.
  - This baseline (dense) array remains the Phase 3 ablation control point, not a discarded stepping stone — it's the "forced full computation" comparison the plan always called for.
- [x] Streaming subsequence (free-start) mode is already implemented above (D[i,0]=0 boundary).
- [x] **Lower-bound early abandonment — investigated 2026-12-06, DROPPED: structurally incompatible with this architecture, not merely hard to tune.** The classical (UCR-DTW/LB_Keogh) technique prunes a candidate the moment its accumulating cost exceeds a threshold, relying on that cost never going back down as more of the path is added. Attempted proof: for a fixed row i, D[i,j] is non-decreasing in j, because the recurrence `D[i,j] = d(x_i,y_j) + min(D[i-1,j], D[i,j-1], D[i-1,j-1])` always includes `D[i,j-1]` in the min and `d >= 0`. **Falsified by a randomized self-test before any RTL was touched** (`model/run_dtw.py`'s attempt, since reverted — kept out of the tree since it's wrong, not left in as failing code): real counterexample, row 28 of a 43-frame/9-template random trial, `D[i,:] = [0,3,3,6,9,7,8,13,16,11]` — column 8 hits 16 (would trip any threshold below it), yet the final column drops back to 11, because `D[i,9] = d + min(D[i-1,9]=9, D[i,8]=16, D[i-1,8]=13)` takes the **`top` predecessor from the previous row**, bypassing the expensive same-row path entirely. This is not a tunable edge case: the `top` term is exactly the mechanism that fuses every possible match start into one continuously-updated matrix (the thing that makes this engine efficient in the first place), and it structurally breaks the "cost only grows" premise early abandonment depends on. The anti-diagonal lower bound that *does* hold for classical batch DTW degenerates to a trivial 0 here too, since the free-start boundary `D[i,0]=0` touches every diagonal. **What would be required:** abandoning the row/diagonal fusion in favor of per-candidate batch recomputation — i.e., reverting to the windowed, restart-per-candidate baseline this whole project exists to beat. Not pursued. No RTL changes made for this item.
- [x] **Sakoe–Chiba band — investigated and validated in a Python reference 2026-12-06; DECIDED AGAINST 2026-12-06, not implemented.** Was `model/banded_dtw.py`, removed once the decision was made rather than kept around as unmaintained, unused code — the derivation and validation results below are the record of why.
  - **Why the textbook `|i - j| <= R` check doesn't apply:** the input stream is unbounded and free-start, so the absolute index difference carries no warp information (a match starting late can have arbitrarily large `i - j` and still be a perfect match). The well-defined local quantity is `steps(i,j)`: input frames consumed, since its own free-start entry point, by whichever path reaches (i,j). Band condition: `|steps(i,j) - j| <= R`.
  - **First attempt (single `(cost, steps)` scalar per cell, steps taken from whichever predecessor wins the cost argmin — the natural generalization of how `dtw_pe.v`'s `min3` already picks a winning predecessor) was also falsified by the self-test**, against an independently-coded brute-force reference (classical banded DTW re-run from every possible start point `i0`, no shared recurrence with the candidate implementation). Real counterexample: `x=[0,4,2,2,5,1,3,1]`, `y=[1,1,0,1]`, `R=2` — true banded optimum is 5, single-scalar version reported 7. Cause: at `(i=6,j=1)` the cheapest cost (0, steps=1, a fresh restart) cannot reach `j=4` within the band at all (`|1-4|=3 > R`); only a strictly costlier (cost 4, steps 2) alternative survives to the true optimum, and the single-scalar version had already discarded it for being locally non-optimal. Cost and steps cannot be collapsed to one pair per cell.
  - **Fix: track cost as a function of every steps offset within the band** — `2R+1` values per cell instead of 1, indexed by `o = steps - j`, with `D[i,j,o] = d(x_i,y_j) + min(D[i-1,j,o-1], D[i-1,j-1,o], D[i,j-1,o+1])` (top/diag/left, each shifting the offset per how that move changes steps vs. j). One more real bug caught here too: a "left" transition sourced from the virtual `j=0` boundary is bogus (it would mean "y_1 matched to x_i without x_i being consumed") and, left in, silently manufactured a phantom low-steps state that satisfied the band too easily — fixed by only allowing the boundary to be left via the diag-type transition.
  - **Validated**, not just asserted: reproduces the unbanded reference exactly when R is large enough to never bind; banded cost is never lower than the unbanded cost at any R (soundness); and the actual banded numbers match the independent per-start-point brute-force reference exactly — 4,538+ cells checked across 300+ randomized trials, zero mismatches, plus confirmed on the Phase 3 real-audio fixture (`rtl/fixtures/dtw_template.txt`/`dtw_stream.txt`, 40-frame template vs. 1,000-frame stream): at R as low as 2, the band-constrained best cost still matches the unbanded best (52) exactly.
  - **Why this is not simple PE masking, and why RTL is deferred rather than attempted now:** the fix above means each PE's single cost register would need to become a `(2R+1)`-wide register file (not O(1) extra state) — register/comparator count per PE scales with band width, e.g. 5x at R=2, 9x at R=4, 33x at R=16, across all `NUM_PES`. The final-cost extraction and `best_cost_so_far` update become a `(2R+1)`-way reduction instead of a single compare. The existing convergence detector's `stable`/`all_settled` signal (`run_sequencer.v`'s early-exit mechanism from the previous item) would need extending to "every offset register is simultaneously stable" — a real, necessary consequence of the wider per-cell state, not a gratuitous edit, but still a change to a mechanism this plan said not to touch without reason. Given the area cost is substantial and the resulting compute-reduction story is not yet established (unlike run-length early-settling, which has a measured 45.2% cycle reduction, banding's benefit here would need to come from something other than this array's own cycle count, since all `2R+1` offsets must still update every cycle), RTL implementation is not pursued: the area cost was judged not worth it for this architecture given no established compute-reduction payoff.
- [ ] On-device enrollment path: writing a few new runs for a user-recorded keyword.

**Gate 3:** all variants simulate correctly in isolation; ready for integration verification.

---

## Phase 4 — Verification (Weeks 16–22, overlaps Phase 3)

| Verification layer | Required tests / properties |
| :---- | :---- |
| Functional reference | Every match decision and warping cost compared against the Phase 2 behavioral model, across randomized audio, template banks, and δ settings. |
| Trie correctness | No incorrect sharing (two templates erroneously merged), no missed divergence, correct branch/merge on enrollment of a new template. |
| Confidence controller | No oscillation/instability in δ adaptation; bounded worst-case δ (never degrades below a safety floor). |
| Streaming/hazard | No read of a run before it's written; correct behavior across stream boundaries, enrollment during active matching, buffer backpressure. |
| Formal / assertions | One-hot trie-branch selection, no overbooking of shared-cost storage, confidence-controller bounded-range invariants. |

**Gate 4:** zero mismatches against the golden model across the full randomized regression; all assertions pass.

---

## Phase 5 — FPGA/ASIC implementation and measurement (Weeks 20–30)

- [ ] FPGA prototype first (fast iteration, matches EchoChat's PYNQ-class comparability), then synthesis/place-and-route in 40 or 28 nm for the ASIC-flow numbers the original plan called for.
- [ ] Measure **gate-level activity power on real audio** — not an estimate, per the cross-cutting lesson from all five source papers.
- [ ] Report accuracy on the full keyword set, false-accepts/hour on a streaming noise test across SNR, nJ/decision, decision latency, and area — for all three ablation variants from Phase 3, plus EchoChat (DTW Lite and full DTW) and an MFCC+DSCNN baseline built in the same flow.

**Gate 5:** measured (not estimated) energy/latency/accuracy numbers exist for every ablation variant, from the same board/flow, same measurement method.

---

## Phase 6 — Evaluation and ablations (Weeks 28–34, overlaps Phase 5)

- [ ] Three-way ablation (base / +sharing / +sharing+adaptive-δ): quantify each mechanism's individual and combined contribution to energy, latency, and accuracy.
- [ ] Scaling: does trie-sharing's benefit hold as the template bank grows (12 → 30 → 50+ keywords)? Report this curve explicitly — a benefit that only exists at small K is a much weaker claim.
- [ ] Sensitivity: δ choice, confidence-threshold choice, robustness across speakers/noise conditions.
- [ ] Explicit statement, per the cross-cutting rule established across every technique analyzed so far: energy per decision from measured power, accuracy at the reported operating point, every baseline re-run on the same platform or clearly labeled otherwise.

**Gate 6:** results support a clean, falsifiable headline claim (e.g., "Nx energy reduction at matched accuracy, with trie-sharing contributing Y% of that on top of the base run-length mechanism, scaling to Z-keyword banks").

---

## Phase 7 — Writing and submission (Weeks 33–40)

- [ ] Structure: motivating measurement (Phase 1 memos) → the two mechanisms and their closed-form cost models (Phase 2) → datapath (Phase 3) → verification (Phase 4) → measured results and three-way ablation (Phases 5–6) → related work and novelty positioning → limitations stated plainly (whichever of 1b/1c didn't survive, say so and why).
- [ ] Novelty positioning: confirm against whatever Phase 0's fresh search turned up for trie-sharing and adaptive-δ specifically — these are the two claims least covered by the original gaps-document search.
- [ ] Contributions list, written to match whatever actually survived Phase 1 — do not claim mechanisms that were dropped.
- [ ] Target venues: IEEE TCAS-I, IEEE TVLSI, IEEE JETCAS; JSSC if silicon measurements are available.
- [ ] Reproducibility artifact: RTL, behavioral model, template-bank construction scripts, audio traces, measurement methodology.

**Gate 7:** draft complete, every claim traceable to a specific logged measurement, no claim surviving from a mechanism that failed its own gate.

---

## Running risk register

| Risk | Trigger | Response |
| :--- | :--- | :--- |
| Trie-sharing gives negligible compute reduction | Phase 1b measurement | Drop the claim, keep the base mechanism alone — already independently novel and lower-risk |
| Trie-sharing only works for a handful of very similar keywords | Phase 1b scaling check | Report the scaling limit honestly; scope the claim to small-vocabulary KWS rather than overclaiming generality |
| Confidence controller unstable or barely better than static δ | Phase 1c / Phase 4 | Drop the adaptive mechanism, keep fixed-δ sharing — same fallback logic as above |
| A closer prior-art match for trie-sharing surfaces later | Any phase | Re-run the Phase 0 novelty search before Phase 7 writing locks in claims; this is the least-checked claim in the whole plan |
| Spiking front-end encoder unavailable/hard to reproduce | Phase 0/1 | Use a documented quantized-MFCC stand-in and state the substitution explicitly; re-run with the real encoder before Phase 5 if it becomes available |
| Energy/accuracy gains don't survive real noise conditions | Phase 6 | Report the degradation honestly, scope the claim to the SNR range where it holds |

## Immediate next action

Start Phase 0 now: run the three novelty searches (base mechanism re-confirmation, trie-sharing, adaptive-δ) before writing any simulation code — trie-sharing in particular is a new claim that hasn't been checked at all yet, and it's cheap to find out now whether it's already been done in software elsewhere.
