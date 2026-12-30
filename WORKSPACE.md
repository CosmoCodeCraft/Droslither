# Droslither 0.7 workspace and startup

## Startup diagnosis

The 0.6.1 event “Окно изменилось или закрыто” came from the composite guard in `Target.inactiveReason` in `src/Mouse.swift`. Safari foreground PID and display checks had already passed. The guard selected the first usable window with that PID, then required its ID and bounds to equal the calibrated window. The records do not preserve those operands. They cannot establish whether a historical rejection was caused by a different same-process window, changed bounds or a missing window. The guard predates 0.6.1. The 0.6.1 viewport-origin change is downstream of it and cannot trigger it.

The included mouse probe reproduces a false rejection in the old lookup when a non-overlapping Safari sibling sorts ahead. The new guard resolves the calibration by ID and PID, checks its actual geometry, then evaluates occlusion at the tested point. Missing, resized, occluded and unfocused states report distinct failures. The same predicate runs in the UI and in the helper. Same-size translations within a valid monitor area translate the crop and restart capture. A resize or crossing displays can change browser chrome or viewport geometry and requires new corners when it cannot be verified. Recovery cancels actuation and requires explicit restart.

Explicit startup activates Safari, requests a raise only for a unique Accessibility window with matching geometry, and checks that foreground, geometry, fresh pose and overlay coverage agree. A zero countdown adds no fixed delay. The bounded activation wait is for fresh evidence of readiness. The helper still acknowledges arming separately and evaluates freshness, window ownership, the event tap and occlusion. Cancellation revokes the token and sends pause. User movement, game completion, an emergency stop and safety loss never re-arm the helper.

## Workspace

- **Обзор** shows the selected window, transport, data age, capture, calibration, pose, model and actuation. Use the primary control for the next step. The toolbar exposes the connection, calibration and mouse test. Select delay beside the primary control. Ctrl+Option+S is emergency stop.
- **Нейронная модель** shows the connectome and bilateral spike rates. Shift-drag pans, drag rotates, scroll zooms and double-click fits. The model-only button runs the simulator with the mouse disarmed. The model popover contains visualization and reset controls. The experimental network parameters remain in config.json.
- **Телеметрия** uses synchronized windows of 15–120 seconds and a bounded history of about five minutes. Drag or use the arrow keys to examine one time across all plots. Freeze to keep the same interval on screen while acquisition continues. Broken traces represent unavailable values. Teal and blue tracks indicate confirmed controller engagement and fresh Safari data. Vertical lines mark state transitions. Recording and the JSONL file are independent of this display buffer.
- **Диагностика** presents a searchable, filterable local history of transitions, including severity, subsystem, time and session ID. Copy results or open the full JSONL. Window bounds and IDs appear when the geometry predicate fails. Pairing secrets are excluded.

For the new Safari reader, choose “Код Safari” and paste the copied reader into the correct game tab again. The browser draws two small session-coloured marks to bind its snapshot to the calibrated viewport. Their pixels verify the tab and mapping. Player position, heading and game objects come from the socket, so pixel eye detection and head-colour calibration are unnecessary on that route. The screen fallback and old-reader route retain pixel tracking. A docked inspector can cover or resize the viewport without changing Safari's outer window. Close it or recalibrate if the verification marks do not match. The marks do not capture input and are removed when the socket closes.

The old view used a CPU raster capped at 760 pixels and drew inactive points as three-pixel L shapes. Upscaling blurred these markers. The Retina-aware raster now caps the backing dimension at 1600 pixels, uses symmetric markers and avoids interpolation on enlargement. It uses the same anatomical sample and activity mapping.

Design references: [Apple toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars), [Apple split views](https://developer.apple.com/design/human-interface-guidelines/split-views), [NN/g heuristics](https://www.nngroup.com/articles/ten-usability-heuristics/), [Shneiderman on overview and detail](https://www.madeyjay.com/teaching/papers/Shneiderman-Overview.pdf), [Grafana dashboard guidance](https://grafana.com/docs/grafana/latest/visualizations/dashboards/build-dashboards/best-practices/).

## Validation

The selected-window gate accepted 10/10 deterministic reorder fixtures. A non-overlapping sibling remains selectable, and the hidden, resized and covered cases reject separately. This is a window-gate test, not ten armed Safari games. The local socket fixture accepted an authorized pairing, rejected a wrong pairing key and expired frozen positions. The viewport proof fixture checks a valid direct pose without a head-colour sample, missing marks and stale snapshots. The combined probe also exercises fresh commands, stale commands, revoked sessions, mouse-helper IPC, scene segmentation, model responses and telemetry.

A matched 30 Hz frame replay used the same saved game image, 570×490 model viewport and displays enabled. Results are measurements of this short local replay.

| Metric | 0.6.1 | 0.7.0 |
|---|---:|---:|
| Perception rate | 29.7 Hz | 29.7 Hz |
| Simulation throughput | 0.993× | 0.997× |
| Neural batches | 48.5 Hz | 48.5 Hz |
| Median Metal batch | 9.21 ms | 8.54 ms |
| Median capture to first neural output | 29.9 ms | 28.5 ms |
| Replay process peak memory footprint | 665 MB | 676 MB |

The replay does not measure live cursor latency or total CPU/GPU utilization. The prior live baseline in the retained journal was about 29.3 Hz perception, 1.002× simulation and 48.0 Hz neural batches. A live comparison needs a new recording with the same game setup. Before an armed run the signed build still requires its normal physical mouse safety test. Browser reconnection with several real tabs, developer-tools docking, side-by-side calibration and ten consecutive armed starts require live verification.

## 0.8 reliability update

Use «Код Safari» once with the new reader. Calibration and reader pairing can now be performed in either order. Recalibrating keeps the socket. The helper still demands a foreground match and the exact current window geometry. Moves and size differences up to three logical points relative to the original calibration stop control and rebind capture only on the same display and scale. The crop can shrink but never expands. Substantial changes require corners. A new start requires three fresh pose observations. Diagnostic rejection details separate timestamp skew, missing marks and invalid camera projection. Failed direct frames used to look like screen detections because they lost their source timestamp.

A current window list placed one 28×40 Window Server surface at the cursor level (2147483630). The previous first-covering-window predicate treated it as an obstruction. Only small system cursor surfaces are excluded. Historic IDs alone cannot establish ownership. Failures now include owner, layer and geometry. The test closes popovers, floats above ordinary windows and checks visibility with a bounded wait. Panel callbacks and mouse notices are scoped to the initiating panel/token. A signed rebuild still needs the physical test followed by Ctrl+Option+S.

Use input settings → «Править зоны». Drag a frame or its lower right handle and choose «Готово». Four default rectangles cover heading, leaderboard, minimap and score. The fourth also sets the native OCR crop. Edits and layer choices persist. Screen analysis excludes these regions. Direct world geometry is independent of HUD pixels, including under the HUD. No reliable direct score was established. Length and rank remain OCR readings.

«Автоматически начинать новую партию» starts off each launch. Requires a previously armed direct round, a fresh explicit death message, the same proof, a unique visible English Play/Play Again control with a successful browser hit test and two distinct recent captures verifying both viewport marks plus a third mark at the button. The reader does not click. The helper suspends movement and retains a revocable authorization with a 160 ms heartbeat. A single mouse click is permitted, with a nine-second total deadline through new-round validation. No blind retries. Manual intervention or target loss invalidates the authorization. The new session receives a new UUID and the configured reset policy. Other languages, unsupported buttons and ambiguous deaths require manual restart.

Checked with node tests/reader.cjs and ./setup.sh --check --probe --layout-check including missing, stale, duplicate, replayed and confirmed restart evidence. Live test-panel ordering, viewport alignment, actual restart controls and repeated armed starts still require live testing. No automated gameplay was used.
