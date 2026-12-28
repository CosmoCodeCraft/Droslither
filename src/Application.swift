import AppKit
import CryptoKit
import simd
import os

@MainActor
final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private enum Mode: String {
        case loading = "Загрузка"
        case ready = "Готовность"
        case calibration = "Калибровка"
        case countdown = "Обратный отсчёт"
        case running = "Игра"
        case paused = "Пауза"
        case ended = "Партия завершена"
        case stopped = "Остановка"
        case failure = "Ошибка"
    }

    private var mode: Mode = .loading
    private let logger = Logger(subsystem: "local.droslither.app", category: "session")
    private let capture = Capture()
    private let brainView = BrainView()
    private let preview = PreviewView()
    private lazy var visual = VisualPane(brain: brainView, preview: preview)
    private let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1130, height: 820),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                  backing: .buffered, defer: false)
    private let safari = NSPopUpButton()
    private let status = NSTextField(labelWithString: "Загрузка")
    private let help = NSTextField(wrappingLabelWithString: "")
    private let data = NSTextField(labelWithString: "FlyWire FAFB v783")
    private let dashboard = Dashboard()
    private let recordingToggle = NSButton(checkboxWithTitle: "Запись JSONL", target: nil, action: nil)
    private let recordingMode = NSPopUpButton()
    private let recordingStatus = NSTextField(labelWithString: "")
    private let settingsPanel = NSPopover()
    private let modelPanel = NSPopover()
    private let sourceStatus = NSTextField(labelWithString: "Источник · экран")
    private var feed: SafariFeed?
    private var armedPlayer: Int?
    private let settingsDefaults = UserDefaults.standard
    private let ocrQueue = DispatchQueue(label: "local.droslither.hud", qos: .utility)
    private var score = ScoreTracker()
    private var lastOCR = 0.0
    private var scoreBusy = false
    private var lastDashboard = 0.0
    private var tracking = false
    private var manuallyInterrupted = false
    private var screenHint = false
    private var recordingFailure: String?
    private var lastObservationBatch: Int?
    private var perceptionHistory: [PerceptionSample] = []
    private var observationHistory: [DiagnosticLink] = []
    private var latestDiagnostic: DiagnosticLink?
    private var confirmedDiagnostic: DiagnosticLink?
    private var lastLoggedConfirmation: Int?
    private let overlaysToggle = NSButton(checkboxWithTitle: "Разметка", target: nil, action: nil)
    private let previewToggle = NSButton(checkboxWithTitle: "Предпросмотр", target: nil, action: nil)
    private let renderToggle = NSButton(checkboxWithTitle: "3D-визуализация", target: nil, action: nil)
    private let resetToggle = NSButton(checkboxWithTitle: "Сбрасывать мозг между партиями", target: nil, action: nil)
    private let modelQueue = DispatchQueue(label: "local.droslither.model", qos: .userInitiated)
    private let visionQueue = DispatchQueue(label: "local.droslither.vision", qos: .userInteractive)
    private lazy var neuralRunner = NeuralRunner(queue: modelQueue)
    private let previewQueue = DispatchQueue(label: "local.droslither.preview", qos: .utility)
    private var settings: Settings?
    private var brain: Brain?
    private var vision: Vision?
    private var mouse: MouseConnection?
    private var mouseReady = false
    private var mouseListening = false
    private var mouseGeneration = 0
    private var calibrationWindow: CGWindowID?
    private var mouseTested = false
    private var testingPanel: NSPanel?
    private var testDown = false
    private var testUp = false
    private var testPointer = false
    private var mouseCommands = 0
    private var cursorVerified = false
    private var testPhase = 0
    private var candidates: [WindowSnapshot] = []
    private var corner: CGPoint?
    private var target: Target?
    private var calibrated = false
    private var token: UUID?
    private var armed = false
    private var startAt = 0.0
    private var startedParty: Double?
    private var timer: Timer?
    private var busy = false
    private var previewBusy = false
    private var lastGeometryCheck = 0.0
    private var stateID = UUID()
    private var latestObserved: ObservedFrame?
    private var lastSample = 0.0
    private var lastGlow = 0.0
    private var lastHighConfidence = 0.0
    private var validFrames = 0
    private var lastSeenTimestamp = 0.0
    private var allowRestart = false
    private var needsRecalibration = false
    private var previousAim: CGPoint?
    private var previousAimTime: Double?
    private var terminating = false
    private var safetyReceiptURL: URL?
    private var binaryFingerprint: String?
    private var telemetry: Telemetry?
    private var lastTelemetryTime = 0.0
    private var telemetryFrameID: Int?
    private var sessionID = UUID()
    private var detailedTelemetry = false
    private var latestPerception: PerceptionSample?
    private var latestNeural: NeuralSample?
    private var meter = RuntimeMeter()
    private var commandID = 0
    private var recentMotor: [MotorSample] = []
    private var latestMouseConfirmation: MouseConfirmation?
    private var previewCopyMs: Double?
    private var brainDrawMs: Double?
    private var checkingDisplay = false
    private var visibleBrainDemo: Bool { CommandLine.arguments.contains("--visible-brain-demo") }
    private var showDiagnostic: Bool { previewToggle.state == .on }
    private var showBrain: Bool { renderToggle.state == .on }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildUI()
        neuralRunner.onFailure = { [weak self] generation in
            guard let self, self.stateID == generation else { return }
            self.halt(.failure, "Ошибка вычисления Metal. Сбросьте мозг перед запуском.")
        }
        loadSafetyReceipt()
        score.best = settingsDefaults.object(forKey: "bestLength") as? Int
        if recordingToggle.state == .on { openRecording() }
        capture.onError = { [weak self] error in self?.halt(.failure, "Захват остановлен: \(error)") }
        preview.selected = { [weak self] point, frame in self?.sampleHead(point, frame) }
        if !visibleBrainDemo { connectMouse() }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        logger.notice("Application window opened")
        // The capture remains at 30 Hz. Poll twice as often so a worker that
        // finishes just after a timer tick does not idle for another full frame.
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        do {
            let settings = try Settings.load()
            self.settings = settings
            logTelemetry(at: monotonic(), reason: "Конфигурация загружена.", event: "configuration")
            vision = Vision(radius: settings.headSearchRadius, settings: settings.perception ?? PerceptionSettings())
            modelQueue.async { [weak self] in
                let result = Result { try Brain(Bundle.main.resourceURL!, settings: settings) }
                DispatchQueue.main.async { [weak self] in self?.loaded(result) }
            }
        } catch {
            setMode(.failure, error.localizedDescription)
            brainView.setError(error.localizedDescription)
        }
    }

    private func loaded(_ result: Result<Brain, Error>) {
        switch result {
        case .success(let brain):
            self.brain = brain
            brainView.configure(brain.cloud)
            let m = brain.metadata
            data.stringValue = "\(m.release)   •   \(m.neurons.formatted()) нейронов   •   \(m.edges.formatted()) связей   •   \(brain.backend)"
            if CommandLine.arguments.contains("--stopped") {
                setMode(.stopped, "Управление выключено. Для игры выберите окно Safari.")
            } else {
                setMode(.ready, "Откройте отдельное окно Safari. Выберите его для калибровки.")
            }
            if visibleBrainDemo { runVisibleBrainDemo(brain) }
            refreshWindows()
            logger.notice("FlyWire loaded with \(m.neurons) rows")
        case .failure(let error):
            setMode(.failure, error.localizedDescription)
            brainView.setError(error.localizedDescription)
            logger.error("Model initialization failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func runVisibleBrainDemo(_ primary: Brain) {
        // Do not inject diagnostic stimuli into a paused gameplay model.
        checkingDisplay = true
        let generation = stateID
        modelQueue.async { [weak self] in
            let demo = Result { try Brain(Bundle.main.resourceURL!, settings: primary.settings) }
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == self.stateID, !self.terminating else { return }
                do { self.playDemo(try demo.get()) }
                catch { self.checkingDisplay = false; self.help.stringValue = error.localizedDescription }
            }
        }
    }

    private func playDemo(_ brain: Brain) {
        setMode(.paused, "Проверка отображения · управление мышью отключено.")
        checkingDisplay = true
        let generation = stateID
        for sample in 0..<10 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 + Double(sample) * 0.24) { [weak self] in
                guard let self, self.stateID == generation, !self.terminating else { return }
                self.modelQueue.async { [weak self] in
                    let reading = brain.step(Drive(food: SIMD2(1, 0)), fixedSteps: 30)
                    if sample == 9 { brain.pause() }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.stateID == generation, !self.terminating else { return }
                        if sample == 9 { self.checkingDisplay = false }
                        guard let reading else { return }
                        self.brainView.update(reading.glow, elapsed: 0.12)
                        self.brainView.setPhase(sample == 9 ? "Пауза · активность сохранена" : "Проверка активности")
                        self.help.stringValue = String(format: "Проверка 3D · LC10a %.1f/%.1f Гц · %@",
                            reading.sensoryRates[0].x, reading.sensoryRates[0].y, brain.backend)
                    }
                }
            }
        }
    }

    @objc private func testBrainDisplay() {
        guard let brain, !checkingDisplay, mode != .running, mode != .countdown, testingPanel == nil else { return }
        halt(.paused, "Проверка отображения · управление мышью отключено.")
        runVisibleBrainDemo(brain)
    }

    func verifyBrainDisplay() throws {
        buildUI()
        guard let resources = Bundle.main.resourceURL else { throw Failure("Application resources are missing.") }
        let brain = try Brain(resources, settings: Settings.load())
        brainView.configure(brain.cloud)
        brainView.setPhase("Готовность")
        window.center()
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        window.contentView?.layoutSubtreeIfNeeded()

        func displayedPixels() throws -> ([UInt8], Int) {
            let rect = brainView.bounds
            guard rect.width > 100, let bitmap = brainView.bitmapImageRepForCachingDisplay(in: rect)
            else { throw Failure("The application brain panel has no visible backing area.") }
            brainView.cacheDisplay(in: rect, to: bitmap)
            let x0 = bitmap.pixelsWide / 12, x1 = bitmap.pixelsWide * 11 / 12
            let y0 = bitmap.pixelsHigh / 12, y1 = bitmap.pixelsHigh * 11 / 12
            var signature: [UInt8] = []
            var visible = 0
            for y in stride(from: y0, to: y1, by: 3) {
                for x in stride(from: x0, to: x1, by: 3) {
                    let blue = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.blueComponent ?? 0
                    signature.append(UInt8(max(0, min(255, Int(blue * 255)))))
                    if blue > 0.30 { visible += 1 }
                }
            }
            return (signature, visible)
        }

        let ready = try displayedPixels()
        guard ready.1 > 100 else { throw Failure("Brain geometry is missing from the ready application panel.") }
        let stimulus = Drive(food: SIMD2(1, 0))
        var reading: BrainReading?
        for _ in 0..<12 { reading = brain.step(stimulus, fixedSteps: 30) }
        guard let reading else { throw Failure("No genuine neural activity available for the display smoke test.") }
        brainView.update(reading.glow, elapsed: 0.03)
        let active = try displayedPixels()
        brain.pause()
        brainView.setPhase("Пауза")
        let paused = try displayedPixels()
        let changed = zip(ready.0, active.0).filter { abs(Int($0.0) - Int($0.1)) >= 15 }.count
        guard changed > 24, paused.1 > 100 else { throw Failure("Live highlighting or paused anatomy is missing.") }
        print("Application panel OK: \(ready.1) visible anatomy samples, \(changed) samples changed with simulated activity, \(paused.1) visible on pause.")
    }

    func verifyControlLayout() throws {
        buildUI()
        window.setContentSize(CGSize(width: 850, height: 690))
        previewToggle.state = .on
        togglePreview()
        guard let content = window.contentView else { throw Failure("Интерфейс не создан.") }
        content.layoutSubtreeIfNeeded()
        func children(_ parent: NSView) -> [NSView] {
            parent.subviews + parent.subviews.flatMap(children)
        }
        let labels = Set(["Ввод и экран…", "Модель…", "Начать", "Стоп автоуправления", "Запись JSONL"])
        let controls = children(content).compactMap { $0 as? NSButton }.filter { labels.contains($0.title) }
        let visible = controls.allSatisfy { button in
            let bounds = button.convert(button.bounds, to: content)
            return !button.isHidden && bounds.width > 30 && bounds.height > 10 && content.bounds.contains(bounds)
        }
        guard controls.count == labels.count, visible else {
            throw Failure("Обязательные элементы не помещаются при включённом предпросмотре.")
        }
        print("AppKit layout OK: gameplay, settings and recording visible at minimum-size preview.")
    }

    private func buildUI() {
        window.title = "Droslither"
        window.minSize = CGSize(width: 850, height: 710)
        window.delegate = self
        window.isReleasedWhenClosed = false
        let mainMenu = NSMenu()
        let applicationItem = NSMenuItem()
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: "Завершить Droslither", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        mainMenu.addItem(applicationItem)
        let sessionItem = NSMenuItem()
        let sessionMenu = NSMenu(title: "Сеанс")
        for (title, selector, hotkey) in [
            ("Обновить окна Safari", #selector(refreshWindows), ""),
            ("Калибровать", #selector(calibrate), "k"),
            ("Проверка мыши", #selector(testMouse), "t"),
            ("Проверка 3D", #selector(testBrainDisplay), "b"),
            ("Разрешения macOS", #selector(permission), ""),
            ("Начать", #selector(begin), ""),
            ("Пауза автоуправления", #selector(pause), ""),
            ("Возобновить автоуправление", #selector(resume), ""),
            ("Стоп автоуправления", #selector(stop), "")
        ] {
            let item = sessionMenu.addItem(withTitle: title, action: selector, keyEquivalent: hotkey)
            item.target = self
            item.keyEquivalentModifierMask = [.command, .shift]
        }
        sessionItem.title = "Сеанс"
        sessionItem.submenu = sessionMenu
        mainMenu.addItem(sessionItem)
        NSApp.mainMenu = mainMenu
        window.appearance = NSAppearance(named: .darkAqua)

        func button(_ title: String, _ action: Selector) -> NSButton {
            let item = NSButton(title: title, target: self, action: action)
            item.bezelStyle = .rounded
            return item
        }
        func panel(_ popover: NSPopover, _ views: [NSView], width: CGFloat) {
            let stack = Dashboard.column(views, spacing: 8)
            stack.edgeInsets = NSEdgeInsets(top: 13, left: 13, bottom: 13, right: 13)
            let controller = NSViewController()
            controller.view = stack
            stack.widthAnchor.constraint(equalToConstant: width).isActive = true
            popover.contentViewController = controller
            popover.contentSize = CGSize(width: width, height: max(96, stack.fittingSize.height))
            popover.behavior = .transient
        }
        safari.widthAnchor.constraint(equalToConstant: 280).isActive = true
        safari.target = self
        safari.action = #selector(selectWindow)
        safari.addItem(withTitle: "Окно Safari")
        let start = button("Начать", #selector(begin))
        start.bezelColor = .systemTeal
        let actions = Dashboard.row([start, button("Пауза", #selector(pause)),
            button("Возобновить", #selector(resume)), button("Стоп автоуправления", #selector(stop)),
            NSView(), button("Ввод и экран…", #selector(openInputSettings)), button("Модель…", #selector(openModelSettings))])
        previewToggle.target = self; previewToggle.action = #selector(togglePreview)
        renderToggle.target = self; renderToggle.action = #selector(toggleRender); renderToggle.state = .on
        overlaysToggle.target = self; overlaysToggle.action = #selector(toggleOverlays); overlaysToggle.state = .on
        resetToggle.state = settingsDefaults.object(forKey: "resetBetweenGames") as? Bool == false ? .off : .on
        resetToggle.target = self; resetToggle.action = #selector(changeModelPreference)
        panel(settingsPanel, [safari, Dashboard.row([button("Обновить", #selector(refreshWindows)),
            button("Калибровать", #selector(calibrate))]),
            Dashboard.row([button("Разрешения macOS", #selector(permission)), button("Проверка мыши", #selector(testMouse))]),
            Dashboard.row([previewToggle, overlaysToggle]),
            sourceStatus, Dashboard.row([button("Код Safari", #selector(pairSafari)),
                                         button("Только экран", #selector(useScreen))])], width: 330)
        func note(_ value: String) -> NSTextField {
            let text = NSTextField(wrappingLabelWithString: value)
            text.preferredMaxLayoutWidth = 297
            text.font = .systemFont(ofSize: 11)
            text.textColor = .secondaryLabelColor
            return text
        }
        panel(modelPanel, [renderToggle, resetToggle, note("Автосброс применяется при начале следующей партии. Пауза сохраняет состояние."),
            button("Сбросить модель сейчас", #selector(reset)),
            note("Немедленный сброс очищает активность в остановленной модели. Калибровка игры сохраняется."),
            note("Яркость точек соответствует частоте импульсов. Шкала фиксирована до 500 Гц."),
            button("Проверка 3D без управления", #selector(testBrainDisplay))], width: 330)
        recordingToggle.target = self; recordingToggle.action = #selector(toggleTelemetry)
        recordingToggle.state = settingsDefaults.object(forKey: "recordingEnabled") as? Bool == false ? .off : .on
        recordingMode.addItems(withTitles: ["Обычная · 1,3 Гц", "Подробная · до 12 Гц"])
        recordingMode.selectItem(at: settingsDefaults.bool(forKey: "detailedRecording") ? 1 : 0)
        recordingMode.target = self; recordingMode.action = #selector(toggleDetailedTelemetry)
        detailedTelemetry = recordingMode.indexOfSelectedItem == 1
        recordingStatus.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        recordingStatus.lineBreakMode = .byTruncatingTail
        recordingStatus.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let recording = Dashboard.row([recordingToggle, recordingMode, button("Открыть журнал", #selector(openLog)), recordingStatus])
        data.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        data.textColor = .secondaryLabelColor
        help.font = .systemFont(ofSize: 12)
        help.textColor = .secondaryLabelColor
        help.maximumNumberOfLines = 2
        help.heightAnchor.constraint(equalToConstant: 33).isActive = true
        let keys = NSTextField(labelWithString: "Ctrl+Option  P Пауза   R Возобновить   S Стоп   Q Выход   1 / 2 Углы   3 Образец головы")
        keys.textColor = .secondaryLabelColor
        keys.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        preview.isHidden = true
        visual.setContentHuggingPriority(.defaultLow, for: .vertical)
        visual.heightAnchor.constraint(greaterThanOrEqualToConstant: 155).withPriority(.defaultHigh)
        let strips = [dashboard.metricStrip(), dashboard.stateStrip(), visual, dashboard.rateTables(),
                      help, actions, recording]
        let stack = Dashboard.column([data] + strips + [keys], spacing: 9)
        stack.edgeInsets = NSEdgeInsets(top: 13, left: 16, bottom: 13, right: 16)
        let content = NSView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        window.contentView = content
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                                     stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
                                     stack.topAnchor.constraint(equalTo: content.topAnchor),
                                     stack.bottomAnchor.constraint(equalTo: content.bottomAnchor)] +
                                    strips.map { $0.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -32) })
        refreshDashboard(at: monotonic())
    }

    @objc private func openInputSettings(_ sender: NSButton) {
        settingsPanel.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    private func disconnectFeed() {
        feed?.stop()
        feed = nil
        armedPlayer = nil
        sourceStatus.stringValue = "Источник · экран"
        window.title = "Droslither"
        if let vision { visionQueue.async { vision.reset() } }
    }

    @objc private func useScreen() {
        guard feed != nil else { return }
        halt(.paused, "Выбран экран. Для управления подтвердите запуск.")
        disconnectFeed()
    }

    @objc private func pairSafari() {
        guard target != nil, calibrated, testingPanel == nil, !checkingDisplay else {
            help.stringValue = "Сначала откалибруйте поле Safari и отметьте голову змеи."
            return
        }
        halt(.paused, "Подготовка подключения Safari…")
        disconnectFeed()
        let channel = SafariFeed()
        feed = channel
        window.title = "Droslither · Safari"
        do {
            try channel.start { [weak self, weak channel] script in
                guard let self, let channel, self.feed === channel else { return }
                guard let script else {
                    self.halt(.failure, "Не удалось подключить Safari. Выберите «Только экран».")
                    return
                }
                let board = NSPasteboard.general
                board.prepareForNewContents(with: .currentHostOnly)
                board.setString(script, forType: .string)
                self.help.stringValue = "Код скопирован. Вставьте его в консоль вкладки игры в Safari и нажмите Enter."
            }
        } catch {
            halt(.failure, "Локальный порт недоступен. Выберите «Только экран».")
        }
    }

    @objc private func openModelSettings(_ sender: NSButton) {
        modelPanel.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    @objc private func changeModelPreference() {
        settingsDefaults.set(resetToggle.state == .on, forKey: "resetBetweenGames")
        logTelemetry(at: monotonic(), reason: "Изменён автосброс модели.", event: "configuration")
    }

    private func setMode(_ new: Mode, _ reason: String) {
        let changed = mode != new || help.stringValue != reason
        mode = new
        status.stringValue = new.rawValue
        brainView.setPhase(new.rawValue)
        help.stringValue = reason
        status.textColor = new == .running ? .systemMint : new == .failure ? .systemOrange : .labelColor
        if changed { logTelemetry(at: monotonic(), reason: reason) }
    }

    private func connectMouse() {
        mouseReady = false
        mouseListening = false
        mouseGeneration += 1
        let generation = mouseGeneration
        mouse?.close()
        mouse = nil
        do { mouse = try MouseConnection { [weak self] notice in
            guard let self, generation == self.mouseGeneration else { return }
            self.mouseNotice(notice)
        } }
        catch { logger.error("Mouse helper unavailable: \(error.localizedDescription, privacy: .public)") }
    }

    private func mouseNotice(_ notice: MouseNotice) {
        if terminating { return }
        switch notice.kind {
        case "ready", "permission":
            mouseReady = notice.listening && notice.posting
            mouseListening = notice.listening
            logger.notice("Mouse helper permissions keyboard=\(notice.listening) post=\(notice.posting)")
            if !mouseReady && mode != .loading {
                help.stringValue = "Проверьте разрешения Droslither для мыши и горячих клавиш."
            }
        case "disconnect":
            mouseReady = false
            if mode == .running || mode == .countdown { halt(.failure, "Контроллер мыши отключился.") }
        case "armed":
            guard notice.token == token, token != nil else { return }
            armed = true
            mouseCommands = 0
            cursorVerified = false
            if testingPanel != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { [weak self] in self?.sendMouseTest() }
            }
        case "command":
            if testingPanel != nil { testPointer = testPointer || notice.cursorVerified }
            if mode == .running, token != nil, notice.token == token {
                mouseCommands = notice.commands
                if let commandID = notice.commandID, let postedAt = notice.postedAt,
                   let motor = recentMotor.last(where: { $0.commandID == commandID }) {
                    latestMouseConfirmation = MouseConfirmation(motor: motor, postedAt: postedAt,
                        confirmedAt: notice.time, frameToPostMs: (postedAt - motor.frameTime) * 1000,
                        frameToCursorConfirmationMs: (notice.time - motor.frameTime) * 1000)
                    if var trace = observationHistory.last(where: { $0.motor?.commandID == commandID }) {
                        trace.confirmation = latestMouseConfirmation
                        confirmedDiagnostic = trace
                    }
                }
                if notice.cursorVerified && !cursorVerified {
                    help.stringValue = "Курсор подтверждён · Ctrl+Option+S — аварийная остановка"
                }
                cursorVerified = cursorVerified || notice.cursorVerified
            }
        case "paused":
            if testingPanel != nil {
                finishMouseTest(notice.detail)
            } else if mode == .running || mode == .countdown {
                manuallyInterrupted = notice.detail.localizedCaseInsensitiveContains("ручн")
                halt(.paused, notice.detail)
            }
        case "pause":
            if testingPanel == nil { pause() }
        case "stop":
            if testingPanel == nil, !mouseTested, testPhase == 1, testDown, testUp {
                mouseTested = true
                storeSafetyReceipt()
                setMode(.ready, "Аварийная горячая клавиша и отпускание мыши проверены.")
                logger.notice("Safety gate verified for this build")
            } else if testingPanel == nil { stop() }
        case "resume": if testingPanel == nil { resume() }
        case "quit": quit()
        case "corner1": if mode == .calibration, let point = notice.point { setCorner(point, first: true) }
        case "corner2": if mode == .calibration, let point = notice.point { setCorner(point, first: false) }
        case "head":
            if let point = notice.point, let target, target.active(at: point), let frame = capture.frame() {
                sampleHead(CGPoint(x: (point.x - target.crop.minX) / target.crop.width,
                                   y: (point.y - target.crop.minY) / target.crop.height), frame)
            }
        default: break
        }
    }

    @objc private func refreshWindows() {
        let previous = candidates.indices.contains(safari.indexOfSelectedItem) ? candidates[safari.indexOfSelectedItem].id : nil
        let safariPIDs = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari")
            .map(\.processIdentifier))
        let visible = WindowSnapshot.list().filter { safariPIDs.contains($0.pid) }
        let currentIDs = Set(visible.map(\.id))
        let all = visible + WindowSnapshot.list(visibleOnly: false).filter {
            safariPIDs.contains($0.pid) && !currentIDs.contains($0.id)
        }
        candidates = all.filter { $0.usableWindow && $0.bounds.width >= 250 && $0.bounds.height >= 200 }
        safari.removeAllItems()
        if candidates.isEmpty {
            safari.addItem(withTitle: "Окно Safari не найдено")
        } else {
            for item in candidates {
                safari.addItem(withTitle: item.title.isEmpty ? "Safari · окно \(item.id)" : String(item.title.prefix(55)))
            }
            if let index = candidates.firstIndex(where: { $0.id == previous }) { safari.selectItem(at: index) }
        }
    }

    @objc private func selectWindow() {
        if let target, candidates.indices.contains(safari.indexOfSelectedItem),
           candidates[safari.indexOfSelectedItem].id == target.id { return }
        clearCalibration("Выбрано другое окно. Повторите калибровку.")
    }

    @objc private func permission() {
        let screen = CGPreflightScreenCaptureAccess()
        let input = CGPreflightListenEventAccess()
        let mouse = CGPreflightPostEventAccess()
        logger.notice("Application permissions screen=\(screen) input=\(input) post=\(mouse)")
        if screen && input && mouse {
            connectMouse()
            help.stringValue = "Три разрешения включены. Контроллер мыши перезапущен."
            return
        }
        if !screen { _ = CGRequestScreenCaptureAccess() }
        else if !mouse { _ = CGRequestPostEventAccess() }
        else if !input { _ = CGRequestListenEventAccess() }
        let alert = NSAlert()
        alert.messageText = "Разрешения Droslither"
        let yes = "включено", no = "требуется"
        alert.informativeText = """
        Запись экрана — \(screen ? yes : no)
        Универсальный доступ — \(mouse ? yes : no)
        Мониторинг ввода — \(input ? yes : no)

        Включите Droslither в нужном разделе. Если включена запись для прошлой сборки, добавьте текущее приложение заново, затем откройте его снова.
        """
        alert.addButton(withTitle: "Открыть настройки")
        alert.addButton(withTitle: "Закрыть")
        alert.beginSheetModal(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            let pane = !screen ? "Privacy_ScreenCapture" : !mouse ? "Privacy_Accessibility" : "Privacy_ListenEvent"
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    @objc private func calibrate() {
        guard brain != nil else { return }
        guard CGPreflightScreenCaptureAccess() else { permission(); return }
        guard mouseListening else { permission(); return }
        refreshWindows()
        guard candidates.indices.contains(safari.indexOfSelectedItem) else {
            setMode(.ready, "Откройте игру в отдельном видимом окне Safari и нажмите «Обновить»."); return
        }
        let selection = candidates[safari.indexOfSelectedItem].id
        clearCalibration("В Safari наведите курсор внутрь верхнего левого угла игры и нажмите Ctrl+Option+1. Для нижнего правого угла нажмите Ctrl+Option+2.")
        calibrationWindow = selection
        setMode(.calibration, help.stringValue)
    }

    private func clearCalibration(_ message: String) {
        disconnectFeed()
        halt(.ready, message)
        capture.stop()
        score.clear()
        tracking = false
        screenHint = false
        manuallyInterrupted = false
        latestPerception = nil
        perceptionHistory.removeAll()
        target = nil
        needsRecalibration = false
        corner = nil
        calibrationWindow = nil
        calibrated = false
        preview.image = nil
        preview.renderedFrame = nil
        preview.reading = nil
        preview.needsDisplay = true
        latestObserved = nil
        if let vision { visionQueue.async { vision.reset(keepCalibration: false) } }
    }

    private func setCorner(_ point: CGPoint, first: Bool) {
        guard let calibrationWindow, let selected = candidates.first(where: { $0.id == calibrationWindow }),
              let settings else { return }
        guard WindowSnapshot.foregroundPID() == selected.pid,
              let active = WindowSnapshot.list().first(where: { $0.pid == selected.pid && $0.usableWindow }),
              active.id == selected.id, active.bounds.contains(point) else {
            help.stringValue = "Укажите угол внутри выбранного активного окна Safari."
            return
        }
        if first {
            corner = point
            help.stringValue = "Верхний угол принят. Наведите курсор в нижний правый угол игры и нажмите Ctrl+Option+2."
            return
        }
        guard let corner else { return }
        let crop = CGRect(x: corner.x, y: corner.y, width: point.x - corner.x, height: point.y - corner.y)
        guard crop.width > 0, crop.height > 0, crop.width / crop.height >= 0.45,
              let target = Target.make(window: active, crop: crop, inset: settings.mouseInset),
              target.active() else {
            help.stringValue = "Область должна целиком находиться внутри игры на одном мониторе."
            return
        }
        self.target = target
        preview.inset = CGPoint(x: target.inset / crop.width, y: target.inset / crop.height)
        previewToggle.state = .on
        togglePreview()
        help.stringValue = "Начните партию вручную. Наведите курсор на цвет головы рядом с глазами и нажмите Ctrl+Option+3. Можно также щёлкнуть в предпросмотре."
        Task {
            do { try await capture.start(target) }
            catch is CancellationError {}
            catch { halt(.failure, error.localizedDescription) }
        }
    }

    private func sampleHead(_ point: CGPoint, _ frame: CapturedFrame) {
        guard mode != .running, mode != .countdown, let vision, target != nil,
              monotonic() - frame.time <= 1.0 else { return }
        let calibrationState = stateID
        visionQueue.async { [weak self] in
            vision.calibrate(image: frame.pixels, at: point)
            let sampled = vision.calibrated
            DispatchQueue.main.async { [weak self] in
                guard let self, self.stateID == calibrationState else { return }
                self.calibrated = sampled
                self.validFrames = 0
                self.setMode(.ready, sampled
                    ? "Образец принят. Убедитесь, что бирюзовое кольцо отмечает голову, затем нажмите «Начать»."
                    : "Выберите цветной участок головы в предпросмотре.")
            }
        }
    }

    @objc private func displayChanged() {
        guard let target else { return }
        if CGDisplayIsActive(target.display) == 0 || CGDisplayBounds(target.display) != target.displayBounds
            || Target.pixels(target.display) != target.displayPixels {
            clearCalibration("Параметры экрана изменились. Повторите калибровку.")
        }
    }

    @objc private func togglePreview() {
        preview.isHidden = !showDiagnostic
        if !showDiagnostic { previewCopyMs = nil }
        visual.needsLayout = true
    }
    @objc private func toggleRender() {
        brainView.setEnabled(showBrain)
        if !showBrain { brainDrawMs = nil }
    }

    @objc private func toggleTelemetry() {
        let enabled = recordingToggle.state == .on
        settingsDefaults.set(enabled, forKey: "recordingEnabled")
        if enabled {
            openRecording()
        } else {
            logTelemetry(at: monotonic(), reason: "Запись выключена.", event: "recording")
            telemetry?.finish()
            telemetry = nil
            recordingFailure = nil
        }
    }

    private func openRecording() {
        guard telemetry == nil else { return }
        do {
            telemetry = try Telemetry()
            recordingFailure = nil
            logTelemetry(at: monotonic(), reason: "Запись включена.", event: "recording")
        } catch { recordingFailure = error.localizedDescription }
    }

    @objc private func toggleDetailedTelemetry() {
        detailedTelemetry = recordingMode.indexOfSelectedItem == 1
        settingsDefaults.set(detailedTelemetry, forKey: "detailedRecording")
        logTelemetry(at: monotonic(), reason: "Частота записи изменена.", event: "configuration")
    }

    @objc private func openLog() {
        if FileManager.default.fileExists(atPath: Telemetry.url.path) {
            if let editor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
                NSWorkspace.shared.open([Telemetry.url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
            } else {
                NSWorkspace.shared.activateFileViewerSelecting([Telemetry.url])
            }
        } else {
            help.stringValue = "Файл появится после включения записи."
        }
    }

    private func gameScreen(at now: Double) -> GameScreen {
        if score.screen == .ended && (mode == .ended || now - score.lastRead < 2) { return .ended }
        if screenHint || (score.screen == .menu && now - score.lastRead < 2) { return .menu }
        if manuallyInterrupted { return .interrupted }
        if tracking, now - lastHighConfidence < 0.25 { return .active }
        return target != nil && (startedParty != nil || score.screen == .active) ? .tracking : .unknown
    }

    private func scoreSnapshot(at now: Double) -> ScoreSample {
        score.snapshot(at: now, screen: gameScreen(at: now), fallbackStart: startedParty)
    }

    private func scheduleHUD(at now: Double) {
        guard !scoreBusy, target != nil, now - lastOCR >= 0.68, let frame = capture.frame(), now - frame.time < 0.25 else { return }
        scoreBusy = true
        lastOCR = now
        let center = !tracking || screenHint || mode == .ended || score.screen == .menu || now - score.lastRead > 1.5
        let round = sessionID
        let targetID = target?.id
        let crop = target?.crop
        Task { [weak self] in
            guard let self else { return }
            let (hud, menu) = await self.capture.hudImages(center: center)
            self.ocrQueue.async {
                let reading = HUDRecognition.interpret(score: HUDRecognition.readText(hud), center: HUDRecognition.readText(menu))
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.scoreBusy = false
                    guard !self.terminating, self.sessionID == round, self.target?.id == targetID, self.target?.crop == crop,
                          monotonic() - now < 1.8 else { return }
                    let best = self.score.best
                    let changed = self.score.ingest(reading, at: now)
                    if self.score.best != best { self.settingsDefaults.set(self.score.best, forKey: "bestLength") }
                    if changed, self.score.screen == .ended {
                        self.halt(.ended, "Игра окончена. Начните новую партию в Safari и подтвердите запуск.")
                    } else if changed, self.score.screen == .menu, [.running, .countdown].contains(self.mode) {
                        self.halt(.paused, "Открыто меню игры. Для запуска вернитесь в игру.")
                    }
                }
            }
        }
    }

    private func refreshDashboard(at now: Double) {
        if let feed {
            let state = feed.read()
            sourceStatus.stringValue = "Safari · " + state.status
            let status = state.world == nil ? state.status : (tracking ? "Подключено" : "Проверьте поле и голову")
            let title = "Droslither · Safari · " + status
            if window.title != title { window.title = title }
        }
        let score = scoreSnapshot(at: now)
        let runtime = meter.rates
        let latency = latestMouseConfirmation.flatMap { now - $0.confirmedAt < 1.5 ? $0.frameToCursorConfirmationMs : nil }
        let seconds = score.durationSeconds.map { Int(max(0, $0)) }
        let duration = seconds.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }
        let gain = score.gain.map { String(format: "%+d", $0) }
        let health = telemetry?.status()
        let failure = health?.failure ?? recordingFailure
        let recordingActive = telemetry != nil && failure == nil
        let frequency = health?.rate.map { String(format: "%.1f Гц", $0) } ?? "ожидание"
        let dropped = health?.dropped ?? 0
        let recordingDetail = failure ?? (recordingActive
            ? "Запись · " + frequency + (dropped > 0 ? " · пропущено \(dropped)" : "")
            : "Запись выключена")
        if recordingStatus.stringValue != recordingDetail { recordingStatus.stringValue = recordingDetail }
        recordingStatus.textColor = failure == nil ? .secondaryLabelColor : .systemOrange
        recordingStatus.toolTip = failure
        let neuralLive = mode == .running && (latestNeural.map { now - $0.time < 0.25 } ?? false)
        let model = checkingDisplay ? "Проверка 3D" : mode == .loading ? "Загрузка" : neuralLive ? "Вычисляется"
            : latestNeural != nil ? "Пауза · снимок" : "Ожидание"
        let automatic = armed && mode == .running ? "Активно" : mode == .countdown ? status.stringValue
            : mode == .paused ? "Пауза · выключено" : "Выключено"
        let motor = latestDiagnostic?.motor
        dashboard.show(metrics: [score.length?.formatted(), gain, score.best?.formatted(), duration,
            neuralLive ? runtime?.simulationRealtime.map { String(format: "%.2f", $0) } : nil,
            runtime.map { String(format: "%.1f", $0.perceptionHz) },
            latency.map { String(format: "%.0f", $0) }].map { $0 ?? "—" },
            states: [score.screen.rawValue, automatic, model, failure != nil ? "Ошибка" : recordingActive ? "Включена" : "Выключена"],
            neural: latestNeural, outputValues: [
                latestNeural.map { String(format: "%+.2f", $0.steering) } ?? "—",
                armed && mode == .running ? (motor.map { $0.boost ? "Вкл." : "Выкл." } ?? "—") : "Выкл.",
                latestNeural?.spikesInLastTick.formatted() ?? "—", score.rank?.formatted() ?? "—",
                score.finalLength?.formatted() ?? "—"], live: neuralLive)
    }

    private func logTelemetry(at now: Double, reason: String? = nil, event: String? = nil) {
        guard let telemetry else { return }
        let diagnostic = latestDiagnostic.flatMap { trace in
            mode == .running && now - trace.neural.time < 0.25 ? trace : nil
        }
        let percept = diagnostic == nil
            ? latestPerception.flatMap { now - $0.frameTime < 0.25 ? $0 : nil } : diagnostic?.perception
        if reason == nil {
            guard now - lastTelemetryTime >= (detailedTelemetry ? 1.0 / 12 : 0.75),
                  diagnostic?.neural.batchID != lastObservationBatch || percept?.frameID != telemetryFrameID,
                  diagnostic != nil || percept != nil else { return }
        }
        lastTelemetryTime = now
        telemetryFrameID = percept?.frameID
        lastObservationBatch = diagnostic?.neural.batchID
        let confirmed = confirmedDiagnostic.flatMap { trace in
            trace.confirmation.map { mode == .running && now - $0.confirmedAt < 0.5 } == true ? trace : nil
        }
        let newConfirmation = confirmed.flatMap { $0.motor?.commandID != lastLoggedConfirmation ? $0 : nil }
        if let id = newConfirmation?.motor?.commandID { lastLoggedConfirmation = id }
        telemetry.write(TelemetryRecord(unixTime: Date().timeIntervalSince1970, uptime: now, sessionID: sessionID,
            state: mode.rawValue, transitionReason: reason, mouseArmed: armed,
            perceptionLive: percept != nil, neuralLive: diagnostic != nil, perception: percept,
            neural: diagnostic?.neural, runtime: meter.rates, motor: diagnostic?.motor,
            mouseConfirmation: confirmed.flatMap { $0.motor?.commandID == diagnostic?.motor?.commandID ? $0.confirmation : nil },
            previewCopyMs: previewCopyMs, brainDrawMs: brainDrawMs, score: scoreSnapshot(at: now),
            configuration: reason != nil ? settings : nil, confirmedObservation: newConfirmation, event: event,
            automaticModelReset: resetToggle.state == .on, accelerationAllowed: false))
    }

    @objc private func toggleOverlays() {
        preview.showsOverlays = overlaysToggle.state == .on
        preview.needsDisplay = true
    }

    @objc private func begin() { requestPlay(newParty: true) }
    @objc private func resume() { requestPlay(newParty: mode == .ended || allowRestart || startedParty == nil) }
    @objc private func pause() { halt(.paused, "Мышь освобождена. Ctrl+Option+R возобновляет управление.") }
    @objc private func stop() {
        halt(.stopped, "Автономное управление остановлено.")
        allowRestart = true
        startedParty = nil
    }
    @objc private func reset() {
        guard mode != .running, mode != .countdown, !checkingDisplay, testingPanel == nil else { return }
        resetBrain(event: "manual_reset")
        modelPanel.close()
    }

    private func resetBrain(event: String) {
        guard let brain, let vision else { return }
        brainView.resetActivity()
        lastGlow = 0
        latestNeural = nil
        latestDiagnostic = nil
        logTelemetry(at: monotonic(), reason: "Нейронное состояние сброшено.", event: event)
        modelQueue.async { brain.reset() }
        visionQueue.async { vision.reset() }
    }

    private func requestPlay(newParty: Bool) {
        guard ![.running, .countdown, .loading].contains(mode), !checkingDisplay, testingPanel == nil, brain != nil else { return }
        guard mouseReady else {
            logger.notice("Play request blocked: missing mouse permission")
            permission(); return
        }
        guard mouseTested else {
            help.stringValue = "Перед первым запуском пройдите «Проверку мыши»."
            logger.notice("Play request blocked: safety test pending")
            return
        }
        guard target != nil, calibrated, !needsRecalibration else {
            help.stringValue = "Откалибруйте область игры и отметьте голову змеи в предпросмотре."
            logger.notice("Play request blocked: calibration incomplete")
            return
        }
        if let feed, feed.read().world == nil {
            help.stringValue = "Нет свежих данных Safari. Подключите вкладку или выберите «Только экран»."
            return
        }
        if newParty {
            startedParty = nil
            sessionID = UUID()
            score.clear()
            screenHint = false
            if resetToggle.state == .on { resetBrain(event: "automatic_reset") }
            latestNeural = nil
        }
        allowRestart = false
        validFrames = 0
        armedPlayer = feed?.read().world?.value.player
        manuallyInterrupted = false
        startAt = monotonic() + 4.0
        stateID = UUID()
        setMode(.countdown, "Переключитесь в выбранное окно Safari и оставьте игру на переднем плане.")
    }

    private func halt(_ state: Mode, _ reason: String) {
        stateID = UUID()
        checkingDisplay = false
        latestObserved = nil
        armed = false
        armedPlayer = nil
        token = nil
        previousAim = nil
        previousAimTime = nil
        cursorVerified = false
        mouseCommands = 0
        mouse?.send(MousePacket(kind: "pause"))
        if let brain { neuralRunner.stop(brain) }
        setMode(state, reason)
        if state == .ended { allowRestart = true }
        logger.notice("Session: \(state.rawValue, privacy: .public). \(reason, privacy: .public)")
    }

    private func tick() {
        if terminating || testingPanel != nil { return }
        let now = monotonic()
        meter.sample(now: now, captured: capture.receivedCount(), running: mode == .running)
        scheduleHUD(at: now)
        if now - lastDashboard >= 0.125 {
            lastDashboard = now
            refreshDashboard(at: now)
        }
        logTelemetry(at: now)
        let channel = feed?.read()
        if let channel, mode == .running || mode == .countdown {
            guard let snapshot = channel.world else {
                halt(channel.dead ? .ended : .paused, "Safari · " + channel.status + ". Подтвердите запуск вручную.")
                return
            }
            if let armedPlayer, armedPlayer != snapshot.value.player {
                halt(.ended, "В Safari сменилась партия. Подтвердите запуск.")
                return
            }
        }
        if mode == .countdown {
            let remaining = Int(ceil(startAt - now))
            if remaining > 0 {
                status.stringValue = "Старт через \(remaining) с"
            } else {
                guard let target, let brain else { halt(.paused, "Старт отменён. Область захвата отсутствует."); return }
                if let problem = target.inactiveReason() {
                    halt(.paused, "Старт отменён. " + problem)
                    return
                }
                let age = now - lastHighConfidence
                guard validFrames >= 3, age < 0.10, latestObserved?.scene.tracked == false else {
                    logger.notice("Start vision gate, frames=\(self.validFrames), age=\(age)")
                    halt(.paused, "Старт отменён. Нужны три свежих кадра с уверенно распознанной головой.")
                    return
                }
                let key = UUID()
                armedPlayer = channel?.world?.value.player
                token = key
                armed = false
                recentMotor.removeAll(keepingCapacity: true)
                latestMouseConfirmation = nil
                latestDiagnostic = nil
                confirmedDiagnostic = nil
                observationHistory.removeAll(keepingCapacity: true)
                meter.restart(now: now, captured: capture.receivedCount())
                mouse?.send(MousePacket(kind: "arm", token: key, target: target))
                startedParty = startedParty ?? now
                setMode(.running, "Ожидаю подтверждение курсора · Ctrl+Option+S — аварийная остановка")
                neuralRunner.publish(latestObserved, render: showBrain)
                neuralRunner.start(brain, generation: stateID) { [weak self] in self?.applyNeural($0) }
            }
        }
        if mode == .running {
            if now - lastGeometryCheck >= 1.0 / 30, let current = target {
                lastGeometryCheck = now
                if let actual = WindowSnapshot.list().first(where: { $0.id == current.id }),
                   actual.bounds != current.window {
                    needsRecalibration = true
                    capture.stop()
                    halt(.paused, "Окно переместилось или изменило размер. Повторите калибровку области.")
                    return
                }
            }
            if now - lastHighConfidence > 0.25 {
                halt(.paused, "Потерян кадр или голова змеи. Проверьте предпросмотр."); return
            }
        }
        if let channel, channel.world == nil {
            if preview.image != nil { preview.needsDisplay = true }
            tracking = false
            validFrames = 0
            latestObserved = nil
            preview.reading = nil
            preview.image = nil
            return
        }
        guard !busy, target != nil, brain != nil, let vision, let frame = capture.frame(),
              frame.time != lastSample, now - frame.time < 0.16,
              mode == .running || mode == .countdown || mode == .paused || showDiagnostic else { return }
        lastSample = frame.time
        busy = true
        let generation = stateID
        let knownMenu = (score.screen == .ended || score.screen == .menu) && now - score.lastRead < 2
        let previewEnabled = showDiagnostic && !previewBusy && now - lastSeenTimestamp >= 1.0 / 15
        if previewEnabled {
            lastSeenTimestamp = now
            previewBusy = true
        }
        visionQueue.async { [weak self] in
            let start = monotonic()
            let span = runtimeSignposts.beginInterval("Vision")
            let result = vision.analyze(frame.pixels, time: frame.time, menu: knownMenu, direct: channel?.world)
            runtimeSignposts.endInterval("Vision", span)
            let ready = monotonic()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                if self.stateID == generation {
                    self.refreshPerception(frame, result, visionStart: start, visionReady: ready)
                }
                if previewEnabled {
                    self.queuePreview(frame, result, generation)
                }
            }
        }
    }

    private func queuePreview(_ frame: CapturedFrame, _ scene: VisionReading?, _ generation: UUID) {
        previewQueue.async { [weak self] in
            let start = monotonic()
            let span = runtimeSignposts.beginInterval("Preview copy")
            let image = frame.previewImage()
            runtimeSignposts.endInterval("Preview copy", span)
            let elapsed = (monotonic() - start) * 1000
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.previewBusy = false
                guard self.stateID == generation, self.showDiagnostic, let image, let scene else { return }
                self.preview.image = image
                self.previewCopyMs = elapsed
                self.preview.renderedFrame = frame
                self.preview.reading = scene
                self.preview.aim = self.lastPreviewAim.flatMap { $0.frameID == frame.id ? $0.point : nil }
                self.preview.needsDisplay = true
            }
        }
    }

    private var lastPreviewAim: (frameID: Int, point: CGPoint)?

    private func refreshPerception(_ frame: CapturedFrame, _ scene: VisionReading?,
                                   visionStart: Double, visionReady: Double) {
        meter.perceptionFrames += 1
        guard let scene else {
            validFrames = 0
            tracking = false
            latestObserved = nil
            if mode == .running { neuralRunner.publish(nil, render: showBrain) }
            return
        }
        screenHint = scene.menu && !((score.screen == .active) && monotonic() - score.lastRead < 1)
        tracking = scene.head != nil && !scene.menu
        if tracking {
            if scene.tracked {
                validFrames = 0
            } else {
                validFrames = frame.time - lastHighConfidence < 0.10 ? min(60, validFrames + 1) : 1
                lastHighConfidence = scene.poseTime
            }
        } else {
            validFrames = 0
            latestObserved = nil
            if mode == .running { neuralRunner.publish(nil, render: showBrain) }
            if mode == .running && (scene.menu || monotonic() - lastHighConfidence > 0.125) {
                halt(.paused, scene.menu ? "Открыто меню игры." : "Голова потеряна. Проверьте игру и подтвердите продолжение.")
            }
        }
        if tracking {
            latestObserved = ObservedFrame(frame: frame, scene: scene, generation: stateID)
            if mode == .running { neuralRunner.publish(latestObserved, render: showBrain) }
        }
        let world = scene.world
        let valuable = world.food.filter(\.valuable).count
        latestPerception = PerceptionSample(frameID: frame.id, frameTime: frame.time, food: world.food.count, valuableFood: valuable,
            clusters: world.clusters.count, foreignBodies: world.foreign.count, boundarySpans: world.boundary.contour.count,
            head: scene.head != nil, tracked: scene.tracked, poseTime: scene.poseTime,
            source: scene.worldTime == nil ? "screen" : "safari", worldTime: scene.worldTime, worldSequence: scene.worldSequence,
            browserHeading: scene.browserHeading, browserAim: scene.browserAim,
            frameAgeAtVisionMs: (visionStart - frame.time) * 1000,
            visionMs: (visionReady - visionStart) * 1000, frameAgeAtPerceptionReadyMs: (visionReady - frame.time) * 1000,
            foreignThreat: [scene.foreignBySide.x, scene.foreignBySide.y],
            boundaryThreat: [scene.boundaryBySide.x, scene.boundaryBySide.y], foodSectors: scene.foodSectors,
            obstacles: scene.obstacleStimuli.sorted { $0.distanceBodyWidths < $1.distanceBodyWidths }.prefix(8).map { $0 })
        if let latestPerception {
            perceptionHistory.append(latestPerception)
            if perceptionHistory.count > 24 { perceptionHistory.removeFirst() }
        }
    }

    private func applyNeural(_ output: NeuralOutput) {
        let observation = output.observation
        guard !terminating, mode == .running, stateID == observation.generation, let current = target else { return }
        meter.neuralBatches = output.totalBatches
        meter.simMs = output.totalSimMs
        let frame = observation.frame, scene = observation.scene, reading = output.reading
        let now = monotonic()
        let latencyMs = (now - frame.time) * 1000
        if let feed {
            guard let snapshot = feed.read().world, snapshot.value.player == armedPlayer,
                  scene.worldTime != nil else { return }
        }
        guard latencyMs < 135, now - scene.inputTime < 0.135, latestObserved?.scene.head != nil else { return }
        let neural = NeuralSample(output)
        latestNeural = neural
        var diagnostic = DiagnosticLink(perception: perceptionHistory.last(where: { $0.frameID == frame.id }), neural: neural)
        let command = scene.cursor(reading.angle, target: current, escapeFraction: reading.escapeFraction)
        if let command, let token, armed, mode == .running, current.permits(command) {
            let aim: CGPoint
            if let previousAim, let previousAimTime, current.permits(previousAim) {
                let alpha = 1 - exp(-max(0, now - previousAimTime) / 0.024)
                aim = CGPoint(x: previousAim.x + (command.x - previousAim.x) * alpha,
                              y: previousAim.y + (command.y - previousAim.y) * alpha)
            } else { aim = command }
            previousAim = aim
            previousAimTime = now
            if let mouse {
                commandID += 1
                // Giant fiber activity denotes a startle. Sustained game boost
                // speeds up the approach without supplying a new heading.
                let boost = false
                let dispatchTime = monotonic()
                if mouse.send(MousePacket(kind: "command", token: token, point: aim, boost: boost,
                                          time: min(frame.time, scene.inputTime), commandID: commandID)) {
                    let bearing = scene.head.map { head in
                        let origin = scene.cursorOrigin(head: head, target: current)
                        return Double(atan2(aim.y - origin.y, aim.x - origin.x))
                    }
                    recentMotor.append(MotorSample(commandID: commandID, frameID: frame.id, batchID: output.totalBatches, frameTime: frame.time,
                        dispatchTime: dispatchTime, frameToDispatchMs: (dispatchTime - frame.time) * 1000,
                        x: aim.x, y: aim.y, commandedBearing: bearing, boost: boost))
                    diagnostic.motor = recentMotor.last
                    if recentMotor.count > 24 { recentMotor.removeFirst() }
                }
            }
            lastPreviewAim = (frame.id, CGPoint(x: (aim.x - current.crop.minX) / current.crop.width,
                                               y: (aim.y - current.crop.minY) / current.crop.height))
            if preview.renderedFrame?.id == frame.id { preview.aim = lastPreviewAim?.point }
        } else if armed && mode == .running && scene.head != nil {
            halt(.paused, "Команда вышла за безопасную область или нейронный сигнал потерян.")
            return
        }
        if showBrain, !reading.glow.isEmpty {
            let start = monotonic()
            let span = runtimeSignposts.beginInterval("Brain view")
            brainView.update(reading.glow, elapsed: lastGlow > 0 ? now - lastGlow : 0)
            runtimeSignposts.endInterval("Brain view", span)
            brainDrawMs = (monotonic() - start) * 1000
            lastGlow = now
        }
        latestDiagnostic = diagnostic
        if diagnostic.motor != nil {
            observationHistory.append(diagnostic)
            if observationHistory.count > 24 { observationHistory.removeFirst() }
        }
    }

    private func loadSafetyReceipt() {
        guard let executable = Bundle.main.executableURL,
              let bytes = try? Data(contentsOf: executable) else { return }
        let fingerprint = SHA256.hash(data: bytes).description
        let directory = Bundle.main.bundleURL.deletingLastPathComponent()
            .appendingPathComponent(".cache", isDirectory: true)
        let receipt = directory.appendingPathComponent("mouse-verification")
        safetyReceiptURL = receipt
        binaryFingerprint = fingerprint
        if (try? String(contentsOf: receipt, encoding: .utf8)) == fingerprint {
            mouseTested = true
        }
    }

    private func storeSafetyReceipt() {
        guard let safetyReceiptURL, let binaryFingerprint else { return }
        do {
            try FileManager.default.createDirectory(at: safetyReceiptURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try binaryFingerprint.write(to: safetyReceiptURL, atomically: true, encoding: .utf8)
        } catch {
            logger.notice("Mouse test receipt could not be stored for the next launch")
        }
    }

    @objc private func testMouse() {
        guard testingPanel == nil else { return }
        guard mouseReady else { permission(); return }
        if let safetyReceiptURL, mouseTested { try? FileManager.default.removeItem(at: safetyReceiptURL) }
        mouseTested = false
        halt(.paused, "Проверка временно перемещает курсор внутри синего окна Droslither.")
        let panel = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 460, height: 230),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = "Проверка мыши · оставьте указатель в покое на 2 секунды"
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.moveToActiveSpace]
        panel.level = .normal
        let surface = MouseTestView()
        surface.event = { [weak self] event in
            if event == "down" { self?.testDown = true }
            if event == "up" { self?.testUp = true }
        }
        panel.contentView = surface
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        testingPanel = panel
        testDown = false; testUp = false; testPointer = false; testPhase = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, let panel = self.testingPanel,
                  let row = WindowSnapshot.list().first(where: { $0.id == CGWindowID(panel.windowNumber) }),
                  let safe = Target.make(window: row, crop: row.bounds.insetBy(dx: 35, dy: 41), inset: 15)
            else { self?.finishMouseTest("Тестовое окно перекрыто."); return }
            let token = UUID()
            self.token = token
            self.mouse?.send(MousePacket(kind: "arm", token: token, target: safe, test: true))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
                guard self?.testingPanel != nil else { return }
                self?.finishMouseTest("Тест не получил ответ watchdog.")
            }
        }
    }

    private func sendMouseTest() {
        guard let panel = testingPanel, let token,
              let row = WindowSnapshot.list().first(where: { $0.id == CGWindowID(panel.windowNumber) }) else { return }
        let point = CGPoint(x: row.bounds.midX, y: row.bounds.midY + 13)
        mouse?.send(MousePacket(kind: "command", token: token, point: point, boost: true, time: monotonic(), test: true))
    }

    private func finishMouseTest(_ detail: String) {
        guard let panel = testingPanel else { return }
        let watchdog = detail.hasPrefix("Watchdog")
        mouse?.send(MousePacket(kind: "pause"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
            guard let self, self.testingPanel === panel else { return }
            self.testingPanel = nil
            panel.orderOut(nil)
            self.armed = false
            self.token = nil
            if self.testDown && self.testUp && self.testPointer && watchdog {
                self.testPhase = 1
                self.setMode(.paused, "Мышь отпущена по watchdog. Нажмите Ctrl+Option+S для проверки аварийной клавиши.")
                self.logger.notice("System cursor and mouse down/up confirmed in test window after watchdog")
            } else {
                self.testPhase = 0
                self.logger.notice("Physical test failed: \(detail, privacy: .public); down=\(self.testDown) up=\(self.testUp) cursor=\(self.testPointer)")
                self.setMode(.paused, "Проверка мыши не прошла. \(detail) Проверьте разрешения и повторите.")
            }
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        quit()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        terminating = true
        feed?.stop()
        timer?.invalidate()
        mouse?.close()
        capture.stop()
        if let brain { neuralRunner.stop(brain) }
        mode = .stopped
        armed = false
        logTelemetry(at: monotonic(), reason: "Приложение завершено.")
        telemetry?.finish(wait: true)
        return .terminateNow
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ value: NSLayoutConstraint.Priority) {
        priority = value
        isActive = true
    }
}
