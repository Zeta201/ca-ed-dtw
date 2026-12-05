# Run Length Aware Elastic Matching Accelerator

This repository holds an ongoing hardware research project aimed at a publication in a top tier hardware architecture journal. The project proposes and verifies a new accelerator mechanism for keyword spotting hardware. A reader who has never seen this project before should be able to understand the whole story and the current state of the work from this one file.

## What problem this project solves

Every existing keyword spotting chip, including recent spiking front end designs such as EchoChat, processes audio at a fixed rate. The matching circuit runs once per frame whether or not anything in the audio actually changed in that frame. During silence or a steady held sound, which is most of real speech, the circuit is doing work that produces no new information at all.

This project builds a matching engine whose actual workload is paced by a spiking audio front end's own event activity instead of a fixed clock schedule. When the spiking encoder goes quiet because nothing is changing, the matching circuit also goes quiet. When the encoder reports a change, the circuit wakes up and does real work. Nobody has published a keyword spotting chip built this way before. This project both designs that mechanism and proves, through direct hardware simulation on real audio, that it produces exactly the same answer as a conventional design while touching the array far less often.

## How this research direction was chosen

The project began with a systematic review of five very recent AI accelerator papers, looking for a architectural gap that had not already been filled by other designs. That review is written up in full in `docs/gaps_analysis.md`. It identifies several candidate mechanisms and screens out the ones that already exist in some other published form.

Two candidate mechanisms survived that screening. The first candidate proposed an exact incremental update of a spiking attention state. A software only kill test was run on real event camera data before any hardware was built, following the same discipline this whole project uses throughout, test the core assumption cheaply before spending months on RTL. That test found the central assumption did not hold on the dataset tried. The attempt is not described further in this repository because the write up describing it was removed once the direction changed, but the lesson from it shaped how the second candidate was handled, always validate the real premise in software first and never trust a result that has not been checked against an independent reference.

The second candidate is the subject of this entire repository. It proposes a hardware matching engine that exploits the natural event sparsity of a spiking audio front end, built as a run length aware elastic matching accelerator for keyword spotting. The full plan, phase by phase, along with every experimental result recorded as it happened, is written up in `docs/action_plan.md`. That document is the authoritative, detailed log of the project. This README is a summary and an entry point, not a replacement for it.

## The actual mechanism, explained plainly

A spiking audio encoder only emits an event when its input changes. Between events, its output stays at a constant level. That means a stream of audio naturally compresses into a sequence of runs, each one a value and how long it lasted, instead of one sample per fixed time step.

A hardware matching engine built as a systolic array, one processing element per template position, can be driven by these runs instead of by individual frames. The key new idea in this project is a simple test each processing element can perform on itself every cycle. It compares what its own stored cost would become this cycle against what it already is. If every processing element in the whole array reports no change at the same moment, the array has reached a fixed point. Because the update rule is a deterministic function of the array's own state and its input, and because the input is being held at a constant value for the length of the current run, nothing further can change until the input itself changes. The rest of that run can be skipped outright with no loss of correctness.

This is proven two ways in this repository, not just argued. First, a direct mathematical argument shows why every register that could possibly still be drifting, not only the one register the detector directly checks, is also guaranteed to have already settled by the time the detector fires. Second, and more importantly, a hardware testbench runs two complete copies of the array side by side, one fed the full uncompressed audio one frame at a time, the other fed compressed runs with the early exit active, and compares every single internal register between the two at every run boundary. On the real audio example checked in this repository, that comparison passes at all 138 run boundaries with zero difference. A further 30 randomized trials, with randomly generated templates and streams of varying size, also pass with zero difference every time.

## What has been measured, with real numbers

On one real one second recording from the Speech Commands dataset, encoded through a real spiking wavelet front end,

the matching array needs to be actively driven for 314 cycles out of 1000 original audio frames to produce the exact same answer a conventional frame by frame design would produce. That is a measured, hardware verified reduction of about 69 percent in actual array activity.

the proposed detector adds about 84 extra logic cells to a processing element that otherwise synthesizes to about 729 cells, and adds zero extra flip flops, confirmed by running the actual Verilog through the open source Yosys synthesis tool rather than estimated by hand.

what is proven and what remains open is stated honestly throughout this project rather than overstated. The correctness of skipping cycles is proven. The worst case number of cycles needed before the array settles is not bounded for adversarial input data, only shown to be fast in the common case, and the design falls back to running a run's full length rather than ever risking a wrong answer. Real timing closure in picoseconds and real power numbers in watts have not been measured because no licensed cell library or static timing tool was available while this work was done, only relative cell counts from an open source synthesis flow. Explicit clock gating has also not yet been added to the RTL, so the cycle count reduction just described is a proven reduction in useful computation, while the matching reduction in actual power draw still depends on a synthesis tool correctly inferring gating from the existing code, which has not yet been confirmed.

## Repository layout

```
docs/
    gaps_analysis.md    the original five paper review that started this project
    action_plan.md      the complete phase by phase plan and results log

model/
    run_encoder.py            turns a spiking signal into runs, the python reference
    run_dtw.py                 a plain, brute force elastic matching reference
    run_length_dtw.py          an exact elastic matching algorithm that works directly on runs
    run_trie.py                 an exploratory sharing mechanism, tried and found not worth keeping
    confidence_controller.py    an exploratory adaptive control idea, also tried and not kept
    experiments/                 the scripts used to run the early go or no go checks
    requirements.txt             exact python package versions this project depends on

rtl/
    src/        the actual hardware design files
    tb/         the testbenches that check each design file against the python reference
    fixtures/   small real audio derived test data the testbenches read
    tools/      the script that regenerates the fixtures from raw audio
    synth_experiments/   small variant designs built only to measure logic overhead
    stress/     a script that builds and runs many randomized hardware trials
```

Two of the python files under `model`, `run_trie.py` and `confidence_controller.py`, describe ideas that were explored as possible extra contributions, tested honestly, and dropped because they did not meet their own bar. They are kept in the repository because the full project history matters, and `docs/action_plan.md` explains exactly what was tried and why each one was set aside.

## Setting up the python environment

A python virtual environment is expected under `model/venv`, which is intentionally not committed to version control since it is large and fully reproducible.

```
cd model
python3.12 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
```

The real Speech Commands audio used by the tests in this project is also not committed, since it is third party data and fairly large. It can be fetched directly from Google's own hosting.

```
cd model
mkdir -p data
curl -L -o data/mini_speech_commands.zip https://storage.googleapis.com/download.tensorflow.org/data/mini_speech_commands.zip
cd data && unzip mini_speech_commands.zip
```

## Regenerating the hardware test fixtures

The Verilog testbenches under `rtl/tb` read small text files under `rtl/fixtures` as their golden reference data. Those files are committed to this repository already so the testbenches can be run immediately, but if the raw audio handling ever changes, they can be rebuilt from scratch.

```
source model/venv/bin/activate
python3 rtl/tools/generate_test_vectors.py
```

## Running the hardware simulations

Every testbench is plain Verilog, checked with the free Icarus Verilog simulator. All three can be run from the `rtl` directory.

```
cd rtl
iverilog -o /tmp/sim.out src/run_encoder.v tb/run_encoder_tb.v && vvp /tmp/sim.out
iverilog -o /tmp/sim.out src/dtw_pe.v src/dtw_array.v tb/dtw_array_tb.v && vvp /tmp/sim.out
iverilog -o /tmp/sim.out src/dtw_pe.v src/dtw_array.v src/run_sequencer.v tb/run_sequencer_tb.v && vvp /tmp/sim.out
```

Each one prints a clear pass or fail result along with the specific numbers it checked.

## Running the randomized hardware stress test

```
source model/venv/bin/activate
python3 rtl/stress/generate_and_run_stress_tests.py
```

This builds thirty random template and stream pairs of varying size, runs each one through both the conventional array and the proposed array in direct simulation, and reports how many trials match exactly.

## Reproducing the logic overhead comparison

The small design variants under `rtl/synth_experiments` exist purely so the real overhead of the new detector logic could be measured instead of guessed. With Yosys installed,

```
cd rtl
yosys -p "read_verilog synth_experiments/dtw_pe_baseline.v; synth -top dtw_pe_baseline; stat"
yosys -p "read_verilog src/dtw_pe.v; synth -top dtw_pe; stat"
```

Comparing the cell counts in the two reports gives the real added cost of the detector logic on its own.

## Current state of the project and what is next

The core novel mechanism is designed, implemented in Verilog, and proven correct against a software reference on real audio, both for a single representative example and across many randomized trials. A smaller sequencer that drives runs into the array and consults the detector to decide when to stop early is also implemented and proven correct the same way.

What remains before this becomes a finished, submittable paper is recorded in full in `docs/action_plan.md` and currently includes adding a bounded search window and an early abandon rule to the matching array, adding a path for a user to record and add their own keyword on the device itself, full formal and randomized verification beyond what has been done so far, and finally mapping the design to a real FPGA board with measured, not estimated, power and timing, which is the only way the energy claim in this project can become fully trustworthy rather than partly trustworthy.

Anyone picking this project up should start by reading `docs/action_plan.md` in full. It is the real record of every decision made and every result found, in the order it happened, including the mistakes that were caught along the way and how they were caught. This README only summarizes it.
