# 0.11.0 · Reliability and sensorimotor checks

The updated reader requires a fresh pairing. It gives failures sorted by rule, including player pose, camera, radius, opponent geometry, connection and payload. Malformed food is discarded and excess food is capped. Opponent diameter can be reconstructed from the client's segment-count scale when the direct value is missing. A body with missing diameter or identity can be excluded only if all its available complete geometry lies beyond the same viewport edge plus a maximum-width margin. Uncertain positions suspend input. The reader retries a broken socket twice with the same viewport proof. Native replies still expire at 105 ms or sooner and the mouse watchdog remains 160 ms.

A suspended session keeps the same helper token and physical-input veto. Recovery requires fresh same-tab snapshots, unchanged dimensions, matching player and target, and three verified capture frames within 800 ms. The helper also enforces the time limit. Explicit stop, pointer input, focus loss and target changes revoke the token. The ordinary restart confirmation still requires two distinct marked frames and permits one click. The restart checkbox is on the main window and persists a preference only. Fixtures cover the identity, freshness and restart-evidence checks. A live death-to-restart cycle and control interruption rates still require attended measurement.

## Flow and acceleration

Five private runs in 0.10.1 contained no applied external flow in 2,670 retained batches. The 8 Hz gate was too high for the normalized bilateral input. Direct mode now estimates observer translation from world-space player displacement, independent of screen panning and zoom. The corrected live profile uses a 2 Hz T4a gate. Legacy retains 8 Hz. Food and looming gates are unchanged. The lab exposes both motion gates and uses displacement in its own simulated body units.

T4/T5 direction selectivity depends on location, visual geometry and ON/OFF pathways. Here a bilateral translation proxy drives one annotated population, T4a. It does not derive retinal flow, resolve moving obstacles by subtype or simulate the fly eye. Moving bodies are still encoded in the obstacle channels, while a stationary observer has zero external translation drive. [Primary study on receptive fields and global motion](https://www.nature.com/articles/s41586-025-09276-5)

In one recorded death, the nearest sampled surface closed from about 4.2 to 0.3 body widths in the final retained sequence. LPLC2 requested activity and bilateral DNp01 activity were substantial. Steering reversed as the gap closed. This demonstrates that acquisition and stimulation were present in that sequence. It cannot determine whether different neural decoding, input timing or snake physics would have prevented contact. The DNa01, DNa02, DNg13 and DNa12 comparisons in [VALIDATION10.md](VALIDATION10.md#single-factor-research-screen) remain the matched comparison of readouts. No descending population change was promoted.

The optional boost emits about 60 ms pulses on a spike in the dominant DNp01 side only with concurrent measured LPLC2 activity and a sufficiently developed turn in the same decoded direction. It releases immediately when coordination is lost and has a 650 ms refractory interval. This is an experimental actuator policy. DNp01 is associated with a giant-fiber escape startle. The protocol does not assign physical speed directly from a firing rate or calculate an escape turn from obstacle coordinates. The laboratory uses a 1.6× speed excursion with its existing yaw limit and motor delay. At a fixed yaw limit, that enlarges turning radius. Actual Safari speed, turn limits and the length cost of acceleration may differ. The setting is off on launch.

## Matched outcomes

`bash tools/sensor11.sh` runs offline with the application closed. Seeds 222 and 857 cover food trails, long and sweeping barriers, lateral approaches, crossing, conflicts, a wall, a narrow passage, and single frontal and head-on approaches. There are 36 trials per condition, with mirrored lateral scenes and a 2.4 s limit. The pulse case changes only delivery of the experimental pulse relative to the 2 Hz condition.

| Measure | 8 Hz gate | 2 Hz gate | 2 Hz + pulse |
|---|---:|---:|---:|
| Contacts / 32 hazard trials | 13 | 13 | 13 |
| Pickups over all trials | 41 | 43 | 43 |
| Simulated seconds | 67.60 | 67.92 | 67.82 |
| Applied T4a batches | 0 / 3380 | 3360 / 3396 | 3355 / 3391 |
| Median first steering response | 60 ms | 60 ms | 60 ms |
| Median / P95 Metal compute per 20 ms batch | 4.90 / 5.21 ms | 4.91 / 5.23 ms | 4.90 / 5.20 ms |
| Delivered boost batches | 0 | 0 | 23 |

All four conflict and all four passage trials hit in each condition. The acceleration experiment established that the actuator can fire and expire. It did not improve avoidance in this sample. The separate repeated-stimulus test used three 300 ms presentations with 240 ms gaps. Expanding stimuli produced DNp01 spikes in all three windows. Translation of a disc through the stationary observer's field also evoked DNp01 under the existing obstacle encoder. That supports further separation of lateral translation and radial expansion. See [the compact summary](results11.json) for stage-level counts. The median headless lab throughput was about 3.85×. That includes trace preparation and excludes Safari capture and display composition. No claim about live latency changes follows from those measurements.

## Visualization

The model page has fixed logarithmic 0–80 Hz and linear 0–500 Hz display scales, selectable fading and an anatomical highlight for the displayed samples of each currently mapped population. Rendered point sampling is separate from network simulation. Highlighting indicates membership, and brightness indicates measured firing rate with display persistence.

Telemetry records actual whole-network spike counts per neural batch, external events and spikes in externally driven neurons separately from the last 1 ms tick. The two displayed unique-neuron windows are estimates at batch resolution. Activity is assigned to the end of each batch, so the first included batch may overlap the boundary of the nominal window. The denominator for the active fraction is all 139,255 simulated neurons. Externally driven spikes do not establish which individual spikes were causally endogenous in additive conditions.
