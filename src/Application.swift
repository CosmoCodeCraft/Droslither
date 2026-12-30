import AppKit
import CryptoKit
import simd
import os

@MainActor
final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate, NSToolbarDelegate, NSTabViewDelegate {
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

    private let countdown = NSPopUpButton()
    private var activationDeadline = 0.0
    private var lastRaise = 0.0
    private var rebinding = false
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
    private let primary = NSButton(title: "Подготовка…", target: nil, action: nil)
    private let readiness = ReadinessStrip(frame: .zero)
    private var poseIssue: String?
    private var pendingRound: RoundContinuation?
    private var observationRecovery: ObservationRecovery?
    private var activeViewport: [Float]?
    private var motorObservationFloor = 0.0
    private var activeProof: UInt32?
    private var recoveryID = UUID()
    private var referenceTarget: Target?
    private var captureError = false
    private var testFinishing = false
    private let activityScale = NSPopUpButton()
    private let activityPersistence = NSPopUpButton()
    private let activityGroup = NSPopUpButton()
    private let activityStats = NSTextField(labelWithString: "Активность сети · ожидание")
    private let experimentalBoost = NSButton(checkboxWithTitle: "Ускорение · эксперимент", target: nil, action: nil)
    private let autoRound = NSButton(checkboxWithTitle: "Автоматически начинать новую партию", target: nil, action: nil)
    private let editHUD = NSButton(checkboxWithTitle: "Править зоны", target: nil, action: nil)
    private var defaultRegions = PerceptionSettings().hud
    private var regionRevision = 0
    private let details = NSTextView()
    private let search = NSSearchField()
    private let eventSeverity = NSPopUpButton()
    private let plot = ResearchPlot()
    private var events: [WorkspaceEvent] = []
    private var research: [ResearchSample] = []
    private var observingModel = false
    private weak var observeButton: NSButton?
    private let tabs = NSTabView()
    private let overviewHost = NSView()
    private let neuralHost = NSView()
    private var visualPins: [NSLayoutConstraint] = []
    private let recordingToggle = NSButton(checkboxWithTitle: "Запись JSONL", target: nil, action: nil)
    private let recordingMode = NSPopUpButton()
    private let recordingStatus = NSTextField(labelWithString: "")
    private let settingsPanel = NSPopover()
    private let profileChoice = NSPopUpButton()
    private var dynamics: String {
        profileChoice.indexOfSelectedItem == 0 ? "exact" : "legacy"
    }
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
    private let incidents = IncidentBuffer()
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
    private var renderBrain: Bool {
        let page = tabs.selectedTabViewItem?.identifier as? String
        return showBrain && (page == "overview" || page == "neural")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildUI()
        neuralRunner.incidents = incidents
        neuralRunner.onFailure = { [weak self] generation in
            guard let self, self.stateID == generation else { return }
            self.halt(.failure, "Ошибка вычисления Metal. Сбросьте мозг перед запуском.")
        }
        loadSafetyReceipt()
        score.best = settingsDefaults.object(forKey: "bestLength") as? Int
        if recordingToggle.state == .on { openRecording() }
        capture.onError = { [weak self] error in self?.captureError = true; self?.halt(.failure, "Захват остановлен: \(error)") }
        preview.selected = { [weak self] point, frame in self?.sampleHead(point, frame) }
        if !visibleBrainDemo { connectMouse() }
        if !window.setFrameUsingName("ResearchWorkspace") { window.center() }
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
            var perception = settings.perception ?? PerceptionSettings()
            defaultRegions = perception.hud
            if let data = settingsDefaults.data(forKey: "hudRegions"),
               let regions = try? JSONDecoder().decode([[Float]].self, from: data),
               regions.count == defaultRegions.count, regions.allSatisfy({ $0.count == 4 &&
                 $0.allSatisfy { $0.isFinite && $0 >= 0 } && $0[2] > 0 && $0[3] > 0 &&
                 $0[0]+$0[2] <= 1.0001 && $0[1]+$0[3] <= 1.0001 }) { perception.hud = regions }
            preview.regions = perception.hud
            preview.changedHUD = { [weak self] in self?.applyRegions($0) }
            vision = Vision(radius: settings.headSearchRadius, settings: perception)
            let selected = dynamics
            modelQueue.async { [weak self] in
                let result = Result { () -> Brain in
                    let model = try Brain(Bundle.main.resourceURL!, settings: settings)
                    model.configureLab(LabConfig(dynamics:selected,motionOnset:selected == "exact" ? 2 : nil))
                    return model
                }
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
            updateActivityStyle()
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
        window.setContentSize(CGSize(width: 660, height: 520))
        guard let content = window.contentView else { throw Failure("Workspace content was not created.") }
        for index in 0..<4 {
            tabs.selectTabViewItem(at: index)
            content.layoutSubtreeIfNeeded()
            let bounds = primary.convert(primary.bounds, to: content)
            guard bounds.width > 45, content.bounds.contains(bounds),
                  let page = tabs.selectedTabViewItem?.view, page.bounds.height > 200 else {
                throw Failure("Workspace controls do not fit on page \(index).")
            }
        }
        tabs.selectTabViewItem(at: 0)
        previewToggle.state = .on
        togglePreview()
        content.layoutSubtreeIfNeeded()
        visual.layoutSubtreeIfNeeded()
        guard brainView.frame.width > 100, preview.frame.width > 100 else { throw Failure("Overview panes collapsed.") }
        if let path = ProcessInfo.processInfo.environment["DROSLITHER_WORKSPACE_SNAPSHOT"],
           let resources = Bundle.main.resourceURL {
            let model = try Brain(resources, settings: Settings.load())
            brain = model
            brainView.configure(model.cloud)
            window.collectionBehavior = [.moveToActiveSpace]
            window.setContentSize(CGSize(width: 1130, height: 790))
            window.center()
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }
            setMode(.paused, "Диагностический просмотр. Управление выключено.")
            for _ in 0..<10 {
                if let reading = model.step(Drive(food: SIMD2(1, 0)), fixedSteps: 30) {
                    brainView.update(reading.glow, elapsed: 0.12)
                }
            }
            refreshDashboard(at: monotonic())
            content.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
            guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else {
                throw Failure("Could not capture the workspace content.")
            }
            content.cacheDisplay(in: content.bounds, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]) else {
                throw Failure("Could not encode workspace PNG.")
            }
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        }
        print("Workspace layout passed on all four pages at 660×520.")
    }

    private func buildUI() {
        window.title = "Droslither"
        window.minSize = CGSize(width: 660, height: 520)
        window.setFrameAutosaveName("ResearchWorkspace")
        let toolbar = NSToolbar(identifier: "ResearchToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        window.toolbar = toolbar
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
            ("Сохранить эпизод", #selector(saveIncident), "i"),
            ("Открыть папку эпизодов", #selector(showIncidents), ""),
            ("Открыть автономную лабораторию", #selector(enterLab), "l"),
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
        safari.target = self
        safari.action = #selector(selectWindow)
        safari.addItem(withTitle: "Окно Safari")
        primary.target = self
        primary.action = #selector(primaryAction)
        primary.bezelStyle = .rounded
        primary.keyEquivalent = "\r"
        let emergency = button("Аварийный стоп", #selector(stop))
        emergency.setAccessibilityLabel("Аварийный стоп, Control Option S")
        emergency.toolTip = "Ctrl+Option+S"
        countdown.addItems(withTitles: ["Без задержки", "1 секунда", "2 секунды", "3 секунды", "4 секунды", "5 секунд"])
        countdown.selectItem(at: max(0, min(5, settingsDefaults.integer(forKey: "controlCountdown"))))
        countdown.target = self
        countdown.action = #selector(setCountdown)
        let actions = Dashboard.row([primary, emergency, NSView(), countdown])
        previewToggle.target = self; previewToggle.action = #selector(togglePreview)
        renderToggle.target = self; renderToggle.action = #selector(toggleRender); renderToggle.state = .on
        overlaysToggle.target = self; overlaysToggle.action = #selector(toggleOverlays); overlaysToggle.state = .on
        resetToggle.state = settingsDefaults.object(forKey: "resetBetweenGames") as? Bool == false ? .off : .on
        resetToggle.target = self; resetToggle.action = #selector(changeModelPreference)
        autoRound.target = self; autoRound.action = #selector(toggleAuto)
        autoRound.state = settingsDefaults.bool(forKey:"autoRound") ? .on : .off
        editHUD.target = self; editHUD.action = #selector(toggleEditor)
        let layers = ["Зоны", "Тела и край", "Еда", "Курс"].enumerated().map { i, name in
            let item = NSButton(checkboxWithTitle: name, target: self, action: #selector(overlayLayer(_:)))
            item.tag = i
            item.state = settingsDefaults.bool(forKey: "hideLayer\(i)") ? .off : .on
            if item.state == .off { preview.layers.remove(i) }
            return item
        }
        experimentalBoost.toolTip = "Короткий импульс по активности DNp01 при согласованном повороте. По умолчанию выключено."
        panel(settingsPanel, [
            experimentalBoost, Dashboard.row(layers),
            Dashboard.row([editHUD,button("Вернуть зоны", #selector(restoreHUD))]),
            Dashboard.row([button("Разрешения macOS", #selector(permission)), button("Проверка мыши", #selector(testMouse))]),
            Dashboard.row([previewToggle, overlaysToggle]),
            sourceStatus, Dashboard.row([button("Код Safari", #selector(pairSafari)),
                                         button("Только экран", #selector(useScreen))])], width: 365)
        func note(_ value: String) -> NSTextField {
            let text = NSTextField(wrappingLabelWithString: value)
            text.preferredMaxLayoutWidth = 297
            text.font = .systemFont(ofSize: 11)
            text.textColor = .secondaryLabelColor
            return text
        }
        profileChoice.addItems(withTitles:["Интеграция 1 мс · 0.10","Прежняя динамика · 0.8"])
        profileChoice.selectItem(at:settingsDefaults.string(forKey:"liveDynamics") == "legacy" ? 1 : 0)
        #if !LAB_DYNAMICS
        profileChoice.selectItem(at:1); profileChoice.isEnabled = false
        #endif
        profileChoice.target = self
        profileChoice.action = #selector(changeDynamics)
        panel(modelPanel, [profileChoice, note("Игра и наблюдение. Смена после остановки сбрасывает модель."), renderToggle, resetToggle, note("Автосброс применяется при начале следующей партии. Пауза сохраняет состояние."),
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
        readiness.heightAnchor.constraint(equalToConstant: 44).isActive = true
        previewToggle.state = settingsDefaults.object(forKey: "workspacePreview") as? Bool == false ? .off : .on
        preview.isHidden = !showDiagnostic
        safari.widthAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true

        func stack(_ views: [NSView], in parent: NSView, inset: CGFloat = 12) {
            let column = Dashboard.column(views, spacing: 9)
            column.edgeInsets = NSEdgeInsets(top: inset, left: inset, bottom: inset, right: inset)
            column.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(column)
            NSLayoutConstraint.activate([column.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
                column.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
                column.topAnchor.constraint(equalTo: parent.topAnchor),
                column.bottomAnchor.constraint(equalTo: parent.bottomAnchor)] +
                views.map { $0.widthAnchor.constraint(equalTo: parent.widthAnchor, constant: -2 * inset) })
        }

        func page(_ title: String, _ identifier: String, _ views: [NSView]) {
            let item = NSTabViewItem(identifier: identifier)
            item.label = title
            item.view = NSView()
            stack(views, in: item.view!)
            tabs.addTabViewItem(item)
        }
        let connection = Dashboard.row([safari, button("Обновить", #selector(refreshWindows)),
            button("Калибровать", #selector(calibrate)), button("Код Safari", #selector(pairSafari)), NSView()])
        overviewHost.setContentHuggingPriority(.defaultLow, for: .vertical)
        neuralHost.setContentHuggingPriority(.defaultLow, for: .vertical)
        page("Обзор", "overview", [connection, readiness, dashboard.metricStrip(), overviewHost])
        let observe = button("Симуляция без мыши", #selector(toggleObservation))
        observeButton = observe
        activityScale.addItems(withTitles:["Лог. 80 Гц","Лин. 500 Гц"])
        activityPersistence.addItems(withTitles:["0,10 с","0,35 с","0,85 с"])
        activityPersistence.selectItem(at:1)
        activityGroup.addItems(withTitles:["Без подсветки","Еда","Угроза","Поток","Поворот","DNp01"])
        for control in [activityScale,activityPersistence,activityGroup] {
            control.target = self
            control.action = #selector(updateActivityStyle)
        }
        activityStats.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        activityStats.lineBreakMode = .byTruncatingTail
        page("Нейронная модель", "neural", [data,
            Dashboard.row([button("Сбросить камеру", #selector(resetCamera)),
                           observe,
                           button("Параметры модели…", #selector(openModelSettings)), NSView()]),
            Dashboard.row([activityScale, activityPersistence, activityGroup, NSView()]),
            neuralHost, activityStats, dashboard.rateTables()])
        let timeSpan = NSPopUpButton()
        timeSpan.addItems(withTitles: ["15 с", "30 с", "60 с", "120 с"])
        timeSpan.selectItem(at: 1)
        timeSpan.target = self
        timeSpan.action = #selector(timeRange)
        plot.setAccessibilityLabel("Синхронные графики телеметрии. Щёлкните для выбора времени. Стрелки перемещают курсор.")
        plot.setContentHuggingPriority(.defaultLow, for: .vertical)
        page("Телеметрия", "telemetry", [Dashboard.row([timeSpan,
            button("Заморозить", #selector(freezePlot)), NSView()]), plot, recording])
        details.isEditable = false
        details.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        details.isVerticallyResizable = true
        details.autoresizingMask = [.width]
        details.setAccessibilityLabel("Журнал диагностики")
        let scroller = NSScrollView()
        scroller.hasVerticalScroller = true
        scroller.documentView = details
        scroller.setContentHuggingPriority(.defaultLow, for: .vertical)
        search.placeholderString = "Поиск по событию, компоненту, сеансу"
        search.sendsSearchStringImmediately = true
        search.target = self
        search.action = #selector(updateEvents)
        eventSeverity.addItems(withTitles: ["Все события", "Ошибки"])
        eventSeverity.target = self; eventSeverity.action = #selector(updateEvents)
        page("Диагностика", "diagnostics", [Dashboard.row([search, eventSeverity,
            button("Копировать", #selector(copyEvents))]), scroller,
            Dashboard.row([button("Разрешения macOS", #selector(permission)), button("Проверка мыши", #selector(testMouse)),
                           button("Только экран", #selector(useScreen)), button("Открыть JSONL", #selector(openLog)), NSView()])])
        tabs.delegate = self
        tabs.setContentHuggingPriority(.defaultLow, for: .vertical)
        let content = NSView()
        window.contentView = content
        stack([tabs, help, autoRound, actions], in: content)
        tabs.selectTabViewItem(at: max(0, min(3, settingsDefaults.integer(forKey: "workspaceTab"))))
        tabView(tabs, didSelect: tabs.selectedTabViewItem)
        refreshDashboard(at: monotonic())
    }

    @objc private func openInputSettings(_ sender: NSButton) {
        settingsPanel.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.init("connection"), .init("calibration"), .init("safety"), .flexibleSpace, .init("settings")]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let options: [String: (String, String, Selector)] = [
            "connection": ("Код Safari", "link", #selector(pairSafari)),
            "calibration": ("Калибровка", "viewfinder", #selector(calibrate)),
            "safety": ("Проверка мыши", "cursorarrow", #selector(testMouse)),
            "settings": ("Настройки", "gearshape", #selector(toolbarSettings))
        ]
        guard let (title, symbol, action) = options[id.rawValue] else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = title
        item.paletteLabel = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        item.target = self
        item.action = action
        return item
    }

    @objc private func toolbarSettings() {
        settingsPanel.show(relativeTo: primary.bounds, of: primary, preferredEdge: .maxY)
    }

    func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        guard let item else { return }
        let id = item.identifier as? String
        if let index = tabs.tabViewItems.firstIndex(of: item) { settingsDefaults.set(index, forKey: "workspaceTab") }
        if id == "overview" || id == "neural" {
            let host = id == "overview" ? overviewHost : neuralHost
            NSLayoutConstraint.deactivate(visualPins)
            visual.removeFromSuperview()
            preview.isHidden = id != "overview" || !showDiagnostic
            visual.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(visual)
            visualPins = [visual.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                          visual.trailingAnchor.constraint(equalTo: host.trailingAnchor),
                          visual.topAnchor.constraint(equalTo: host.topAnchor),
                          visual.bottomAnchor.constraint(equalTo: host.bottomAnchor)]
            NSLayoutConstraint.activate(visualPins)
            visual.needsLayout = true
        }
        if id == "diagnostics" { updateEvents() }
        if id == "telemetry", !plot.held { plot.samples = research; plot.events = events }
    }

    @objc private func updateActivityStyle() {
        let index = activityGroup.indexOfSelectedItem - 1
        let groups = brain?.highlightGroups ?? []
        let decay = [0.10,0.35,0.85][max(0,activityPersistence.indexOfSelectedItem)]
        brainView.activityStyle(logarithmic:activityScale.indexOfSelectedItem != 1,
            persistence:decay,group:groups.indices.contains(index) ? groups[index] : [])
    }

    @objc private func toggleObservation(_ sender: NSButton) {
        if observingModel {
            halt(.paused, "Симуляция остановлена. Кадры и журнал доступны.")
            sender.title = "Симуляция без мыши"
            return
        }
        guard let brain, target != nil, mode != .running, mode != .countdown, testingPanel == nil else { return }
        observingModel = true
        let generation = stateID
        let now = monotonic()
        meter.restart(now: now, captured: capture.receivedCount())
        setMode(.paused, "Симуляция без мыши. Управление выключено.")
        sender.title = "Пауза симуляции"
        neuralRunner.start(brain, generation: generation) { [weak self] output in
            guard let self, self.observingModel, generation == self.stateID else { return }
            let neural = NeuralSample(output)
            self.latestNeural = neural
            self.latestDiagnostic = DiagnosticLink(
                perception: self.perceptionHistory.last { $0.frameID == neural.frameID }, neural: neural)
            self.meter.neuralBatches = output.totalBatches
            self.meter.simMs = output.totalSimMs
            self.refreshGlow(output.reading, at: monotonic())
        }
    }

    @objc private func resetCamera() { brainView.fit() }
    @objc private func setCountdown() { settingsDefaults.set(countdown.indexOfSelectedItem, forKey: "controlCountdown") }
    @objc private func timeRange(_ sender: NSPopUpButton) {
        plot.duration = [15.0, 30.0, 60.0, 120.0][max(0, sender.indexOfSelectedItem)]
    }
    @objc private func freezePlot(_ sender: NSButton) {
        plot.held.toggle()
        sender.title = plot.held ? "Продолжить просмотр" : "Заморозить"
    }
    @objc private func copyEvents() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(details.string, forType: .string)
    }
    @objc private func updateEvents() {
        let query = search.stringValue
        details.string = events.reversed().compactMap { event in
            if eventSeverity.indexOfSelectedItem == 1, event.severity != "Ошибка" { return nil }
            let line = "\(event.date.formatted(date: .omitted, time: .standard))  \(event.severity) · \(event.subsystem) · \(event.session.uuidString)\n\(event.message)"
            return query.isEmpty || line.localizedCaseInsensitiveContains(query) ? line : nil
        }.joined(separator: "\n\n")
    }

    @objc private func toggleAuto() {
        settingsDefaults.set(autoRound.state == .on, forKey:"autoRound")
        if autoRound.state != .on && pendingRound != nil {
            halt(.paused, "Автоповтор отменён.")
        }
    }
    @objc private func toggleEditor() {
        preview.editingHUD = editHUD.state == .on
        if preview.editingHUD {
            halt(.paused,"Перетащите рамку или нижний правый угол. Снимите флажок «Править зоны» для выхода.")
            tabs.selectTabViewItem(at: 0)
            previewToggle.state = .on
            togglePreview()
        }
        settingsPanel.close()
    }
    private func applyRegions(_ regions: [[Float]]) {
        regionRevision += 1
        preview.regions = regions
        preview.needsDisplay = true
        settingsDefaults.set(try? JSONEncoder().encode(regions), forKey: "hudRegions")
        if let vision { visionQueue.async { vision.setHUD(regions) } }
    }
    @objc private func restoreHUD() { applyRegions(defaultRegions) }
    @objc private func overlayLayer(_ sender: NSButton) {
        if sender.state == .on { preview.layers.insert(sender.tag) } else { preview.layers.remove(sender.tag) }
        settingsDefaults.set(sender.state == .off, forKey:"hideLayer\(sender.tag)")
        preview.needsDisplay = true
    }
    @objc private func primaryAction() {
        if pendingRound != nil { pause(); return }
        if preview.editingHUD { editHUD.state = .off; toggleEditor(); return }
        if captureError, let target, !needsRecalibration { restartCapture(target); return }
        if mode == .countdown || (mode == .running && !armed) {
            halt(.paused, "Запуск отменён. Автоуправление выключено."); return
        }
        if mode == .running { pause(); return }
        if !mouseReady { permission(); return }
        if !mouseTested { testMouse(); return }
        if target == nil || needsRecalibration { calibrate(); return }
        if let feed, !feed.transport().connected { pairSafari(); return }
        if !calibrated, feed == nil {
            help.stringValue = "Отметьте голову в предпросмотре или подключите код Safari."
            previewToggle.state = .on
            togglePreview()
            return
        }
        resume()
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
        guard testingPanel == nil, !checkingDisplay else {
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
        let changed = mode != new || status.toolTip != reason
        mode = new
        status.stringValue = new.rawValue
        status.toolTip = reason
        brainView.setPhase(new.rawValue)
        help.stringValue = reason.components(separatedBy: " [").first ?? reason
        help.toolTip = reason
        status.textColor = new == .running ? .systemMint : new == .failure ? .systemOrange : .labelColor
        if changed {
            incidents.append(IncidentEvent(time:monotonic(),kind:"transition",message:new.rawValue+" · "+reason))
            let failed = new == .failure || reason.contains("отменён") || reason.contains("перекрыта")
            let subsystem = reason.contains("Safari") || reason.contains("[window") || reason.contains("[geometry")
                ? "Safari / окно" : "Управление"
            events.append(WorkspaceEvent(time: monotonic(), session: sessionID, subsystem: subsystem,
                         severity: failed ? "Ошибка" : "Состояние", message: reason))
            if events.count > 500 { events.removeFirst(50) }
            if tabs.selectedTabViewItem?.identifier as? String == "diagnostics" { updateEvents() }
            logTelemetry(at: monotonic(), reason: reason)
        }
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
            if pendingRound != nil || mode == .running || mode == .countdown { halt(.failure, "Контроллер мыши отключился.") }
        case "armed":
            guard notice.token == token, token != nil else { return }
            armed = true
            mouseCommands = 0
            cursorVerified = false
            if testingPanel != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { [weak self] in if self?.token == notice.token { self?.sendMouseTest() } }
            }
        case "clicked":
            guard let round = pendingRound, round.sent, notice.token == round.token else { return }
            pendingRound?.acknowledged = true
            setMode(.ended, "Нажатие отправлено. Ждём игрока и метки Safari.")
        case "command":
            guard notice.token == token, token != nil else { return }
            if testingPanel != nil { testPointer = testPointer || notice.cursorVerified }
            if mode == .running, token != nil, notice.token == token {
                mouseCommands = notice.commands
                if let commandID = notice.commandID, let postedAt = notice.postedAt,
                   let motor = recentMotor.last(where: { $0.commandID == commandID }) {
                    latestMouseConfirmation = MouseConfirmation(motor: motor, postedAt: postedAt,
                        confirmedAt: notice.time, frameToPostMs: (postedAt - motor.frameTime) * 1000,
                        frameToCursorConfirmationMs: (notice.time - motor.frameTime) * 1000)
                    incidents.append(IncidentEvent(time:notice.time,kind:"confirmation",confirmation:latestMouseConfirmation,cursorVerified:notice.cursorVerified))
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
            guard let key = notice.token, key == token || key == pendingRound?.token else { return }
            if pendingRound != nil { halt(.paused, notice.detail); return }
            if testingPanel != nil {
                finishMouseTest(notice.detail)
            } else if mode == .running || mode == .countdown {
                manuallyInterrupted = notice.detail.localizedCaseInsensitiveContains("ручн")
                halt(.paused, notice.detail)
            }
        case "pause":
            if testingPanel == nil { pause() } else { finishMouseTest("Проверка отменена.") }
        case "stop":
            if testingPanel == nil, !mouseTested, testPhase == 1, testDown, testUp {
                mouseTested = true
                storeSafetyReceipt()
                setMode(.ready, "Аварийная горячая клавиша и отпускание мыши проверены.")
                logger.notice("Safety gate verified for this build")
            } else if testingPanel == nil { stop() } else { finishMouseTest("Аварийная остановка.") }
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
            if let index = candidates.firstIndex(where: { $0.id == previous }) {
                safari.selectItem(at: index)
            } else if let index = candidates.firstIndex(where: { $0.title.localizedCaseInsensitiveContains("slither") }) {
                safari.selectItem(at: index)
            }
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
        guard brain != nil, testingPanel == nil else { return }
        if pendingRound != nil || mode == .running || mode == .countdown { pause() }
        guard CGPreflightScreenCaptureAccess() else { permission(); return }
        guard mouseListening else { permission(); return }
        refreshWindows()
        guard candidates.indices.contains(safari.indexOfSelectedItem) else {
            setMode(.ready, "Откройте игру в отдельном видимом окне Safari и нажмите «Обновить»."); return
        }
        let selection = candidates[safari.indexOfSelectedItem].id
        clearCalibration("В Safari наведите курсор внутрь верхнего левого угла игры и нажмите Ctrl+Option+1. Для нижнего правого угла нажмите Ctrl+Option+2.")
        calibrationWindow = selection
        if let row = candidates.first(where: { $0.id == selection }) {
            NSRunningApplication(processIdentifier: row.pid)?.activate()
            row.raise()
        }
        setMode(.calibration, help.stringValue)
    }

    private func clearCalibration(_ message: String) {
        recoveryID = UUID()
        rebinding = false
        captureError = false
        validFrames = 0
        lastHighConfidence = 0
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
              let active = WindowSnapshot.list().first(where: { $0.id == selected.id && $0.pid == selected.pid }),
              active.usableWindow, active.bounds.contains(point) else {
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
        referenceTarget = target
        preview.inset = CGPoint(x: target.inset / crop.width, y: target.inset / crop.height)
        previewToggle.state = .on
        togglePreview()
        self.calibrationWindow = nil
        setMode(.ready, feed == nil ? "Подключите «Код Safari» или выберите голову в предпросмотре." : "Начните партию в Safari. Ожидаем обе метки.")
        restartCapture(target)
    }

    private func sampleHead(_ point: CGPoint, _ frame: CapturedFrame) {
        guard feed == nil, mode != .running, mode != .countdown, let vision, target != nil,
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
        preview.isHidden = !showDiagnostic || tabs.selectedTabViewItem?.identifier as? String != "overview"
        settingsDefaults.set(showDiagnostic, forKey: "workspacePreview")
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
            incidents.enable(false)
            telemetry?.finish()
            telemetry = nil
            recordingFailure = nil
        }
    }

    private func openRecording() {
        guard telemetry == nil else { return }
        do {
            telemetry = try Telemetry()
            incidents.enable(true)
            recordingFailure = nil
            logTelemetry(at: monotonic(), reason: "Запись включена.", event: "recording")
        } catch { recordingFailure = error.localizedDescription }
    }

    @objc private func toggleDetailedTelemetry() {
        detailedTelemetry = recordingMode.indexOfSelectedItem == 1
        settingsDefaults.set(detailedTelemetry, forKey: "detailedRecording")
        logTelemetry(at: monotonic(), reason: "Частота записи изменена.", event: "configuration")
    }

    @objc private func showIncidents() {
        if !NSWorkspace.shared.open(IncidentBuffer.folder) {
            help.stringValue = "Сначала сохраните эпизод."
        }
    }
    @objc private func saveIncident() { storeIncident("manual",manual:true) }
    private func storeIncident(_ reason:String,manual:Bool=false) {
        guard telemetry != nil, let settings else {
            if manual { help.stringValue = "Включите запись JSONL для сохранения эпизодов." }
            return
        }
        let id=sessionID, selected=dynamics
        let buffer=incidents
        modelQueue.async {
            buffer.snapshot(session:id,settings:settings,dynamics:selected,reason:reason) { [weak self] ok in
                DispatchQueue.main.async {
                    if !ok { self?.help.stringValue = "Эпизод не сохранён. Проверьте запись, данные и место на диске." }
                    else if manual { self?.help.stringValue = "Эпизод сохранён. Сеанс → Открыть папку эпизодов." }
                }
            }
        }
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
        let revision = regionRevision
        let generation = stateID
        let scoreArea = preview.regions.count >= 4 ? preview.regions[3].map { CGFloat($0) } : []
        let region = scoreArea.isEmpty ? HUDRecognition.scoreRegion :
            CGRect(x: scoreArea[0], y: scoreArea[1], width: scoreArea[2], height: scoreArea[3])
        Task { [weak self] in
            guard let self else { return }
            let (hud, menu) = await self.capture.hudImages(center: center, scoreRegion: region)
            self.ocrQueue.async {
                let reading = HUDRecognition.interpret(score: HUDRecognition.readText(hud), center: HUDRecognition.readText(menu))
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.scoreBusy = false
                    guard !self.terminating, self.sessionID == round, self.regionRevision == revision, self.stateID == generation, self.target?.id == targetID, self.target?.crop == crop,
                          monotonic() - now < 1.8 else { return }
                    let best = self.score.best
                    let changed = self.score.ingest(reading, at: now)
                    if self.score.best != best { self.settingsDefaults.set(self.score.best, forKey: "bestLength") }
                    if changed, self.score.screen == .ended, self.pendingRound == nil, self.feed == nil {
                        self.halt(.ended, "Игра окончена. Начните новую партию в Safari и подтвердите запуск.")
                    } else if changed, self.score.screen == .menu, self.feed == nil, [.running, .countdown].contains(self.mode) {
                        self.halt(.paused, "Открыто меню игры. Для запуска вернитесь в игру.")
                    }
                }
            }
        }
    }

    private func refreshDashboard(at now: Double) {
        let world = feed?.read()
        let transport = feed?.transport()
        let freshCapture = capture.frame().map { now - $0.time < 0.25 } ?? false
        let freshPose = tracking && now - lastHighConfidence < 0.15
        let map = target != nil && !needsRecalibration && !rebinding
        let source = world == nil ? "Экран" : "Safari"
        let socket = transport.map { $0.connected ? "Браузер подключён" :
            $0.listening ? "Порт открыт, ждём вкладку" : "Порт не готов" } ?? "WebSocket не нужен"
        let worldState = world.map { $0.world.map { "данные \(Int(max(0, now - $0.time)*1000)) мс" } ?? $0.status } ?? "по кадрам"
        let modelState = brain == nil ? "не готова" : (mode == .running || observingModel) && latestNeural.map({ now - $0.time < 0.25 }) == true
            ? "вычисляется" : "ожидание"
        let control = mode == .countdown ? status.stringValue : mode == .running
            ? (armed ? (cursorVerified ? "управляет" : "разрешено, курсор не подтверждён") : "ждём подтверждения") : "выключено"
        let visible = target.flatMap { t in WindowSnapshot.list().first { $0.id == t.id && $0.pid == t.pid } }
        let correctWindow = target.map { t in visible.map { w in w.bounds == t.window && (t.title.isEmpty || w.title.isEmpty || t.title == w.title) } ?? false } ?? false
        let verified = freshPose && (world == nil || world?.world != nil)
        let waiting = world?.status == "Игрок не найден" || world?.dead == true
        sourceStatus.stringValue = source + " · " + worldState
        readiness.show([
            transport == nil ? ("экран",.off) : transport?.connected == true ?
                (world?.world != nil ? ("данные",.good) : waiting ? ("ждём раунд",.wait) : ("нет данных",.wait)) :
                (transport?.listening == true ? ("ждём связь",.wait) : ("нет порта",.blocked)),
            freshCapture ? ("кадр",.good) : (captureError ? "ошибка" : target == nil ? "нет" : "ждём кадр",captureError ? .blocked : .wait),
            map ? ("задана",.good) : (needsRecalibration ? "размер" : rebinding ? "обновление" : "нет",.wait),
            verified ? ("курс",.good) : (waiting ? "нет" : poseIssue != nil ? "метки?" : "ожидание",.wait),
            correctWindow ? ("найдено",.good) : (target == nil ? "выберите" : visible == nil ? "скрыто" : "изменено",.wait),
            (brain == nil ? "загрузка" : modelState == "вычисляется" ? "работа" : "готова", brain == nil ? .wait : .good),
            !mouseReady ? ("доступ",.blocked) : mouseTested ? ("готова",.good) : ("нужен тест",.wait),
            pendingRound != nil ? ("повтор",.wait) : observationRecovery != nil ? ("связь",.wait) : armed && mode == .running ? (cursorVerified ? "идёт" : "старт",cursorVerified ? .good : .wait) :
                (mode == .countdown ? "старт" : "выкл.",mode == .countdown ? .wait : .off)
        ])
        readiness.toolTip = [socket,worldState,control,poseIssue?.components(separatedBy: " [").first].compactMap{$0}.joined(separator: " · ")
        observeButton?.title = observingModel ? "Пауза симуляции" : "Симуляция без мыши"
        observeButton?.isEnabled = brain != nil && target != nil && mode != .running && mode != .countdown && pendingRound == nil
        if observationRecovery != nil { primary.title = "Отменить восстановление" }
        else if pendingRound != nil || mode == .countdown || (mode == .running && !armed) { primary.title = "Отменить запуск" }
        else if mode == .running { primary.title = "Приостановить" }
        else if preview.editingHUD { primary.title = "Готово" }
        else if captureError && map { primary.title = "Повторить захват" }
        else if brain == nil { primary.title = "Модель недоступна" }
        else if !mouseReady { primary.title = "Разрешения macOS" }
        else if !mouseTested { primary.title = testPhase == 1 ? "Нажмите ⌃⌥S" : "Проверить мышь" }
        else if !map { primary.title = rebinding ? "Захват обновляется" : "Калибровать" }
        else if transport?.connected == false { primary.title = "Подключить Safari" }
        else if world != nil && world?.world == nil { primary.title = waiting ? "Ожидание партии" : worldState }
        else if !calibrated && world == nil { primary.title = "Отметить голову" }
        else { primary.title = startedParty == nil || mode == .ended ? "Начать управление" : "Возобновить" }
        if mode == .ready, map, let world {
            if world.world == nil { help.stringValue = world.status + (waiting ? " · Начните партию в Safari." : "") }
            else if let issue = poseIssue { help.stringValue = issue.components(separatedBy:" [").first ?? issue }
            else if verified { help.stringValue = mouseTested ? "Вкладка и курс подтверждены. Можно начинать." : "Вкладка подтверждена. Проверьте мышь." }
        }
        primary.isEnabled = brain != nil && !rebinding && testingPanel == nil &&
            !(testPhase == 1 && !mouseTested) && !(map && mouseTested && !captureError && transport?.connected == true && world?.world == nil && pendingRound == nil && mode != .countdown && !preview.editingHUD && mode != .running)
        let score = scoreSnapshot(at: now)
        let runtime = meter.rates
        let sample = ResearchSample(time: now, values: [
            score.length.map(Double.init),
            latestPerception.flatMap { now - $0.frameTime < 0.25 ?
                $0.obstacles.map { Double($0.distanceBodyWidths) }.min() : nil },
            latestNeural.flatMap { now - $0.time < 0.25 ? Double($0.steeringOutputHz[1] - $0.steeringOutputHz[0]) : nil },
            latestNeural.flatMap { now - $0.time < 0.25 ? Double($0.steering) : nil },
            latestMouseConfirmation.flatMap { now - $0.confirmedAt < 0.33 ? $0.frameToCursorConfirmationMs : nil },
            world?.world.map { max(0, now - $0.time) * 1000 }
        ], engaged: armed && cursorVerified, worldFresh: world.map { $0.world != nil })
        research.append(sample)
        if research.count > 2400 { research.removeFirst(80) }
        if tabs.selectedTabViewItem?.identifier as? String == "telemetry", !plot.held {
            plot.samples = research
            plot.events = events
        }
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
        let neuralLive = (mode == .running || observingModel) && (latestNeural.map { now - $0.time < 0.25 } ?? false)
        let model = checkingDisplay ? "Проверка 3D" : mode == .loading ? "Загрузка" : neuralLive ? "Вычисляется"
            : latestNeural != nil ? "Пауза · снимок" : "Ожидание"
        let automatic: String
        if observationRecovery != nil { automatic = "Восстановление связи" }
        else if pendingRound != nil { automatic = "Ожидание новой партии" }
        else if armed && mode == .running { automatic = "Управление активно" }
        else if mode == .ended { automatic = "Партия завершена" }
        else if mode == .countdown { automatic = "Ожидание начала игры" }
        else if help.stringValue.hasPrefix("Автоповтор отменён") { automatic = "Автоповтор отменён" }
        else { automatic = "Выключено" }
        let motor = latestDiagnostic?.motor
        if let n = latestNeural?.networkActivity {
            activityStats.stringValue = "\(n.batchSpikes) спайков / \(n.simulatedMs) мс · уникальных ≈ \(n.unique100Ms) / 100 мс, \(n.unique1Second) / с (" +
                String(format:"%.2f%%",100*n.activeFraction) + ")"
            activityStats.toolTip = "\(n.injectedEvents) внешних событий · \(n.spikesUnderExternalDrive) спайков в стимулируемых нейронах · \(n.neurons) нейронов в сети"
        } else {
            activityStats.stringValue = "Активность всей сети · нет данных"
            activityStats.toolTip = nil
        }
        activityStats.textColor = neuralLive ? .labelColor : .secondaryLabelColor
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
            (mode == .running || observingModel) && now - trace.neural.time < 0.25 ? trace : nil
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
            automaticModelReset: resetToggle.state == .on, dynamics:dynamics, accelerationAllowed: experimentalBoost.state == .on))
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
    @objc private func changeDynamics() {
        guard let brain, mode != .running, mode != .countdown, !observingModel,
              !armed, pendingRound == nil, !checkingDisplay, testingPanel == nil else {
            profileChoice.selectItem(at:settingsDefaults.string(forKey:"liveDynamics") == "legacy" ? 1 : 0)
            help.stringValue = "Сначала остановите управление и симуляцию."
            return
        }
        let selected = dynamics
        settingsDefaults.set(selected,forKey:"liveDynamics")
        incidents.enable(telemetry != nil)
        modelQueue.async { brain.configureLab(LabConfig(dynamics:selected,motionOnset:selected == "exact" ? 2 : nil)) }
        resetBrain(event:"profile_reset")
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
        modelQueue.async { [incidents] in
            brain.reset()
            incidents.append(IncidentEvent(time:monotonic(),kind:"reset",message:event))
        }
        visionQueue.async { vision.reset() }
    }

    private func requestPlay(newParty: Bool, continuation: Bool = false) {
        guard (pendingRound != nil) == continuation, !preview.editingHUD else { return }
        if let feed, feed.read().world == nil {
            if continuation { halt(.paused, "Данные новой партии потеряны.") }
            else { help.stringValue = feed.read().status }
            return
        }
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
        guard target != nil, (calibrated || feed?.read().world?.value.proof != nil), !needsRecalibration else {
            help.stringValue = "Откалибруйте область игры и отметьте голову змеи в предпросмотре."
            logger.notice("Play request blocked: calibration incomplete")
            return
        }
        if rebinding { help.stringValue = "Ожидаем возобновления захвата."; return }
        if observingModel {
            observingModel = false
            if let brain { neuralRunner.stop(brain) }
        }
        if newParty {
            startedParty = nil
            sessionID = UUID()
            incidents.enable(telemetry != nil)
            score.clear()
            screenHint = false
            if resetToggle.state == .on { resetBrain(event: "automatic_reset") }
            latestNeural = nil
        }
        allowRestart = false
        armedPlayer = feed?.read().world?.value.player
        manuallyInterrupted = false
        validFrames = 0
        latestObserved = nil
        poseIssue = nil
        let delay = settingsDefaults.object(forKey: "controlCountdown") as? Int ?? 0
        startAt = monotonic() + Double(delay)
        activationDeadline = startAt + 2.0
        lastRaise = 0
        stateID = UUID()
        if !continuation, let target, WindowSnapshot.foregroundPID() != target.pid {
            NSRunningApplication(processIdentifier: target.pid)?.activate()
        }
        setMode(.countdown, "Подготовка управления. Нажмите «Отменить» или Ctrl+Option+S для отмены.")
    }

    private func halt(_ state: Mode, _ reason: String) {
        let retain = mode == .running || mode == .countdown || observingModel || pendingRound != nil
        pendingRound = nil
        activeProof = nil
        activeViewport = nil
        observationRecovery = nil
        stateID = UUID()
        observingModel = false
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
        if retain { storeIncident(reason) }
        if state == .ended { allowRestart = true }
        logger.notice("Session: \(state.rawValue, privacy: .public). \(reason, privacy: .public)")
    }

    private var armDeadline = 0.0

    private func reconcileWindow() {
        guard let old = target, !needsRecalibration, !rebinding,
              let actual = WindowSnapshot.list().first(where: { $0.id == old.id && $0.pid == old.pid }),
              actual.bounds != old.window else { return }
        guard let moved = (referenceTarget ?? old).translated(to: actual) else {
            needsRecalibration = true
            capture.stop()
            halt(.paused, "Изменился размер или дисплей окна. Укажите углы заново. [geometry expected=\(old.window) actual=\(actual.bounds)]")
            return
        }
        halt(.paused, "Окно перемещено. Область перенесена. Подтвердите новый запуск.")
        validFrames = 0
        lastHighConfidence = 0
        tracking = false
        latestObserved = nil
        target = moved
        preview.inset = CGPoint(x:moved.inset / moved.crop.width,y:moved.inset / moved.crop.height)
        restartCapture(moved)
    }

    private func restartCapture(_ moved: Target) {
        captureError = false
        capture.stop()
        let id = UUID()
        recoveryID = id
        rebinding = true
        Task {
            guard recoveryID == id, target == moved else { return }
            defer { if recoveryID == id { rebinding = false } }
            do { try await capture.start(moved) }
            catch is CancellationError {}
            catch { if recoveryID == id && target == moved { captureError = true; halt(.failure, "Не удалось захватить окно. Повторите захват. [\(error.localizedDescription)]") } }
        }
    }

    private func armController(_ target: Target, brain: Brain, player: Int?, now: Double) {
        let key = UUID()
        armedPlayer = player
        let snapshot = feed?.read().world?.value
        activeProof = snapshot?.proof
        activeViewport = snapshot.map { Array($0.camera[3...4]) }
        motorObservationFloor = 0
        let previous = pendingRound?.token
        pendingRound = nil
        token = key
        armed = false
        recentMotor.removeAll(keepingCapacity: true)
        latestMouseConfirmation = nil
        latestDiagnostic = nil
        confirmedDiagnostic = nil
        observationHistory.removeAll(keepingCapacity: true)
        meter.restart(now: now, captured: capture.receivedCount())
        guard mouse?.send(MousePacket(kind: "arm", token: key, target: target, continuation: previous)) == true else {
            halt(.failure, "Модуль мыши не принял запрос. Проверьте разрешения.")
            return
        }
        armDeadline = now + 0.5
        startedParty = startedParty ?? now
        setMode(.running, "Ожидаю подтверждение курсора · Ctrl+Option+S — аварийная остановка")
        neuralRunner.publish(latestObserved, render: renderBrain)
        neuralRunner.start(brain, generation: stateID) { [weak self] in self?.applyNeural($0) }
    }

    private func finishRound(at now: Double) {
        guard mode == .running, armed, autoRound.state == .on, let token, let activeProof, let armedPlayer,
              let reply = feed?.continuation(), reply.0 == "dead", reply.2 == activeProof,
              let target, target.active(), mouse?.send(MousePacket(kind:"hold", token:token,time:now)) == true else {
            halt(.ended,"Партия завершена. Запустите новую партию в Safari."); return
        }
        observationRecovery = nil
        pendingRound = RoundContinuation(token: token, proof: activeProof, endedPlayer:armedPlayer, now: now)
        stateID = UUID()
        self.token = nil
        armed = false
        cursorVerified = false
        previousAim = nil
        previousAimTime = nil
        latestObserved = nil
        tracking = false
        validFrames = 0
        if let brain { neuralRunner.stop(brain) }
        storeIncident("game_over")
        setMode(.ended, "Партия завершена. Мышь отпущена. Проверяем кнопку повтора.")
    }

    // Keep the same physical-input veto alive from death through the next arm.
    private func waitForRound(_ now: Double) -> Bool {
        guard var round = pendingRound else { return false }
        let channel = feed?.read()
        guard autoRound.state == .on, now < round.deadline, let target,
              channel?.hidden != true, channel?.proof.map({ $0 != round.proof }) != true,
              target.active(), mouse?.send(MousePacket(kind:"hold",token:round.token,time:now)) == true else {
            halt(.paused,"Автоповтор отменён. Проверьте окно, связь и кнопку повтора."); return true
        }
        let reply = feed?.continuation()
        if reply?.0 == "live", let world = channel?.world, round.acceptsNewPlayer(world.value) {
            round.missingSince = nil
            pendingRound = round
            if mode == .ended { requestPlay(newParty:true, continuation:true) }
            return false
        }
        if reply?.0 == "live", !round.sent {
            halt(.paused,"В Safari вручную начата новая партия. Автоповтор отменён."); return true
        }
        guard let reply, reply.2 == round.proof, mode == .ended,
              reply.0 == "idle" || reply.0 == "dead" else {
            round.clearButtonEvidence()
            let start = round.missingSince ?? now
            round.missingSince = start
            pendingRound = round
            if now - start >= ObservationRecovery.timeout {
                halt(.paused,"Автоповтор отменён. Нет свежих данных Safari.")
            }
            return true
        }
        round.missingSince = nil
        pendingRound = round
        if !round.sent, let frame = capture.frame() {
            let point = round.confirm(reply.3, frame: frame, target: target, now: now, sentAt: reply.1)
            pendingRound = round
            if let point {
                guard target.active(at:point), mouse?.send(MousePacket(kind:"restart",token:round.token,
                    point:point,time:min(frame.time,reply.1))) == true else {
                    halt(.paused,"Повтор отменён. Кнопка недоступна."); return true
                }
                setMode(.ended,"Кнопка повтора проверена. Ждём ответ мыши.")
            }
        }
        return true
    }

    private func suspendObservation(at now: Double, reason: String, issue: SafariIssue? = nil) {
        guard armed, let token, let target, let activeProof, let armedPlayer, let activeViewport else {
            halt(.paused, reason)
            return
        }
        if observationRecovery == nil {
            observationRecovery = ObservationRecovery(began: now, target: target, proof: activeProof,
                player: armedPlayer, viewport: activeViewport)
            validFrames = 0
            latestObserved = nil
            previousAim = nil
            previousAimTime = nil
            neuralRunner.publish(nil, render: renderBrain)
            incidents.append(IncidentEvent(time:now,kind:"world_rejected",message:reason,safariIssue:issue))
            setMode(.running, "Восстановление связи · " + reason)
        }
        guard let recovery = observationRecovery, now < recovery.began + ObservationRecovery.timeout,
              recovery.target == target,
              mouse?.send(MousePacket(kind:"observe-wait",token:token,time:now)) == true else {
            halt(.paused, "Восстановление связи отменено · " + reason)
            return
        }
    }

    private func tick() {
        if terminating || testingPanel != nil { return }
        let now = monotonic()
        meter.sample(now: now, captured: capture.receivedCount(), running: mode == .running || observingModel)
        scheduleHUD(at: now)
        if now - lastDashboard >= 0.125 {
            lastDashboard = now
            refreshDashboard(at: now)
        }
        logTelemetry(at: now)
        if now - lastGeometryCheck >= 0.25 {
            lastGeometryCheck = now
            reconcileWindow()
        }
        if waitForRound(now) { return }
        let channel = feed?.read()
        if let channel, mode == .running || mode == .countdown {
            if mode == .running {
                if channel.hidden || channel.proof.map({ $0 != activeProof }) == true {
                    halt(.paused, "Игровая вкладка Safari изменилась или скрыта. Подтвердите запуск.")
                    return
                }
                if channel.dead {
                    if RoundContinuation.confirmsDeath(proof:channel.proof,expectedProof:activeProof,
                        endedPlayer:channel.endedPlayer,expectedPlayer:armedPlayer) {
                        finishRound(at: now)
                    } else {
                        halt(.paused, "Не подтверждена завершившаяся партия. [round.identity expected=\(armedPlayer ?? -1) observed=\(String(describing:channel.player)) lifecycle=\(String(describing:channel.endedPlayer)) proof=\(channel.proof == nil ? "missing" : channel.proof == activeProof ? "match" : "mismatch")]")
                    }
                    return
                }
                if let snapshot = channel.world {
                    guard snapshot.value.player == armedPlayer,
                          Array(snapshot.value.camera[3...4]) == activeViewport else {
                        halt(.paused, "Изменился игрок или размер игровой области Safari. Подтвердите запуск.")
                        return
                    }
                    if let recovery = observationRecovery {
                        if let current = target, let token, let observed = latestObserved,
                           recovery.permits(now:now,target:current,world:snapshot,frameTime:observed.frame.time,
                               sequence:observed.scene.worldSequence,sourceTime:observed.scene.worldTime,stableFrames:validFrames) {
                            guard mouse?.send(MousePacket(kind:"observe-resume",token:token,time:now)) == true else {
                                halt(.paused, "Модуль мыши не подтвердил восстановление.")
                                return
                            }
                            motorObservationFloor = observed.frame.time
                            observationRecovery = nil
                            setMode(.running, "Управление активно · связь восстановлена")
                        } else { suspendObservation(at:now, reason:"Ожидаем свежие кадры Safari.") }
                    } else if armed && now - lastHighConfidence > 0.125 {
                        suspendObservation(at:now,reason:"Захват запаздывает.")
                    }
                } else {
                    suspendObservation(at:now,reason:channel.status,issue:channel.issue)
                }
                if mode != .running { return }
            } else if channel.dead || channel.hidden || (channel.world == nil && now >= activationDeadline) {
                halt(channel.dead ? .ended : .paused, "Safari · " + channel.status + ". Подтвердите запуск вручную.")
                return
            } else if let snapshot = channel.world, armedPlayer != snapshot.value.player {
                halt(.paused, "В Safari сменилась партия. Подтвердите запуск.")
                return
            }
        }
        if mode == .countdown {
            let remaining = Int(ceil(startAt - now))
            if remaining > 0 {
                status.stringValue = "Старт через \(remaining) с"
            } else {
                guard let target, let brain else { halt(.paused, "Старт отменён. Область захвата отсутствует."); return }
                let problem = target.inactiveReason()
                if problem != nil, pendingRound == nil, now - lastRaise > 0.5 {
                    lastRaise = now
                    WindowSnapshot.list().first { $0.id == target.id && $0.pid == target.pid }?.raise()
                }
                let age = now - lastHighConfidence
                let readyPose = validFrames >= 3 && age < 0.10 && latestObserved?.scene.tracked == false
                    && latestObserved?.generation == stateID
                if now >= activationDeadline, problem != nil || !readyPose || rebinding {
                    let fresh = capture.frame().map { now - $0.time < 0.16 } == true
                    if !fresh { captureError = true }
                    let missing = !fresh ? "Нет свежего кадра. Повторите захват." :
                        poseIssue ?? (channel == nil ? "Не видна голова. Отметьте её в предпросмотре." : "Ждём стабильные данные Safari.")
                    halt(.paused, "Старт отменён. " + (problem ?? missing) + " [pose frames=\(validFrames) age=\(age)]")
                    return
                }
                if problem == nil, readyPose, !rebinding, channel == nil || channel?.world != nil {
                    armController(target, brain: brain, player: channel?.world?.value.player, now: now)
                }
            }
        }
        if mode == .running {
            if !armed, now > armDeadline {
                halt(.paused, "Модуль мыши не подтвердил запуск. Проверьте разрешения и окно.")
                return
            }
            if channel == nil, now - lastHighConfidence > 0.25 {
                halt(.paused, "Потерян кадр или голова змеи. Проверьте предпросмотр."); return
            }
        }
        if let channel, channel.world == nil {
            if tracking || latestObserved != nil { neuralRunner.publish(nil, render: renderBrain) }
            if showDiagnostic, !previewBusy, let frame = capture.frame(), frame.time > lastSeenTimestamp + 0.1 {
                previewBusy = true; lastSeenTimestamp = frame.time
                queuePreview(frame,nil,stateID)
            }
            tracking = false
            validFrames = 0
            latestObserved = nil
            preview.reading = nil
            return
        }
        guard !busy, !rebinding, !needsRecalibration, target != nil, brain != nil, let vision, let frame = capture.frame(),
              frame.time != lastSample, now - frame.time < 0.16 else { return }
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
                    if self.telemetry != nil, let result {
                        let geometry = IncidentGeometry(frame,result,channel?.world?.value)
                        self.incidents.append(IncidentEvent(time:ready,kind:"world",geometry:geometry))
                    }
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
                guard self.stateID == generation, self.showDiagnostic, let image else { return }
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
        poseIssue = scene?.rejection
        guard let scene else {
            validFrames = 0
            tracking = false
            latestObserved = nil
            if mode == .running || observingModel { neuralRunner.publish(nil, render: renderBrain) }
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
            if mode == .running || observingModel { neuralRunner.publish(nil, render: renderBrain) }
            if mode == .running, feed != nil {
                if scene.rejection?.contains("[marks]") == true || scene.menu {
                    halt(.paused, scene.rejection ?? "Открыто меню игры.")
                    return
                }
                if armed { suspendObservation(at:monotonic(),reason:scene.rejection ?? "Нет проверенного кадра.") }
            } else if mode == .running && (scene.menu || monotonic() - lastHighConfidence > 0.125) {
                halt(.paused, scene.menu ? "Открыто меню игры." : "Голова потеряна. Проверьте игру и подтвердите продолжение.")
            }
        }
        if tracking {
            latestObserved = ObservedFrame(frame: frame, scene: scene, generation: stateID)
            if mode == .running || observingModel { neuralRunner.publish(latestObserved, render: renderBrain) }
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
        guard !terminating, mode == .running, observationRecovery == nil,
              observation.frame.time >= motorObservationFloor, stateID == observation.generation,
              let current = target else { return }
        meter.neuralBatches = output.totalBatches
        meter.simMs = output.totalSimMs
        let frame = observation.frame, scene = observation.scene, reading = output.reading
        let now = monotonic()
        let latencyMs = (now - frame.time) * 1000
        if let feed {
            guard let snapshot = feed.read().world, snapshot.value.proof == activeProof, snapshot.value.player == armedPlayer,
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
                let boost = experimentalBoost.state == .on && reading.experimentalBoost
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
                    incidents.append(IncidentEvent(time:dispatchTime,kind:"dispatch",command:diagnostic.motor))
                    if recentMotor.count > 24 { recentMotor.removeFirst() }
                } else {
                    incidents.append(IncidentEvent(time:dispatchTime,kind:"rejected",message:"mouse IPC"))
                    halt(.paused,"Модуль мыши не принял команду.")
                    return
                }
            }
            lastPreviewAim = (frame.id, CGPoint(x: (aim.x - current.crop.minX) / current.crop.width,
                                               y: (aim.y - current.crop.minY) / current.crop.height))
            if preview.renderedFrame?.id == frame.id { preview.aim = lastPreviewAim?.point }
        } else if armed && mode == .running && scene.head != nil {
            halt(.paused, "Команда вышла за безопасную область или нейронный сигнал потерян.")
            return
        }
        refreshGlow(reading, at: now)
        latestDiagnostic = diagnostic
        if diagnostic.motor != nil {
            observationHistory.append(diagnostic)
            if observationHistory.count > 24 { observationHistory.removeFirst() }
        }
    }

    private func refreshGlow(_ reading: BrainReading, at now: Double) {
        if renderBrain, !reading.glow.isEmpty {
            let start = monotonic()
            let span = runtimeSignposts.beginInterval("Brain view")
            brainView.update(reading.glow, elapsed: lastGlow > 0 ? now - lastGlow : 0)
            runtimeSignposts.endInterval("Brain view", span)
            brainDrawMs = (monotonic() - start) * 1000
            lastGlow = now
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
        settingsPanel.close()
        modelPanel.close()
        let (panel, surface) = makeMouseTestPanel()
        surface.event = { [weak self, weak panel] event in
            guard let panel, self?.testingPanel === panel else { return }
            if event == "down" { self?.testDown = true }
            if event == "up" { self?.testUp = true }
        }
        testingPanel = panel
        showMouseTestPanel(panel)
        testFinishing = false
        testDown = false; testUp = false; testPointer = false; testPhase = 0
        prepareTest(panel, deadline:monotonic()+1.6)
    }

    private func prepareTest(_ panel: NSPanel, deadline: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self,weak panel] in
            guard let self, let panel, self.testingPanel === panel, !self.testFinishing, self.token == nil else { return }
            let row = WindowSnapshot.list().first { $0.id == CGWindowID(panel.windowNumber) && $0.pid == getpid() }
            let safe = row.flatMap { mouseTestTarget($0) }
            let problem = safe?.inactiveReason(test: true)
            if safe == nil || problem != nil || monotonic() < deadline-1.25 {
                if monotonic() >= deadline {
                    let unavailable = row == nil ? "Окно проверки Droslither не видно. [window]"
                        : "Область проверки должна целиком находиться на одном дисплее. [geometry]"
                    self.finishMouseTest(problem ?? unavailable)
                    return
                }
                if NSApp.isActive { panel.orderFront(nil) }
                self.prepareTest(panel,deadline:deadline)
                return
            }
            let token = UUID()
            self.token = token
            self.mouse?.send(MousePacket(kind:"arm",token:token,target:safe,test:true))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self, weak panel] in
                guard let panel, self?.testingPanel === panel, self?.token == token else { return }
                self?.finishMouseTest("Нет ответа защитного таймера.")
            }
        }
    }

    private func sendMouseTest() {
        guard !testFinishing, let panel = testingPanel, let token,
              let row = WindowSnapshot.list().first(where: { $0.id == CGWindowID(panel.windowNumber) }) else { return }
        let point = CGPoint(x: row.bounds.midX, y: row.bounds.midY + 13)
        mouse?.send(MousePacket(kind: "command", token: token, point: point, boost: true, time: monotonic(), test: true))
    }

    private func finishMouseTest(_ detail: String) {
        guard let panel = testingPanel, !testFinishing else { return }
        testFinishing = true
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
                self.setMode(.paused, "Проверка мыши не прошла. \(detail)")
            }
        }
    }

    private var laboratory: LabWindow?
    @objc private func enterLab() {
        guard !terminating, testingPanel == nil, !checkingDisplay, brain != nil else { return }
        halt(.stopped,"Переход в лабораторию. Управление выключено.")
        // One-way switch. Leave no live controller reachable from a lab control.
        shutdown()
        settingsPanel.close()
        modelPanel.close()
        window.orderOut(nil)
        window.delegate = nil
        window.close()
        NotificationCenter.default.removeObserver(self)
        brain = nil
        let lab = LabWindow()
        laboratory = lab
        NSApp.delegate = lab
        lab.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        quit()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        shutdown()
        return .terminateNow
    }

    private func shutdown() {
        guard !terminating else { return }
        terminating = true
        recoveryID = UUID()
        stateID = UUID()
        pendingRound = nil
        feed?.stop()
        timer?.invalidate()
        mouse?.close()
        capture.stop()
        if let brain { neuralRunner.stop(brain) }
        mode = .stopped
        armed = false
        logTelemetry(at: monotonic(), reason: "Приложение завершено.")
        modelQueue.sync {}
        incidents.flush()
        telemetry?.finish(wait: true)
        telemetry = nil
        mouse = nil
        feed = nil
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ value: NSLayoutConstraint.Priority) {
        priority = value
        isActive = true
    }
}
