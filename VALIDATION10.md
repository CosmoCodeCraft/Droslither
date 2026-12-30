# Droslither 0.10.0 · What the closed loop can do

These are offline M4 Pro measurements. The 139,255 cells and 19,773,733 directed connections of the local FAFB v783 model were retained. All lab runs use the production Metal brain unless marked as blind controls. The live app still requires separate arming, a verified viewport and the original mouse safeguards. No live survival or cursor latency was measured in this study.

## Integration

The preferred live and mouse-free observation profile uses the existing corrected integration from [Neuron.metal](src/Neuron.metal). The stopped-only switch in the model panel persists the selection and clears neural state. Legacy remains selectable. Lab startup remains legacy for historical comparisons. Raw weights stay unchanged. Legacy and corrected dynamics are separate from sensory mapping. Reproduce historical transduction with `--modes reference`.

The [Shiu equations](https://github.com/philshiu/Drosophila_brain_model/blob/main/model.py) motivated this [network model](https://doi.org/10.1038/s41586-024-07763-9). At 1 ms the linear update in mV has the following form.

```
Vnext = -52 + (V+52) exp(-1/20) + g (exp(-1/20)-exp(-1/5))/3
gnext = g exp(-1/5) + arrival
```

Each contact contributes signed 0.275 mV before Q14 rounding. The spike threshold is above −45 mV. A spike resets V to −52 and clears g, including simultaneous arrivals. Refractory cells skip the update and incoming packets. On this grid a target can spike again two ticks later. Arrival after integration at tick +2 approximates the model's 1.8 ms delay. Imposed periodic spikes in the stimulated groups are a separate engineering choice. They differ from additive Poisson drive. See [the previous audit](VALIDATION.md) for the private adapter flags and historical profiles.

Run `bash tests/dynamics.sh` with the pinned private adapter and then `python3 tests/brian_grid.py .cache/v09/fixture.txt` in an environment with Brian2 2.10.1 and NumPy. The latter uses independent Brian2 equations, prescribed trains and an autapse. These checks exercise the actual generated Metal event code and bridge. They do not run the whole connectome in Brian2.

- Seven 50 ms circuits covered signed impulses, coincident contacts, repetition, refractory bombardment, feedback and five packets of 127 contacts. Reset, phase, spike counts and post-reset residual state were also checked. The legacy Metal and CPU voltage difference was at most 0.00000391 mV.
- Corrected Metal matched every Brian2 target spike time at 1 ms. Maximum V and g errors were 0.00000991 and 0.00000492 mV against a 0.0002 mV tolerance. Single-contact peak decreased from 0.97413 to 0.04330 mV.
- The five-packet case gave spikes at 6 and 12 ms versus 5.8 ms alone at 0.1 ms. One of 24 additional Brian2 train conditions changed spike count, with 77 versus 75 total spikes. This demonstrates sensitivity near threshold. It does not estimate full recurrent network error. We kept 1 ms.
- For seed 17, trail/conflict/wall, reference encoding, 2.4 s maximum, median/p95 neural compute per 20 ms batch was 5.82/6.28 ms legacy (360 batches) and 4.92/5.32 ms corrected (293). Peak process footprint was about 649 MB each. Contact terminated some runs early. This is headless compute time over unequal trajectories. GUI, input and capture overhead were excluded.

## What reaches the brain

The old common component in [Senses.swift](src/Senses.swift) capped a centered isolated sector at 7.51 Hz below the 8 Hz onset gate. Retaining 50% instead of 14% raises common stimulation while keeping the directional difference, 16 sectors and saturation. The two channels still lose spatial structure. LC10a is an engineered small-object input. A pickup measures contact with a disc, with no hunger or reward signal. The 8 Hz gate and 6 Hz release remain unchanged.

At four body widths a centered standard pellet changed from 2.57 to 9.17 Hz per side. Two pellets at ±1 lateral width changed from 5.08 to 18.15 Hz. In that symmetric trial the first 200 ms contained 0 versus 702 imposed events summed across LC10a. Steering reached magnitude 0.16 at 340 ms only under the new encoding, with one pickup versus zero. Symmetric stimulation does not prescribe a turn. This single trial cannot establish a reliable side preference.

The shared lab mode also injects the same time-normalized T4a translation proxy used live. Live motion uses observations and lab motion uses simulated observer displacement. The legacy reference omits external flow. This makes the moving-body shared comparison a two-component intervention. It does not isolate the full contribution of either change. The lab uses ideal disc geometry and a circular observation field. Static proximity and expansion both stimulate LPLC2 in the shared encoder.

The [browser client](https://slither.io/s/game1107249518.js) uses a nominal body diameter of 29 times sc before camera scaling. The updated reader supplies each ID and diameter, interpolated positions, center grd and separate displayed radius flux_grd. The native projection applies zoom and viewport scaling. Unknown radius or invalid sizes block direct input. Both sides limit food plus prey to 2,400. The reader orders segments from the nearest end. Gaps over six diameters are not filled. Repeat observations retain the previous stimulus, and temporal association respects owner IDs and zoom changes. This approximates a curved rendered body with sampled surfaces. JS and native fixtures passed. Pixel agreement for growing players, long bodies, different zooms and skin widths still needs an attended Safari session. Do not use an old reader with this build.

## Reproduction

Use the complete local installation with the application closed. The public checkout excludes the restricted engine adapter and model data. The versioned JSON summary contains no source traces.

```sh
node tests/reader.cjs
python3 -B tests/protocol.py
./run.sh --lab-check
./run.sh --lab-controls
./run.sh --lab-batch --dynamics exact --modes reference,shared --scenes target,symmetric,trail,conflict --distance 4 --offset 1 --seed 0 --duration 1500 --trace > .cache/food10.jsonl
bash tools/screen10.sh > .cache/reproduced10.json
```

The screen script recreates [the summary](results10.json) in a new private run directory. The independent readout runs use temporary copies of local resources without changing installed settings. Seeds 222 and 857 define a smaller and a held-out larger layout, varying size (0.65/1.45), distance (4.8/6) and speed (4/5 widths/s) together. They are not independent estimates of each factor. Mirrored pairs share geometry. Only one copy of each symmetric parallel trail is counted. The arc and replenishing arena run once per layout for up to 10 s. Other scenes run for up to 3 s with continuous exposure. Contacts end a trial. The screen estimates no population confidence intervals.

## Matched outcomes

The historical 28 hazard trials yielded 20 collisions going straight and none with either constant prefilter turn of ±0.5. All three blind controls collected zero on the eight historical trails. Constant turning gave a displacement/path ratio of 0.182 over all 36 trials. The new screen uses the same delay, turn filter, cursor transform and movement limits for blind and neural commands. Blind inputs are isolated in [Blind.swift](src/Blind.swift).

| Scene | N | Straight contacts | Each blind turn | Reference contacts | Shared contacts | Pickups reference → shared |
|---|---:|---:|---:|---:|---:|---:|
| Long barrier | 4 | 4 | 0 | 1 | 1 | — |
| Sweeping barrier | 4 | 4 | 0 | 0 | 0 | — |
| Crossing | 4 | 4 | 0 | 1 | 1 | — |
| Food plus obstacle | 4 | 4 | 0 | 4 | 4 | 10 → 10 |
| Curved perimeter | 2 | 2 | 0 | 2 | 2 | — |
| Arena | 2 | 2 | 0 | 0 | 0 | 31 → 31 |
| Parallel trails | 2 | — | — | — | — | 25 → 26 |
| Dense cluster | 4 | — | — | — | — | 42 → 44 |

Both neural encoders used corrected dynamics. Each hit the same 8 of 20 hazards. Total pickup counts rose from 108 to 111 in 12 food-bearing trials. Blind turns each collected nine in the arena and zero elsewhere. Shared arena collection was 1.55/s with mean 41.5 visited unit cells, but displacement/path was only 0.101. Low displacement alone can also reflect returning to food. No general avoidance improvement was established.

In the four shared conflict runs there were 1,254 DNa12 plus DNp01 spikes, only 4 of 228 batches with zero spikes in all four neurons, and 6 batches with opposing drives leaving less than 25% of their combined absolute magnitude. Rates can persist between spikes. Median first steering of magnitude 0.16 occurred at 60 ms. All four hit. A fast response or a high spike rate alone cannot establish useful steering.

The closed-loop reruns in [limits.sh](tools/limits.sh) regenerated all stimuli until impact or the full horizon. Removing 60 ms delay prevented one conflict impact. Doubling the turn limit from 3.2 to 6.4 rad/s still produced all six conflict and arc impacts. One arc impact was delayed to 9.26 s. The lab's existing fixed-command collision replay instead stops at the original horizon. Neither test identifies an individual live collision cause.

In results10.json the ordered differences use seed then mirror order. Progress is summed displacement divided by distance traveled. Cells are mean distinct unit squares per trial. Absolute net revolutions can miss reversals. Latency uses the first steering threshold crossing from trial start in 20 ms bins. Missing onset stays null. The closedLoop arrays contain elapsed milliseconds, contact and pickups. A different random background, true retina or online game physics was not tested.

## Single-factor research screen

The [annotation join](src/lab_rows.py) checks the v783 annotation digest, exact primary type or hemibrain fallback, unique root ID and side against packed rows. Each candidate DN had one cell per side. DNa02 uses the hemibrain fallback. The private root audit stays local. A crossed DNg13 axon does not by itself imply a sign inversion. [Walking experiments](https://pmc.ncbi.nlm.nih.gov/articles/PMC10614758/) report contralateral stride effects and ipsiversive rotation relative to the soma. We used right minus left **annotation side** throughout. This is an experimental convention. We did not reconstruct individual ventral cord projections. The [descending atlas](https://doi.org/10.1038/s41586-025-08925-z) and [steering experiments](https://elifesciences.org/articles/102230) motivate comparison, without establishing a universal snake steering neuron.

Seed 93, 1.8 s maximum, both mirrors of target, flank, crossing and conflict, one factor changed per row. Initial sign was evaluated only on the four single target or flank cases. Median onset is conditional on a response in those four trials. The six hazard cases are the denominator for contacts.

| Readout or change | Contacts | Target pickups | Conflict pickups | Correct initial signs / 4 | Median ms |
|---|---:|---:|---:|---:|---:|
| DNa12 with DNp01 | 3 | 0 | 8 | 4 | 80 |
| DNa01 | 0 | 1 | 0 | 4 | 70 |
| DNa02 | 1 | 1 | 3 | 4 | 80 |
| DNg13 | 2 | 2 | 6 | 4 | 80 |
| Remove DNp01 steering term | 6 | 0 | 7 | 2 | 80 |
| Remove DNa12 steering term | 1 | 0 | 3 | 2 | 90 |
| DNp09 brake body | 2 | 0 | 8 | 4 | 80 |
| Independent random drive | 2 | 2 | 6 | 4 | 110 |
| Additive periodic drive | 3 | 0 | 8 | 4 | 70 |

Both ablations gave two nonresponses. The escape gain ablation also affects cursor-bearing magnitude via the decoded escape fraction. These are decoder interventions, not lesions. Removing all sensory input in four separate seed-zero controls yielded no network spikes or steering. The walk option modulates speed with common DNp09 activity and never fully stopped in this screen. Live acceleration remains disabled. Generic startle activity has no established conversion to boost. None of the alternative readouts, stimulation modes or body variants was promoted.

One-second open-loop, stationary-observer trials measured peak bilateral population rates (maximum across sides and time). Under shared encoding LPLC2 peaked at 34.45 Hz for a stationary frontal disc, 73.36 approaching, 49.54 crossing, 76.42 growing and 35.78 receding. For the last trial the nominal parallel scene moves forward while the observer stays still. The experimental retina-edges proxy produced 0, 24.18, 0, 41.73 and 0 Hz respectively. LC4, LPLC1 and the eight T4/T5 population means remained zero in this protocol. This only tests propagation from the selected injected channels. We did not infer receptive fields from point coordinates. [Visual motion anatomy](https://doi.org/10.1038/s41586-025-09276-5) and [looming responses](https://doi.org/10.1038/nature24626) motivate further experiments with verified visual-field assignments. Next compare DNg13 and randomized input separately on new mixed layouts and check turning bias before combining changes.

## Private incident analysis

With local JSONL recording enabled, the app retains approximately 12 seconds, capped at 4,096 events. Manual save (⇧⌘I), interruption, control loss or completed play requests a private snapshot under `~/Library/Logs/Droslither/Incidents`. Recording off clears the ring. At most two writes may be pending. The app retains five incident files capped at 128 MiB each. Projected geometry is bounded and tagged when truncated. There are no screenshots, browser authentication marks or raw connection payloads in the archive.

Schema 1 joins projected frames to neural batches and dispatched commands by IDs. It includes capture time, geometry, requested and applied sensory rates, delivered events, spikes, decoded steering, observed aim where available, dispatch and cursor confirmations. A confirmation only describes cursor verification. Ordinary telemetry adds dynamics and per-batch left/right counts in food, threat, flow, turn and escape order.

Inspect the saved events directly for historical evidence. After closing the live app run `./run.sh --lab-replay "/path/to/incident.jsonl" exact` or substitute `legacy`. This recomputes the recorded drive sequence from rest and prints recorded and recomputed steering plus new group spike counts. It neither reconstructs an unrecorded initial brain nor moves an alternative body. Twelve batches starting at reset replayed with zero mean absolute steering difference for the same profile and 0.01137 for legacy. A partial live window may diverge even under the original profile. A synthetic retention and replay check is available through `./run.sh --lab-incident-test`.
