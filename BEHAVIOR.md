# Droslither 0.6.1 behavior investigation

## Live baseline

The retained telemetry contains 952 armed Safari world observations across 19 round IDs. Median sustained simulation was 1.002×, vision took 5.0 ms and Metal batches took 11.5 ms. The median of 572 confirmed cursor samples was 64.0 ms from frame capture. A cursor confirmation records the operating-system pointer position.

All four motor rates were below 1 Hz in 775/952 observations. For food observations with at least 15 Hz left–right input difference and no logged obstacle within five body widths, that happened in 598/724 samples. The group was active even in individual cases with nearly silent output. One sample had 10.3/67.3 Hz applied to LC10a, 16.5/55.0 Hz measured from LC10a, and only 0.04/0.33 Hz from DNa12. Of 32 forward-obstacle samples within three body widths, 18 carried boost requests. The Safari samples contained no reported boundary observations, so these logs cannot establish boundary sensitivity.

## Neural mechanism

The packed FlyWire v783 model uses 1 ms LIF steps, −52 mV rest/reset, −45 mV threshold, 2.2 ms refractory interval, 5 ms synaptic decay, 20 ms membrane time constant and a 50 ms firing-rate filter. Signed weights use 0.275 per synapse for excitatory transmitters and −0.275 for inhibitory transmitters under FlySim's annotation rules. A signed sum describes topology, not current delivered under a particular stimulus.

| Cell type | Incoming pairs L/R | Sum of positive incoming weights L/R | Sum of negative incoming weights L/R |
|---|---:|---:|---:|
| DNa12 | 801 / 931 | 579 / 733 | −469 / −543 |
| DNa02 | 838 / 832 | 2613 / 2682 | −1451 / −1508 |
| DNa01 | 502 / 552 | 1113 / 1171 | −975 / −1093 |
| DNp01 | 648 / 624 | 1519 / 1689 | −1294 / −1260 |

Direct LC10a, LPLC2 and T4a weights to either DNa12 were zero. LPLC2 has direct ipsilateral excitation to DNp01 with weight sums +169.125 L and +206.25 R. LC10a activity therefore does not imply that DNa12 fires. In Metal step tests with sustained food drives 11%/65% of the 104 Hz cap and their reflection, DNa12 produced large initial transients followed by near-zero differences by 500 ms. DNa02 showed a strong left bias under both mirrors. DNa01 also went quiet under sustained food. The measured behavior does not support a simple readout swap or gain increase. DNa02 has a documented ipsilateral steering role in walking flies. Whole-hemisphere clamping in an isolated brain model differs from that experimental context. [Steering study](https://elifesciences.org/articles/102230)

LPLC2 feeds a looming-sensitive giant-fiber pathway associated with jump and takeoff. DNp01 lateral difference remains a simulated escape-turn signal in this application. Its activity no longer holds the game's speed button. Turning velocity, steering direction and game acceleration are distinct effects. [LPLC2 study](https://www.nature.com/articles/nature24626)

## Changes and reproducibility

- The former food encoder is retained. An experimental half-field contrast encoder removed common LC10a stimulation, but collected fewer pellets in the closed loop. This is evidence against shipping that intervention.
- Looming scales with inverse time to contact instead of raw closing speed per width. Static reach moves from 8 to 12 body widths before field-size limits. The wall experiment reproduced a threat input of 1.009 and a rejected neural batch. Occupancy saturation now keeps the static and combined drives within the accepted range.
- `Vision.swift` uses the calibrated viewport centre as the Safari input origin. Offsetting the cursor from the displaced snake head can change the mouse vector angle independently of the brain command. This mapping assumes a near-full viewport calibration. The diagnostic experiment verifies the pointer bearing for a visible head displaced 40 pixels from the input origin.
- `Brain.swift` preserves the DNa12 and DNp01 mapping and weights. The relative escape contribution scales the angular command range from 0.74 rad for pursuit to 1.40 rad for escape. The existing 75 ms decoder filter, 5.3 units/s slew limit, generation gate and mouse watchdog remain in use. Telemetry includes commanded bearing, Safari body heading and browser aim when available. The latter fields require re-pairing with the updated reader. Historical logs did not carry the actual browser heading.
- Run `./setup.sh --check --probe --with-response` for sensor, mouse-gate and isolated neural checks. Run `./setup.sh --check --behavior-probe` for the local closed-loop experiment. It uses the production encoder, full Metal model and cursor geometry. The plant has 20 ms steps, 60 ms transport delay, 3.2 rad/s turn limit and 4.25 body widths/s cruise speed. Its static obstacle, inclined boundary, food trail and conflicting stimuli use reflected geometry. It excludes real browser/network dynamics, cursor smoothing and human activity. The 3 s horizon is artificial.

## Paired closed-loop results

Ten trials per controller. Collision counts are trial counts. Survival is censored at three seconds. Directional latency is time to the first substantial correct-side yaw, among trials that produced one.

| Metric | 0.6.0 baseline | 0.6.1 |
|---|---:|---:|
| Collisions | 5/10 | 2/10 |
| Mean survival | 2160 ms | 2592 ms |
| Body obstacle survival | 1/2 | 2/2 |
| Boundary survival | 1/2 | 2/2 |
| Frontal obstacle survival | 0/2 | 0/2 |
| Food-only pellets | 3 | 5 |
| Conflict pellets | 7 | 0 |
| Substantial correct-side yaw | 5/8 scorable trials | 5/8 scorable trials |
| Median correct-side onset | 440 ms | 120 ms |

The baseline used the former optional boost output when requested, matching the reported boosted collision. The revised version uses normal speed. This is a comparison of the combined controller changes. It cannot isolate the contribution of motor speed, looming, viewport geometry or escape scaling. The tested common-mode food alternative kept the same collision count as 0.6.1 and collected two pellets total, versus five with the restored food encoder.

Frontal obstacles still require earlier or sustained asymmetric descending activity. The tested circuit can issue an escape transient, yet the bilateral rates can remain too similar to steer before contact in the closed loop. A follow-up should identify sustained opponent and pursuit pathways across the connectome, then test pathway perturbations with mirrored held and moving stimuli. The current implementation introduces no artificial direction for a symmetric stimulus. Multiplayer survival and browser heading response require post-deployment data.
