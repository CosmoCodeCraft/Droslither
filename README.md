# Droslither

Локальное приложение macOS для эксперимента с FlyWire. Игра работает в отдельном окне Safari. Droslither захватывает отмеченный прямоугольник, стимулирует модель по видимым объектам и преобразует активность нисходящих нейронов в команды мыши.


## 0.11.1 — Safari reliability hotfix

Refresh «Код Safari» after upgrading. Diagnostic aim is decoded in Double and wrapped modulo one revolution. An absent or malformed aim leaves world validation unaffected. The game client can replace a removed snake's ID with a sentinel during death. The reader reports the previously live ID only when it can match the same browser object, and the app still requires the armed tab and player identity. A restart needs marked button evidence, helper acknowledgement and a different verified player.

Run `node tests/reader.cjs` and `./run.sh --vision-probe` for the focused reader and native fixtures. Live restart still requires an attended check.

## 0.11.0 — Observation recovery and neural activity

[Methods and lab results](SENSORIMOTOR11.md) · [Measured summary](results11.json)

Refresh «Код Safari» after upgrading. Diagnostic details include concise validation codes. Invalid food entries can be omitted. An uncertain opponent near the viewport suspends control.

Inside an armed Safari session, a transient observation gap releases the button and holds movement commands for up to 800 ms. Three fresh screen-verified frames and the same player, tab proof, viewport and target are required for resumption. Focus loss, physical input or the emergency shortcut revoke the helper's authorization. A confirmed death from the same player may enter the existing optional restart workflow.

## 0.10.1 — Mouse verification

The verification panel runs at normal window level and uses the same confinement checks as the game. Errors identify the test panel and distinguish focus, window level, geometry and occlusion.

With the installed app closed, run `open -n -W -a "$PWD/Droslither.app" --args --mouse-window-check` to exercise the production panel against WindowServer. This check opens and closes the panel without posting input. To verify cursor movement, mouse down/up, watchdog release and the emergency shortcut, run «Проверка мыши» in the app and follow its prompts.

## 0.10.0 — Neural validation and closed-loop tests

[Methods, measurements and limitations](VALIDATION10.md) · [Offline results](results10.json)

Live gameplay and «Симуляция без мыши» default to «Интеграция 1 мс · 0.10» on the compatible Metal build. Stop control and observation before changing the model profile. «Прежняя динамика · 0.8» restores the earlier integrator. The offline lab retains its historical startup defaults. Choose «Интеграция · опыт» and «Общий · игра» there to test the new integration and transduction together.

После обновления заново вставьте «Код Safari» в игровую вкладку. Сначала проверьте проекцию в режиме «Симуляция без мыши». Запись JSONL включает локальную историю последних 12 секунд. Команды «Сохранить эпизод» и «Открыть папку эпизодов» находятся в меню «Сеанс». Перед управлением пройдите «Проверку мыши» для этой сборки и подтвердите аварийную остановку сочетанием Ctrl+Option+S.

## 0.9.0 — Historical dynamics validation

[Validation report, protocol and limitations](VALIDATION.md) · [Paired offline results](results09.json)

Run `./run.sh --lab` and choose «Интеграция · опыт» for the experimental 1 ms dynamics profile. In 0.9, live control and lab startup used legacy dynamics. The legacy integrator overstates single-contact depolarization by about 22.5×. Treat earlier behavioral conclusions as historical measurements of that implementation.

The public source excludes the local FlySim adapter. Testing the new profile requires the compatible private adapter providing dr_profile, dr_counts, dr_field and dr_ablate. setup.sh passes the independent src/Neuron.metal integration function as the third argument of prepare_metal.py. Run `bash tests/dynamics.sh` with this adapter and `python3 -B tests/protocol.py` for standalone reporting checks. Lab reporting now groups complete configurations. Pilot scripts expecting the old printed table should read JSONL instead.

## 0.8.0 — Offline sensorimotor laboratory

Run `./run.sh --lab` with the live app closed, or choose «Сеанс → Открыть автономную лабораторию» (⇧⌘L). This releases live control. The standalone laboratory requires no browser, network, screen capture or input permissions. Use «Сброс» after editing parameters, then «Старт». Run `./run.sh --lab-check` for the installed self-check.

- [Lab guide and reproducible Metal experiments](LAB.md) covers 15 scenes, two bodies, controlled pulses, the 2.5D panorama, passive readouts, matched results and collision diagnostics. Distributed stimulus onset improved short paired trials. Sustained responses remain unreliable. Live neural parameters are unchanged.
- [Live workspace and safety](WORKSPACE.md) covers independent readiness indicators, small window changes, editable HUD regions, and explicit opt-in for verified round continuation. Pair the new Safari reader and repeat the signed build's mouse safety test before a live session.
- This public source requires a separately supplied local FlySim bridge and the model data described below. No bridge, binary, dataset or signing material is included. The phase experiment is optional. Use a bridge supporting `droslither_spread_phase` for these trials.

## 0.7.0 — Research workspace

The four workspace pages separate startup readiness, the connectome, synchronized time-series inspection, and diagnostics. Start activates the selected Safari window and waits for verified readiness. Choose zero delay or a countdown next to the primary control. Re-pair Safari with the new reader for direct pose verification without a head-colour sample. See [startup diagnosis, controls and measurements](WORKSPACE.md).

## 0.6.1 — Closed-loop steering

Escape no longer triggers sustained game boost. Safari-mode steering uses the calibrated viewport centre. Threat input uses relative approach and bounded wall occupancy. See [behavior experiments and limitations](BEHAVIOR.md). Re-pair Safari to log browser aim and measured body heading.

## 0.6.0 — Optional local Safari game data

Screen perception remains the default. For a live experiment, Droslither can read visible food, prey, opponent heads and segment chains, player position and heading, camera scale and map radius from the game tab. Only the geometry needed for perception crosses a session-scoped WebSocket on 127.0.0.1. It does not intercept server traffic or write game state. The optional reader is in [src/SafariWorld.js](src/SafariWorld.js). Review it before running. It requires the expected page globals and a browser that allows a loopback WebSocket from the game origin. No change to Safari security settings is required by the app.

**Подключение вручную**

1. Пройдите «Ввод и экран… → Проверка мыши» и нажмите Ctrl+Option+S по подсказке. Используйте обычное окно Safari. Откалибруйте всю видимую игровую область и отметьте голову как обычно.
2. В Droslither нажмите «Ввод и экран… → Код Safari». Это приостановит управление и скопирует локальный код подключения. Содержимое буфера обмена заменится. Не отправляйте код другим людям.
3. Откройте консоль разработчика вкладки с игрой в отдельном окне (⌥⌘C). Вставьте код и нажмите Enter. Если инспектор изменил размеры поля, верните окно к исходной геометрии либо откалибруйте заново и повторите подключение.
4. Начните партию вручную. Проверьте надпись «Safari · Подключено» и совпадение меток в предпросмотре. Только после этого верните фокус игре и нажмите Ctrl+Option+R. Аварийная остановка — Ctrl+Option+S.
5. После перезагрузки страницы нажмите «Код Safari» ещё раз и вставьте новый код. Чтобы отключиться, выберите «Только экран». Если браузер блокирует подключение, используйте экранный режим без отключения защиты.

The listener checks the browser origin and a random session subprotocol. One outstanding poll, bounded messages and a monotonic request timestamp constrain stale input. Missing data, frozen coordinates or disconnection suspend control. The independently captured head, pose agreement, game state, calibration, active-window gate and mouse watchdog remain required. No automatic switch to another source occurs. JSONL records the source, sequence and local poll time without storing the pairing token or raw world arrays.

The reader uses the supplied game-client schema. Camera scale is fitted to a near-full-field calibration and anchored at the verified player head. Opponent radius is estimated from player width. The circular boundary assumes center (grd, grd) and radius grd. The world feed supplies the same bilateral neural encoder. Script fixtures and local socket checks do not verify the live game client. The site may change its globals or block the connection.

## 0.4 changes

- The brain panel draws the SceneKit point cloud directly in AppKit. Baseline geometry stays visible at rest and during a pause. Live highlights use the controlling FlySim instance's firing rates. Drag to rotate, scroll or pinch to zoom, and double-click to fit.
- The preview's **Разметка** toggle controls diagnostic markings. Green circles show ordinary food, yellow circles show higher estimated value, and dashed mint rings show clusters. Blue and orange masks show player and foreign bodies, red shows the boundary, and gray shows masked HUD or uncertain shapes.
- The optional `perception` object in `config.json` accepts `hud` as top-left normalized rectangles `[x, y, width, height]`, `foodValueScale` (default 1), and `foodSensitivity` (default 1.45). The defaults mask the leaderboard, minimap, and lower-left score. Food value estimates combine apparent size relative to the head with local contrast. Clusters summarize the underlying detections once. The estimate is relative and has no score units.
- Left/right LC10a stimulation uses food value, confidence, and proximity. Static body and boundary occupancy and observed approach contribute to LPLC2 input. Coherent displacement of visible particles estimates scene motion for T4a. The motor outputs remain DNa12 and DNp01. The latter uses a low-pass signal and a short threshold dwell before boosting. These are engineered interfaces for the game, and LC10a is a visual-pursuit pathway. [Ribeiro et al., Cell (2018)](https://pubmed.ncbi.nlm.nih.gov/30033367/)
- The existing launch and calibration workflow applies. The same safety test is required after changing the signed build. Use a normal Safari window and a calibrated rectangle wholly inside the game. For local checks, `./run.sh --vision-probe` exercises perception and coordinates, and `./run.sh --display-probe` tests the real application panel without arming control.

## Запуск

Откройте `Droslither.app` или выполните `./run.sh`. Для установки из исходников выполните `./setup.sh`. Установка рассчитана на Apple Silicon, macOS 15 или новее, Command Line Tools, Git, curl, uv и Python 3.11. Пакеты Python закреплены в `requirements.txt`, FlySim — на коммите, указанном в `setup.sh`. Установленное приложение использует системные библиотеки macOS и подготовленные данные. Для его запуска сеть нужна только Safari.

В настройках **Конфиденциальность и безопасность** разрешите запись экрана, универсальный доступ и мониторинг ввода только для `Droslither.app` в этой папке проекта. Кнопка **Разрешения macOS** открывает проверку из приложения. Перезапустите приложение после выдачи разрешений. Подготовьте отдельное окно Safari с игрой, по возможности с одной вкладкой. На одном экране разместите Safari и Droslither в одном рабочем пространстве. На двух мониторах поместите окно игры целиком на одном из них.

### Local signing and deployment

- Quit Droslither and run `./setup.sh` from this checkout. The canonical application is `Droslither.app` in this directory. The installer prints the absolute path and registers it for this macOS account in `~/Library/Application Support/Droslither/installed-path`. Other checkouts use this registration for launch and reject deployment to a different path. If a killed build leaves a lock, verify that no installer is running before removing `deployment.lock` in the same Application Support directory.
- The initial build prefers an available **Apple Development** identity. If more than one is available, select its uppercase SHA-1 fingerprint with `DROSLITHER_SIGN_IDENTITY`. If none is available, run `./create-local-signing.sh` once. It creates a free self-signed code-signing leaf certificate in the default user Keychain and authorizes `codesign` to use its private key. A certificate created this way can sign the local install with existing macOS trust settings. Keep the same identity for future builds. [Apple code-signing guide](https://developer.apple.com/library/archive/documentation/Security/Conceptual/CodeSigningGuide/Procedures/Procedures.html)
- The designated requirement pins `local.droslither.app` and the selected leaf certificate fingerprint. Normal rebuilds check it against the installed copy before replacing it. The first migration from an ad hoc signature changes the designated requirement and may require granting permissions once to the canonical app. A new signing identity requires a deliberate migration. [Apple designated requirements](https://developer.apple.com/library/archive/technotes/tn2206/)
- The installer builds and verifies an isolated candidate before deployment. It keeps the previous installation in `.cache/rollback.zip`. Keep backups compressed and grant permissions only to the canonical application. `./run.sh` launches the installed app, and `./run.sh --mouse-probe` checks command confinement and the watchdog in isolation. The build-specific physical mouse test still applies before autonomous control.
- `./run.sh --permissions` runs macOS preflights under the canonical application's LaunchServices identity and exits before creating a window or a mouse helper. Compare its Accessibility, Input Monitoring, and Screen Recording results before and after deploying a rebuild. `post` separately reflects the mouse-event posting preflight. This probe makes no permission requests.

## Первый запуск игры

1. Откройте **Ввод и экран… → Проверка мыши** и оставьте указатель в покое на две секунды. В синем окне приложение проверяет нажатие и отпускание кнопки по таймеру. После сообщения об успешной проверке нажмите **Ctrl+Option+S**, чтобы подтвердить действие аварийной клавиши. Проверка сохраняется для этой сборки. Калибровка и тест также доступны через меню **Сеанс**.
2. Откройте **Ввод и экран…**, выберите игровое окно Safari и нажмите **Калибровать**. В Safari наведите курсор чуть внутрь верхнего левого угла игрового поля, нажмите **Ctrl+Option+1**, затем укажите нижний правый угол через **Ctrl+Option+2**. Оставьте панели Safari и macOS за границей области.
3. Начните партию вручную. Наведите указатель на цветную часть головы рядом с глазами и нажмите **Ctrl+Option+3**. Этот образец можно также снять щелчком по голове в предпросмотре. Бирюзовая отметка показывает распознанную голову, жёлтая — короткое сопровождение при частичном перекрытии. Розовая линия показывает рассчитанное направление. Статус «Курсор подтверждён» и счётчик «Мышь» появляются после сверки положения системного курсора.
4. Нажмите **Начать** и за четыре секунды переключитесь в игру. Можно запустить отсчёт прямо в активном Safari через Ctrl+Option+R. Двигайте курсор вручную в любой момент, чтобы поставить управление на паузу. Образец головы и область сохраняются, пока геометрия окна остаётся прежней. Ускорение включается отдельным флажком.
5. Следующую партию начинайте вручную и снова подтверждайте управление. При смене размера, монитора, масштаба браузера или внешнего вида игры обновите калибровку. Если у новой змеи другой цвет, снимите новый образец головы.

| Клавиши | Действие |
| --- | --- |
| Ctrl+Option+P | Пауза |
| Ctrl+Option+R | Продолжить с обратным отсчётом |
| Ctrl+Option+S | Аварийная остановка |
| Ctrl+Option+Q | Завершить приложение |
| Ctrl+Option+1 / 2 | Углы игровой области |
| Ctrl+Option+3 | Образец цвета головы |
| Cmd+Q | Завершить приложение, когда активно его окно |

Если браузер или macOS перехватывают сочетание, движение физической мыши также отключает автономное управление. Для повторной передачи управления требуется явная команда. В окне 3D зажмите мышь для вращения и прокрутите для масштабирования. Флажок «3D-визуализация» отключает обновление облака.

## Происхождение модели

Используется FlyWire FAFB v783 и полная опубликованная таблица связей Princeton без нижнего порога на число синапсов. Строки по нейропилям суммируются на уровне направленной пары нейронов. FlySim использует LIF с шагом 1 мс и весами, пропорциональными числу синапсов. Знак задаёт аннотация главного медиатора пресинаптического нейрона. Связи с неизвестными или модулирующими медиаторами сохранены в таблице с нулевым весом. В сборке 139 255 нейронов, 19 773 733 направленные пары и 76 944 499 синапсов. Вес 2 684 590 пар равен нулю. Точные счётчики и SHA-256 входов записаны в `Droslither.app/Contents/Resources/flywire.json`.

Отмеченные координаты FlyWire соединены с вычислительными рядами по `root_id`. На экране показана выборка реальных отмеченных точек, которые могут лежать вне сомы. Цвет обновляется по частоте импульсов того же экземпляра FlySim, чей выход задаёт поворот и ускорение. В аннотациях, совпадающих с корневыми ID v783, метки LPLC2 и DNa02 взяты из поля `hemibrain_type`. Схема стимуляции LC10a, LPLC2 и T4a и привязка выхода DNa12/DNp01 к курсору — параметры демонстрации. Их можно менять в `config.json` с последующим перезапуском.

Ограничения: распознавание рассчитано на игру с камерой около головы, различимыми глазами и цветным телом. Оценки плотности объектов, приближения и границы приблизительны. Автоматический перезапуск партии отсутствует. Проверка в `./run.sh --probe` выполняется без системных событий мыши, а `./run.sh --mouse-probe` проверяет правила ограничений координат и срока действия команд.

- Коннектом и аннотации. [FlyWire FAFB v783](https://codex.flywire.ai/api/download), [Dorkenwald et al.](https://doi.org/10.1038/s41586-024-07558-y), [Schlegel et al.](https://doi.org/10.1038/s41586-024-07686-5)
- Модель и движок. [Shiu et al.](https://doi.org/10.1038/s41586-024-07763-9), [FlySim, © 2026 Epromfoundry, Inc.](https://github.com/mikewolak/flysim/blob/fcd871e28956d58b7246bd69a9833a5b9a8a1a43/LICENSE)

## Выбор компонентов

| Кандидат | Применимость |
| --- | --- |
| [FlySim](https://github.com/mikewolak/flysim) | Native C и Metal, шаги и нейронные группы через C API. Используется локально для некоммерческой демонстрации по учебной лицензии. |
| [Drosophila_brain_model](https://github.com/philshiu/Drosophila_brain_model), [drosophila-brain-mlx](https://github.com/Kisame76/drosophila-brain-mlx) | MIT. Brian2 — научная основа. Порт MLX оптимизирован на Apple Silicon и поддерживает готовые пакеты FAFB v630 и MaleCNS. |
| [charbelkassab/flybrain-snake](https://github.com/charbelkassab/flybrain-snake), [bugrax/flybrain-snake](https://github.com/bugrax/flybrain-snake) | MIT. Примеры сенсомоторной привязки для MaleCNS. Первый проект использует полный MaleCNS, второй использует его подграф. |
| [fly-brain-sim](https://github.com/kornel77777/fly-brain-sim) | MIT. 3D-просмотр v783 в браузере. Для режимов с полными скелетами нужны дополнительные крупные файлы. Проверенная ревизия аннотаций v783 совпадает со всеми ID FAFB. |
| [fly-brain-vis](https://github.com/rndlabsoy/fly-brain-vis) | Унаследованная GPLv2. Инструмент для пространственного показа записанных импульсов. Первая загрузка координат через API требует токен FlyWire. |

Данные Codex распространяются по [CC BY-NC 4.0](https://flywire.ai/guidelines). Выбранная опубликованная таблица пар Princeton не содержит аутапсов. Droslither сохраняет каждую направленную пару этой таблицы, включая пары с единичными синапсами.

## 0.4.1

The installed window was checked with the brain and game preview visible together. The brain draws through its own clipped pane, and the **Сеанс → Проверка 3D** command stimulates the real model with mouse control off. The glow stays visible on pause.

The control loop checks for a fresh frame at 60 Hz with capture still capped at 30 FPS. Preview pixels are copied on a separate queue. The full capture area and connectome remain in use. Gameplay throughput was not remeasured before closing out this version. The striped-body, nearby-food, boundary and mouse-gate probes passed.

**Сеанс → Журнал JSONL** enables an optional local log at `~/Library/Logs/Droslither/telemetry.jsonl`, sampled every 750 ms. In each record, `perceptionLive` and `neuralLive` indicate whether the corresponding timestamped sample is current. Neural spike count refers to the final 1 ms simulation tick of its batch. Left and right rates are in Hz. Logging was compiled but was not tested in a live game.

## 0.4.2

- Vision and FlySim run on separate serial queues. The neural clock holds the latest valid timestamped observation, schedules batches of 20–42 simulation milliseconds, and expires stimuli after 115 ms. Motor output retains the pose of its source frame and is rejected past 135 ms. Capture remains capped at 30 FPS with the full calibrated field of view. The existing independent mouse watchdog and its 160 ms expiry remain in force.
- Patterned bodies use contrast, cross-section support and shape. Small opponents are evaluated at image scale. The red exterior must show depth from an edge and a brighter rim with comparable geometry across two frames. Unconfirmed red regions stay eligible as obstacles.
- Food is represented by 16 egocentric sectors, clockwise from the direction of travel in screen coordinates. The spatial pattern is logged, and only bounded left/right salience is mapped to LC10a. Threat inputs combine static occupancy and measured closing, with camera compensation used to associate observations and estimate independent motion when available. Motor outputs still derive from DNa12 and DNp01. Temporal smoothing uses elapsed time.
- Instrumentation separates vision, the FlySim batch, brain drawing and preview copying. The `runtime` fields report measured rates over approximately 750 ms. `frameToDispatchMs` ends at the app's IPC send. `frameToPostMs` and `frameToCursorConfirmationMs` are available for sampled helper confirmations. They measure macOS cursor behavior and provide no confirmation from the browser.
- Enable **Сеанс → Журнал JSONL** for roughly 1.3 Hz, and **Частый журнал (до 12 Гц)** for more detail. The writer uses a bounded asynchronous queue. Schema 2 rows in `~/Library/Logs/Droslither/telemetry.jsonl` include session, frame, batch and command IDs. Paused logs omit repeated frozen neural samples. Spikes are counted across the model in the final 1 ms tick of the batch. Screen-based score and exact batch-wide spike totals are unavailable.

A short Metal replay reused a saved screen frame with 30 Hz input and 60 Hz polling. It measured vision, neural output on the main thread and optional preview copying and brain drawing, without live capture or cursor injection.

| Replay mode | Visualizations | Model / real time | Vision | Median age at first neural output |
| --- | --- | ---: | ---: | ---: |
| Serial | Off | 0.840× | 19.4 Hz | 46.4 ms |
| Independent clocks | Off | 1.004× | 29.7 Hz | 36.2 ms |
| Serial | On | 0.840× | 19.4 Hz | 56.7 ms |
| Independent clocks | On | 0.999× | 29.7 Hz | 35.6 ms |

Use `./run.sh --probe` for the local smoke checks and `./run.sh --runtime-probe path cropX cropY cropW cropH sampleX sampleY outputWidth 2` for the paired replay. Gameplay throughput and mouse confirmation latency require a live session.


## 0.5.0

- The Russian dashboard updates at about 8 Hz. The score strip shows current length, gain, best confirmed length, elapsed game time, simulation ratio, vision rate and sampled cursor latency. Inputs and measured rates have separate left and right columns. **Ввод и экран…** holds calibration, preview, overlays and mouse settings. **Модель…** holds the immediate reset and the default reset between games. Brain highlights use a fixed logarithmic scale from actual firing rates up to 500 Hz.
- Apple Vision reads native-resolution crops of the lower-left HUD and, when needed, the central menu. Length and rank remain unknown when a labelled value is unavailable. A first reading or a large score change requires corroboration. Elapsed time starts with the first confirmed HUD reading or uses the controller's start time when that is the only available timestamp. The best length is stored locally. Menu graphics and unresolved player poses produce no gameplay observations.
- Recording is on by default at about 1.3 Hz. Use **Запись JSONL** to opt out or **Подробная** for up to 12 Hz. Both settings persist locally. The status reports observed write frequency, dropped records and write failures. Schema 3 uses `~/Library/Logs/Droslither/telemetry-0.5.jsonl` with one 12 MiB previous file. Earlier logs remain readable at their original paths. Frame, batch and command IDs correlate observations, including separately sampled cursor confirmations. Score readings carry their own timestamp.
- Luminous cores and body foreground use separate masks. Food cores inhibit body bridging, and body occupancy vetoes skin highlights. Recent foreign occupancy can preserve an uncertain threat through a merged own-body component. An edge-supported red rim can contribute probable occupancy immediately. A comparable second observation confirms the exterior. The full calibrated field remains in use.
- The motor interface retains DNa12 and DNp01. The 6 Hz DNp01 difference deadband is an engineered filter. Boost requires measured LPLC2 activity of at least 38 Hz, a directional DNp01 response, and an already decoded turn in agreement. The existing boost amplitude hysteresis and 95 ms low-pass are retained, with a 60 ms coordinated dwell. The common level sent to LC10a is capped at 0.14 of the configured stimulus. Left/right stimuli still discard the detailed spatial pattern, and a symmetric scene has no guaranteed turn direction.

`./setup.sh --check --probe` builds an isolated candidate and runs the local probes without installing or launching the canonical application. `--check --response-probe` exercises controlled neural responses and never arms the mouse. Scheduled OCR, score reliability and avoidance effectiveness still require live-game evaluation.

### Controlled checks for 0.5

The full Metal model was used with the mouse disabled. A turn onset is the first sample with absolute normalized steering of at least 0.16. A dash means the output was absent during the 540 ms observation interval. Timings are simulated milliseconds.

| Stimulus | First turn, 0.4.2 → 0.5 | First boost, 0.4.2 → 0.5 |
| --- | ---: | ---: |
| Symmetric food, 0.30 / 0.30 | 80 → 80 | 200 → — |
| Asymmetric food left | 40 → 40 | — → — |
| Asymmetric food right | 60 → 60 | — → — |
| Frontal threat, 0.65 / 0.65 | 160 → 160 | 140 → 220 |
| Right lateral threat, 0.06 / 0.48 | 80 → 180 | 140 → 240 |
| Strong right approach cue, 0.05 / 0.85 | 60 → 60 | 140 → 480 |
| Food left and threat right | 40 → 40 | 140 → 100 |

At 100 ms in the right lateral test, normalized steering toward the stimulus fell from +0.24 to +0.10. The later turn away from it crossed the threshold at 180 ms. A strong unilateral approach still produced a turn at 60 ms. The controller can still turn during symmetric food stimulation. The experiments used fixed drives and do not establish improved collision rates.

With both visualizations enabled in matched saved-frame replays, the independent loop measured 0.999×, 29.7 Hz and 35.6 ms median frame-to-first-output age on 0.4.2, and 1.004×, 29.7 Hz and 36.1 ms on 0.5. The 0.5 fixtures checked a narrow provisional arc, a separate red snake touching the edge, dense food and adjacent food, thin and striped bodies, merged occupancy and suppression of non-game graphics. Apple Vision decoded the rendered HUD fixture. Live mouse latency and score accuracy for 0.5 remain to be measured.

## 0.5.1 — Metal and sensory fixes

The Metal context is created before event mode is selected. GPU startup and failed command buffers fail closed. The private bridge clears residual phase on release and pause. Model rows, signed weights and topology are unchanged. The local artifact checksums are recorded at first build and checked at subsequent builds. If deliberately regenerating the packed model, keep each cache and its checksum file together.

An engineered hysteresis band releases weak clamps, allowing intrinsic activity. LC10a and T4a engage at 8 Hz and release below 6 Hz. LPLC2 engages at 6 Hz and releases below 4.5 Hz. The two sides are independent. JSONL distinguishes requestedInputHz, sensoryInputHz (applied) and sensoryOutputHz (measured). The threshold is an experimental compromise. Responses can still be asymmetric or delayed. Run ./setup.sh --check --probe --with-response for mixed-background and phase-release cases.

All four motor cells are included in the 3D sample. The display test uses an isolated model. The automatic control gate requires three consecutive direct poses, checks pose age independently from frame age, and rechecks freshness after window queries. Score state is cleared at round start. Position confirmations are logged once per command in confirmedObservation. Earlier release instructions on recording are historical. Use the recording controls and telemetry-0.5.jsonl described in 0.5.0.

Build dependency update for the separately maintained bridge: supply prepare_metal.py (upstream input and generated output paths), plus droslither_release, droslither_batch_ok and droslither_row in addition to reset and last-tick count. Release clears both CPU and Metal phases, batch status checks GPU completion and row lookup returns the selected cell's model index. Only the local educational checkout contains that implementation.
