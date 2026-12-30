# Droslither 0.8.0 · offline experiments

### Running a trial

From the installed project directory, close Droslither and run `./run.sh --lab`. From the live application use **Сеанс → Открыть автономную лабораторию** (⇧⌘L). This one-way transition stops the controller, capture, reader and logging. Quit and reopen to return to live operation. Standalone mode does not start the mouse helper, capture, network listener or permission workflow. The application and lab share an exclusive session lock. Close the window before running batches.

1. Choose the scene, encoder, body and motor interpretation. «Отразить» reflects the scene. «Разомкнутый контур» holds the observer still while stimuli evolve independently.
2. Edit numeric values, then press «Сброс». Changing a selector starts a fresh configuration automatically. Times are multiples of 20 ms. «Опыт» controls trial length and «Показ» controls stimulus duration. The default is 3000 ms for each. Extend both for long trials.
3. Press «Старт» or Space. «Пауза» freezes simulated time. White shows heading and pink shows the requested bearing. In velocity and pulse modes the neural yaw command supersedes this bearing. Green discs are collectible. Orange discs are physical obstacles. The outside ring shows visible stimulus bearings. «Панорама 2,5D» adds a head-centred strip with zero straight ahead and orange for expansion.
4. Inspect measured rates in Hz (left/right), plots of right minus left, normalized turn, feedback and boost-request tracks. The anatomical display samples actual rows for rendering. Its brightness is filtered activity. Use «Сохранить опыт…» after completion to save a JSONL summary and up to one second of contact history. Use batch traces for every tick.

The local installation requires the existing separately supplied FlySim bridge. The read-only annotation index uses the same supplemental v783 TSV and model manifest as setup. A cached model without the original `.cache/annotations-783.tsv` can run live but cannot run the lab. Restore the exact file referenced in setup.sh and rebuild. Distributed-phase experiments also require the optional local bridge capability `droslither_spread_phase`. Unsupported requests fail explicitly. No datasets or bridge sources are distributed here.

### What drives movement

- `LabWorld.swift` integrates a disc of diameter one body width at 20 ms fixed intervals. Speed defaults to 4.25 widths/s, actuator delay to 60 ms and yaw limit to 3.2 rad/s. Collisions are sampled at tick ends. The model omits trailing-body dynamics and game acceleration. Scores count disc contacts. Boost is recorded as a request only. No evaluator, target choice, reference policy or reward enters the decoder.
- `reference` supplies local labelled geometry to the production food and threat encoders. `visual` instead uses overhead angular size, contrast, crowding and positive relative expansion. `retina` samples nearest eye-level surfaces along 360 one-degree rays up to 15 widths. Upright cylinders and a plane produce visible spans, approximate elevation and occlusion. Nearby edges can split or merge. Apparent slip and log-size growth use correspondence in angle and size without persistent identities. Matching can be ambiguous. The height model does not resolve vertical overlap.
- Both feature modes use small-object and expansion proxies. The controller still compresses them into bilateral inputs. Angular velocity is measured without assigning individual T4/T5 directions. No validated mapping from these v783 positions to receptive fields was found. Coordinates alone do not justify one. Lab T4a drive is zero, with all eight T4/T5 subtypes passively monitored. No odor or motivational drive is assumed.
- `LabExperiment.swift` owns a full production `Brain` on one queue. Each sample runs twenty 1 ms Metal steps. Current settings cap LC10a/LPLC2/T4a at 104/125/35 Hz. Onset gates are 8/6/8 Hz with release below 75% of onset. Positive clamps replace intrinsic firing after refractory handling. Zero releases cells. Reported Hz are means of per-cell filtered rates (0.02 update coefficient per tick), sampled at batch end. Requested, applied and measured rates have different meanings.
- `spread` uses reference geometry with a deterministic fractional starting phase (row ordinal + 0.5) / group count on each clamp rising edge. The suffix `-spread` does the same for feature modes. This changes spike timing and first-spike latency together. It is an engineering perturbation. Synapses, cell identities and weights stay fixed. Fresh trials clear transient membrane, synaptic, refractory, spike, phase, rate and decoder state. Only an explicit isolated open-loop pulse control resets during a trial.
- The production readout combines DNa12 right minus left (gain 0.07) and DNp01 left minus right outside a 6 Hz deadband (gain 0.04). It applies tanh with factor 1.4, a 0.025 threshold, 75 ms smoothing and a rate limit of 5.3/s. The bearing mode uses production cursor geometry and 24 ms cursor smoothing. In `LabMotor.swift`, velocity maps filtered turn to angular rate. Transient steering uses an 80 ms pulse above magnitude 0.16, rearmed below 0.08. Walking optionally reduces speed using bilateral mean DNp09 divided by 20 Hz, clipped to one, with maximum changes of −0.25/+0.10 per tick. This tests a common-mode speed channel. No sign or gain depends on the scene.
- `LabMetrics` scores direction only for trials with a defined side. Symmetric cases have no assigned correct direction. Positive is clockwise on the display. A first response requires absolute turn ≥0.16. Onsets use trial time in 20 ms bins. A silent sample has both DNa12 and both DNp01 rates below 1 Hz. Strong opposing outputs can also cancel. Wall-clock throughput excludes serialization, display waits and startup.

### Reproduction

Use `./setup.sh --check --lab-check` for a staged build or the installed commands below. Results are local. The seed shifts initial distance by at most 0.3 widths. Seed zero gives exact nominal distance. The two members of a mirrored pair use the same range. Symmetric mirrors are duplicates. Seed 97 was held out from the initial comparisons. Seeds do not randomize connectivity.

```sh
./run.sh --lab-check
mkdir -p .cache/trials
for seed in 1 97; do
  ./run.sh --lab-batch --duration 1800 --scenes target,trail,flank,frontal,crossing,wall,conflict --pairs --seed "$seed" --modes reference,spread,visual --trace > ".cache/trials/c$seed.jsonl"
done
python3 -B tools/lab_report.py .cache/trials/c*.jsonl

pulses() {
  ./run.sh --lab-batch --open --pulse 200 --duration 1000 --scenes target,flank,frontal --pairs --seed 0 --modes reference,spread --trace "$@"
}
pulses > .cache/trials/state.jsonl
pulses --isolated > .cache/trials/reset.jsonl
python3 -B tools/pulses.py .cache/trials/state.jsonl .cache/trials/reset.jsonl
./run.sh --lab-batch --open --pulse 1000 --duration 3000 --scenes target --seed 0 --pairs --modes reference,spread --trace > .cache/trials/long.jsonl

bodies() {
  ./run.sh --lab-batch --duration 1600 --scenes approach,frontal,barrier,sweeping,parallel,trail --pairs --history "$@"
}
for seed in 1 97; do
  bodies --seed "$seed" --modes spread > ".cache/trials/bearing-$seed.jsonl"
  bodies --seed "$seed" --modes spread --body walk > ".cache/trials/walk-$seed.jsonl"
  for decoder in velocity transient; do
    bodies --seed "$seed" --modes spread --decoder "$decoder" > ".cache/trials/$decoder-$seed.jsonl"
  done
done
bodies --seed 97 --modes spread --body walk --no-brake > .cache/trials/no-brake.jsonl
bodies --seed 97 --modes retina-spread > .cache/trials/retina.jsonl
./run.sh --lab-batch --duration 1600 --scenes frontal,approach --seed 1 --modes reference,spread --history > .cache/trials/contact.jsonl
python3 -B tools/collisions.py .cache/trials/contact.jsonl
python3 src/lab_rows.py .cache/flywire.bin .cache/annotations-783.tsv .cache/trials/groups.json --audit > .cache/trials/ids.csv
python3 tools/inputs.py .cache/flywire.bin .cache/trials/ids.csv > .cache/trials/weights.csv
```

Other controls include `--trials N` (successive seeds), `--distance`, `--offset`, `--size`, `--speed`, `--stimulus-speed`, `--turn`, `--delay` and `--exposure`. Additional scenes are empty, symmetric, choice and expanding. Trace rows contain stimulus and neural measurements before movement, requested and delayed commands, then resulting position and heading. Times are end-of-step simulated ms. The trial number joins rows to the following summary and is local to each run. Arrays of bilateral rates are left then right. An omitted executed command means the delay buffer is still filling. Run the report separately for different protocols, since it pools scenes by seed, loop, mode and delay.

### Identity and biological interpretation

The annotation join checks the manifest digest, unique root IDs, encoded left/right side, row bounds and coverage of 24 bilateral groups. The audit command exports the exact roots and aliases locally. Canonical cell type takes priority over hemibrain type. LC10a has 115/119 cells left/right, LPLC2 108/102, T4a 729/734, LPLC1 68/72 and LC4 54/50. LC4 as an active prefix also matched LC40, LC45 and LC46. A staged LC4 configuration was rejected. Defaults match their exact sets.

DNa01, DNa02, DNa12, DNg13, DNp01, DNp02, DNp03, DNp09, DNp11 and DNp71 each have one audited cell per side. DNa02 and DNp02/03/09/11 use fallback labels. DNa12 retains its canonical name despite the DNa08 alias. Counting all DNp09 aliases would also include DNp71. Ipsilateral LPLC2 weight sums are +12.375/+12.925 to DNp09 versus +66.275/+66 to DNp71. No direct LC10a, LPLC2 or T4a edges reach DNa12. LPLC2 reaches DNp01 with +169.125/+206.25. Direct signed sums do not determine network response.

- [Shiu et al.](https://doi.org/10.1038/s41586-024-07763-9) motivate the connectome model. See [BEHAVIOR.md](BEHAVIOR.md) for integration assumptions. A filtered point-neuron simulation omits many physiological and behavioural state variables.
- [LC10a object tracking](https://www.sciencedirect.com/science/article/pii/S0960982223011132) and [visual gradients](https://doi.org/10.1038/s41586-022-05562-8) motivate spatial investigations. Male pursuit evidence does not establish hunger in the adult female FAFB brain. [LPLC2 looming](https://doi.org/10.1038/nature24626) involves directionally structured pathways. T4a alone cannot represent all directions and ON/OFF motion.
- [LPLC1 and PLP219](https://doi.org/10.1016/j.cub.2022.04.023) motivate collision-related slowing. No exact PLP219 label was found. [Candidate correspondences](https://reiserlab.github.io/celltype-explorer-drosophila-male-cns/types/PLP219_L.html) CB2102 and CB2712 remain separate, with ipsilateral LPLC1 input sums per cell of +138.6–157.575 and +94.325–134.2 respectively. These links do not validate identity. [DNp09 freezing](https://doi.org/10.1038/s41467-018-05875-1) depends on behavioural state. The walking brake is a deliberately limited test.
- [Walking steering](https://elifesciences.org/articles/102230) and [leg coordination](https://pmc.ncbi.nlm.nih.gov/articles/PMC10614758/) distinguish sustained and fast steering and different ipsilateral/contralateral actions. [Flight saccades and escape](https://pmc.ncbi.nlm.nih.gov/articles/PMC12977095/) provide different motor contexts. Annotation side is not a verified yaw sign. The model has no articulated legs, wings or complete ventral nerve cord. Alternative descending groups remain passive except the explicit DNp09 experiment.

### Observed results on the local Metal model

In the original 0.7 probe, both frontal contacts occurred at 960 ms. At 540 ms of food stimulation LC10a measured 76.0/7.1 Hz and both DNa12 readings rounded to zero. The following comparisons use a different matched 0.8 environment.

| 1.8 s closed loop, seeds 1 and 97 | Contacts / 28 | Mean elapsed | Collected | Silent ticks | First side correct |
|---|---:|---:|---:|---:|---:|
| Reference | 10 | 1472 ms | 9 | 53.8% | 13/16 |
| Distributed onset | 5 | 1689 ms | 19 | 40.3% | 14/16 |
| Visual, overhead | 10 | 1467 ms | 0 | 61.8% | 13/16 |

Reference versus distributed onset gave 5 vs 2 contacts on seed 1, 5 vs 3 on seed 97. Collection rates were 0.218 vs 0.402 per simulated second. Median time to a correct-side response among responders was 100 vs 90 ms and 80 vs 60 ms respectively. Median trial computation throughput was about 3.2× on both configurations. This excludes live acquisition and the cursor. The trial set is small and correlated. Distributed onset still collided with walls and conflicting stimuli.

With three identical 200 ms right-target presentations separated by 200 ms gaps, mean reference steering was +0.268, +0.008, then approximately zero. Mean stronger-side LC10a remained 14.98, 15.29 and 15.06 Hz. DNa12 fell from 14.78 to 0.01 to approximately zero. First pre/post filter onset was 60/80 ms. Isolated resets produced +0.268 each time. Distributed phases gave +0.152, +0.324, +0.016 on the right and −0.230, −0.003, approximately zero on the left. With a 1 s pulse and a 1 s gap all four monitored motor rates were below 1 Hz throughout the second 1 s pulse in both directions and modes. DNa02 was left-biased across mirrored stimuli. Other populations could remain active after release. These observations implicate state dependence upstream of motor smoothing. They do not identify an inhibitory circuit or establish normal biological adaptation.

| 1.6 s, distributed onset, six paired scenes | Contacts / 24 | Mean elapsed | Collected |
|---|---:|---:|---:|
| Snake, bearing | 3 | 1480 ms | 10 |
| Walking, common DNp09 | 5 | 1476 ms | 10 |
| Angular velocity | 7 | 1315 ms | 18 |
| Transient motor act | 13 | 1118 ms | 28 |

No full walking stop occurred. Without braking, walking matched the snake on seed 97 (0/12 contacts, four pellets), versus 2/12 with braking. Retinal distributed-phase input collided 8/12 times on that seed and collected nothing. Its occlusion check passed, but feature encoding still needs work.

At seed 1 the reference frontal trial collided at 840 ms. The last 42 ticks included 11 with weak motor output and nine with small prefilter decode. Replay of identical commands at zero delay still collided. Doubling the physical turn limit avoided contact through 840 ms. The oncoming obstacle hit at 480 ms, with neither shadow plant hit by then. Changing feedback can change the commands. A separate zero-delay closed-loop distributed-phase run had 1/8 contacts versus 3/8 at 60 ms for the same four hazard scenes. These results support a timing and dynamics contribution. They leave the cause of individual failures open.

No experimental encoder, reset schedule or body is promoted to live control. Longer continuous behaviour, verified receptive-field maps and biological validation of alternate motor readouts remain open.
