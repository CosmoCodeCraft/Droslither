# Simulator audit · 0.9

The UTF-16 shader string extracted from installed 0.8.0 matched the generated shader. The local adapter cleared released phases and checked command status. It did not change integration. Pinned FlySim fcd871e28956d58b7246bd69a9833a5b9a8a1a43 CPU update_range and Metal ev_update both decay g then add gathered weight, and add all of that state to V in the same step. At 1 ms, V gains 0.05(rest − V) + g. The converter uses 0.275 mV per signed synapse. Runtime scatter rounds each edge to Q14. A previous-tick spike drives the next tick. Threshold is inclusive, g persists across spikes, three subsequent updates skip membrane integration while accumulating g during the 2.2 ms counter. Positive periodic clamps replace intrinsic integration and force spikes without normal refractory handling.

[Shiu model](https://github.com/philshiu/Drosophila_brain_model/blob/main/model.py) and [paper](https://doi.org/10.1038/s41586-024-07763-9) motivate a separate lab-only profile, selected by --dynamics exact. Legacy remains the default. At a 1 ms grid, define a = exp(−1/20), b = exp(−1/5). Exact subthreshold evolution gives V' = −52 + a(V+52) + (a−b)g/3 and g' = bg. Arrival weights enter g after that integration. This follows from convolution of the two exponentials. No weight adjustment. Strict threshold above −45 mV resets V to −52 and clears g. A 1.8 ms delay rounds to two ticks using the older spike buffer before overwrite. A 2.2 ms refractory time rounds to two ticks between possible spikes, with the intervening tick frozen and inputs discarded. A same-tick arrival at reset is lost. Both buffers clear on reset. Rate EMA uses 0.02 per ms. The upstream host resets its shared counter before GPU execution so the batch count accumulates over all ticks. The production final-tick readout independently counts the last spike buffer.

The exact profile is a discretized comparison, not a Brian2 replication. The original Poisson targets have zero refractory time and additive voltage events. Use --input additive-random with exact for independent per-cell Bernoulli events (p = Hz / 1000, deterministic tick/row/seed hash), +68.75 mV after threshold evaluation while driven. Other choices are periodic, random (hard clamps) and additive (periodic voltage events). Distributed phases apply only to periodic stimulation. Release restores intrinsic dynamics. Grid timing, input gating and arithmetic differ from Brian2.

Run bash tests/dynamics.sh with the pinned engine and local adapter. The actual event kernel and pinned CPU ran six two-cell cases for 50 ticks each, including signed impulses, eight coincident contacts, a train, refractory bombardment and an autapse. Legacy CPU and Metal agreed at printed precision. Exact Metal agreed with independent double-precision impulse superposition to 0.000010 mV voltage and 0.000005 mV g, with identical spikes. Limits are 0.0002 mV, 0.001 Hz and 0.1 μs refractory error. The single-contact sampled peaks were 0.974129 and 0.043297 mV (22.50×). Eight contacts fired only in legacy. Batch versus last-tick counts and reset to rest also passed. This checks the local event path, without claiming full recurrent CPU/GPU parity.

## Recovery experiments

```sh
./run.sh --lab-check
for profile in legacy scale exact; do
  ./run.sh --lab-batch --open --scenes target --pairs --seed 0 --pulse 200 --duration 1000 --dynamics "$profile" --trace > ".cache/$profile.jsonl"
  python3 -B tools/activity.py ".cache/$profile.jsonl"
done
./run.sh --lab-batch --open --scenes target --pairs --seed 0 --pulse 1000 --gap 500 --duration 6000 --exposure 6000 --dynamics exact --modes reference,spread --trace >.cache/long.jsonl
./run.sh --lab-batch --straight --scenes target --seed 0 --distance 4.4598 --offset 0 --duration 840 --modes visual,edges --dynamics exact --trace >.cache/optics.jsonl
bash tools/battery.sh
```

For equal gaps omit --gap. Try --gap 1000 --duration 1400 for two 200 ms presentations, or --pulse 1000 --duration 3000. --alternate mirrors every other presentation. The open-loop --interrupt g and --interrupt spikes interventions clear synaptic state or the pending spike buffers at each 20 ms gap boundary. They leave the other 19 steps of recurrence intact. --isolated resets the entire state at subsequent onsets and is excluded from ordinary trials. --dynamics scale changes **only** the legacy membrane contribution from g to 0.05g. This isolates the missing factor and leaves the other legacy defects in place.

Right target, nominal distance, three 200 ms pulses with 200 ms gaps, no resets. Values count DNa12 spikes on both sides together.

| Profile | Spikes by pulse | Mean normalized steering |
|---|---|---|
| Legacy | 5, 0, 0 | +0.268, +0.008, 0 |
| Scaling alone | 5, 5, 5 | +0.373, +0.516, +0.518 |
| Exact | 4, 4, 4 | +0.366, +0.488, +0.490 |

Legacy and exact each imposed 476 LC10a pulses on the first exposure, first spike at 46 ms. Actual LC10a counts were 479 and 476 including intrinsic activity. At presentation two, legacy DNa12 averaged −1904 mV and g −82.08 mV across cells and 20 ms snapshots. Exact averaged −52.15 and +0.18 mV. Legacy voltage is unphysical. Longer 1000 ms gaps, changing sides and either partial interruption alone failed to recover the second DNa12 response. Scaling alone was sufficient in the matched right-target test. The readout filter carries residual motion, but cannot explain missing spikes.

Following a 1 s right pulse, the 1 s unstimulated interval had 3,898,106 legacy network spikes and zero exact spikes. On the second pulse DNa12 fired 0 versus 21 times. Excess recurrent activity and strong net negative drive to the readout coexist. This does not identify the particular inhibitory circuit. No periodic reset is used in closed loop or live.

In exact mode, first right presentation, distributed stimulation produced 522 LC10a spikes starting at 1 ms versus 476 starting at 46 ms synchronously. These conditions differ in dose and latency. Additive random stimulation produced 491 spikes from 504 events, first at 2 ms, and DNa12 counts 5/5/3 over three presentations. Periodic additive and random clamp each recovered a second response (4 and 5 spikes). No statistical claim of superior stimulation is warranted.

## Motor interpretation

The locally generated root audit follows [LAB.md](LAB.md). One cell per side was matched for each group below. DNa12 is canonical in spite of DNa08 in the alternate field. DNa02 uses the hemibrain label. DNg13 and DNa01 have canonical labels. DNp01 is annotated Giant Fiber. [Comparative connectomics](https://doi.org/10.1038/s41586-025-08925-z) links aSP22/DNa12 to posture, forelegs and mating. [Walking steering](https://elifesciences.org/articles/102230) supports investigating DNa01 and DNa02. [Leg coordination](https://pmc.ncbi.nlm.nih.gov/articles/PMC10614758/) motivates separate DNg13 analysis. [Context-dependent halting](https://pubmed.ncbi.nlm.nih.gov/39358520/) cautions against interpreting generic descending activity as speed. The walking body remains an engineered DNp09 brake. No biological steering sign is inferred from annotation side.

Exact first 200 ms target, right then left mirror. Values are measured spikes, first spike ms and mean filtered right-minus-left Hz.

| Group | Right | Left |
|---|---|---|
| DNa12 | 4 / 54 / +15.39 | 4 / 55 / −13.85 |
| DNa01 | 2 / 61 / +7.45 | 2 / 61 / −7.68 |
| DNa02 | 5 / 53 / +20.86 | 7 / 53 / −26.70 |
| DNg13 | 2 / 59 / +9.12 | 3 / 60 / −14.07 |

In the 6 s four-pulse protocol, exact synchronous DNa12 produced 21 spikes per right pulse and 21 per left pulse. Distributed onset gave 22 right and zero left on every pulse. During the first distributed left pulse, DNa01/DNa02/DNg13 still fired 4/54/26 times with bilateral mean rates 2.03/26.33/12.52 Hz. This dissociation motivates passive candidate comparisons across other sensory contexts before changing the decoder.

## Optical conflict

With fixed straight travel at 4.25 widths/s, a radius 0.16 object at 4.4598 generated 35.56 Hz LC10a per side initially. At 800 ms the request was 2.30 Hz (below clamp gate), with 61.04 Hz LPLC2 on both sides. The resulting exact DNp01 rates after that batch were 101.94/140.19 Hz. --straight prescribes observer translation only in open loop. It never steers a closed-loop body.

The exploratory edges and retina-edges modes reduce looming by angular support and by the ratio of angular slip to estimated outward-edge speed. Expansion from observer motion still exists. No object labels enter this computation. The pellet now requested 9.11 Hz per side with zero DNp01 rate at the same sample. But at seed 97, 1800 ms exact, frontal/flank/wall/approach, edges hit 4/4 versus visual 2/4. Flank peak stimulation fell from 64 Hz to zero. Keep this negative control experimental. [Eye geometry and optic flow](https://pubmed.ncbi.nlm.nih.gov/40702177/) motivate local preferred-direction fields. No verified assignment linking the local root IDs to these directions was established. There is no artificial XYZ retinotopy or new T4/T5 stimulation.

## Paired evaluation

[Per-scene results](results09.json) compare the two dynamics with identical reference sensor and motor settings. Each of four layouts varied distance, offset, speed and seed. The last two were held out. Each layout contains one frontal trial plus two orientations each for flank, crossing, wall and trail. Trials were censored at 3200 ms. Mirrors are correlated. With four independent layouts we report per-layout variability rather than a binomial confidence interval.

| Layout | Hazard contacts out of 7, legacy → exact | Trail pickups over 6.4 s |
|---|---|---|
| 110 | 6 → 1 | 8 → 16 |
| 127 | 1 → 0 | 3 → 12 |
| 144 | 3 → 1 | 13 → 17 |
| 161 | 3 → 1 | 3 → 10 |

Overall 13 → 3 contacts, mean observed hazard duration 2205 → 2974 ms. Eleven legacy-only contacts and one exact-only contact. Trail rate 1.055 → 2.148/s. Median simulation compute ratio 3.35× → 3.94× excluding serialization and rendering. A separate 7 s trail pair (seed 302, distance 6.5, exposure 7000 ms) yielded 9/3 versus 7/8 pickups by orientation. These finite trails give limited evidence about sustained seeking.

All paired results are new closed-loop runs. Collision-history shadows still replay fixed commands only through actual contact. No future commands are invented. To extend the horizon rerun the original scenario with a new --delay or --turn and longer --duration and --exposure. Feedback then changes.

## Diagnostics

The lab defaults to legacy. Select «Интеграция · опыт» for exact or «Только масштаб · опыт» for the ablation. Use periodic stimulation by default. Additive input requires exact and random input excludes distributed phase. Choose a population to inspect left/right Hz, actual spikes over 20 ms, mean voltage and g at batch end, and input requests and applied rates for the two primary sensory groups. The panorama, model and last-second contact history remain available.

Lab summary schema 9 includes protocol and neural settings. In --trace, state.network holds total spikes and spikes among currently driven cells. Other state arrays contain six entries per side, left first. These are actual spikes, input events, first spike offset 1–20 ms (0 if absent), mean voltage, mean g and mean remaining refractory ms. Use tools/activity.py for per-presentation common/differential summaries. tools/lab_report.py now emits one JSON line per distinct complete protocol and settings combination. tools/matched.py verifies the specified paired battery. Old logs are readable and kept separate. The pre-release comparison files predate schema tagging. The published values are aggregates only.
