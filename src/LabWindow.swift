import AppKit
import simd

@MainActor
final class ArenaView: NSView {
    var plant: LabPlant?
    var trail = [Vec]()
    var last: LabTrace?
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed:0.035,green:0.07,blue:0.095,alpha:1).setFill()
        bounds.fill()
        guard let plant else { return }
        let band: CGFloat = plant.config.retina ? 74 : 0
        let scale = Float(min(bounds.width,bounds.height-band))/32
        func point(_ p: Vec) -> CGPoint {
            let v = (p-plant.position)*scale
            return CGPoint(x:bounds.midX + CGFloat(v.x), y:bounds.midY - band/2 + CGFloat(v.y))
        }
        func circle(_ center: Vec, _ radius: Float) -> NSBezierPath {
            let p = point(center), r = CGFloat(radius*scale)
            return NSBezierPath(ovalIn:NSRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))
        }
        func line(_ a: Vec,_ b: Vec,_ color:NSColor,_ width:CGFloat) {
            let path = NSBezierPath()
            path.move(to:point(a)); path.line(to:point(b)); path.lineWidth = width
            color.setStroke(); path.stroke()
        }
        let pos = plant.position
        let field = circle(pos,15)
        NSColor.darkGray.setStroke()
        field.stroke()
        NSGraphicsContext.saveGraphicsState()
        field.addClip()
        if let n = plant.wallNormal {
            let tangent = Vec(-n.y,n.x)
            line(n*plant.wallOffset-tangent*20,n*plant.wallOffset+tangent*20,.systemRed,3)
        }
        if let start = trail.first {
            let path = NSBezierPath()
            path.move(to:point(start))
            for p in trail.dropFirst() { path.line(to:point(p)) }
            NSColor.systemTeal.setStroke(); path.lineWidth = 1.8; path.stroke()
        }
        for item in plant.discs {
            (item.collectible ? NSColor.systemGreen : NSColor.systemOrange).setFill()
            circle(item.center,item.radius).fill()
        }
        if let sample = last {
            let v = Vec(cos(sample.bearing),sin(sample.bearing))
            line(pos,pos+v*4,.systemPink,2)
            for patch in sample.sensory {
                let a = patch.angle+sample.headingBefore
                let dir = Vec(cos(a),sin(a))
                let color: NSColor = (patch.expansion ?? 0) > 0.1 ? .systemOrange : .systemCyan
                line(pos+dir*13.8,pos+dir*14.8,color,2)
            }
        }
        NSColor.white.setFill()
        circle(pos,0.5).fill()
        line(pos,pos+plant.forward*3,.white,1.8)
        NSGraphicsContext.restoreGraphicsState()
        if band > 0 {
            let mid = bounds.height-29
            NSColor.darkGray.setFill()
            CGRect(x:0,y:mid,width:bounds.width,height:1).fill()
            CGRect(x:bounds.midX,y:mid-27,width:1,height:54).fill()
            for patch in last?.sensory ?? [] {
                guard let span = patch.span, let elevation = patch.elevation else { continue }
                let w = CGFloat(span/(2*Float.pi))*bounds.width
                let h = min(52, max(2, CGFloat(elevation)*45))
                let x = bounds.midX + CGFloat(patch.angle/(2*Float.pi))*bounds.width
                let color: NSColor = (patch.expansion ?? 0) > 0.1 ? .systemOrange : .systemCyan
                color.withAlphaComponent(CGFloat(patch.contrast)).setFill()
                for offset in [-bounds.width,0,bounds.width] {
                    CGRect(x:x+offset-w/2,y:mid-h/2,width:w,height:h).fill()
                }
            }
            let style: [NSAttributedString.Key:Any] = [.foregroundColor:NSColor.white,.font:NSFont.systemFont(ofSize:11)]
            for (text, alignment) in [("Панорама · −180°",CGFloat(0)),("0°",0.5),("+180°",1)] {
                let label = text as NSString
                let x = 8 + alignment * (bounds.width - 16 - label.size(withAttributes:style).width)
                label.draw(at:CGPoint(x:x,y:bounds.height-band),withAttributes:style)
            }
        }
    }
}

// Standalone entry point. This delegate has no capture, browser or input helper.
@MainActor
final class LabWindow: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1110,height:800),
        styleMask:[.titled,.resizable,.closable,.miniaturizable], backing:.buffered,defer:false)
    private let arena = ArenaView()
    private let model = BrainView()
    private let plot = ResearchPlot()
    private let scene = NSPopUpButton(), mode = NSPopUpButton()
    private let body = NSPopUpButton(), decoder = NSPopUpButton()
    private let profile = NSPopUpButton(), stimulus = NSPopUpButton(), inspect = NSPopUpButton()
    private let detail = NSTextField(labelWithString:"Выберите группу · значения слева / справа")
    private var selectedTrace: LabTrace?
    private let save = NSButton(title:"Сохранить опыт…",target:nil,action:nil)
    private var completed: LabSummary?
    private let openLoop = NSButton(checkboxWithTitle:"Разомкнутый контур",target:nil,action:nil)
    private let mirror = NSButton(checkboxWithTitle:"Отразить",target:nil,action:nil)
    private let play = NSButton(title:"Старт",target:nil,action:nil)
    private let reset = NSButton(title:"Сброс",target:nil,action:nil)
    private let status = NSTextField(labelWithString:"Загрузка модели…")
    private let rates = NSTextField(labelWithString:"Слева / справа · Гц")
    private let fields = ["4.25","60","3000","4.5","1.1","1","3","1","3000","3.2"].map { NSTextField(string:$0) }
    private var groupNames = [String]()
    private var simulation: LabExperiment?
    private var timer: Timer?
    private var active = false, busy = false
    private var generation = 0
    private let queue = DispatchQueue(label:"local.droslither.lab",qos:.userInitiated)
    private var inspectRun: Bool { CommandLine.arguments.contains("--lab-ui-check") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let app = NSMenuItem()
        let submenu = NSMenu()
        submenu.addItem(withTitle:"Завершить Droslither",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        app.submenu = submenu; menu.addItem(app); NSApp.mainMenu = menu
        window.title = "Droslither · Лаборатория · системное управление отключено"
        window.minSize = CGSize(width:990,height:760)
        window.delegate = self
        window.isReleasedWhenClosed = false
        scene.addItems(withTitles:LabScene.allCases.map(\.title))
        scene.selectItem(at:3)
        body.addItems(withTitles:["Змея · постоянная скорость","Ходьба · торможение DNp09"])
        decoder.addItems(withTitles:["Направление","Угловая скорость","Импульс поворота"])
        save.isEnabled = false
        save.target = self; save.action = #selector(exportResult)
        let dynamics = Dashboard.row([body,decoder,NSView(),save])
        mode.addItems(withTitles:["Исходный кодировщик","Зрительные признаки","Исходный · разные фазы","Зрение · разные фазы","Панорама 2,5D","Панорама · разные фазы"])
        mode.addItems(withTitles:["Края · опыт","Панорама · края","Общий · игра"])
        profile.addItems(withTitles:["Динамика 0.8","Интеграция · опыт","Только масштаб · опыт"])
        stimulus.addItems(withTitles:["Ритм","Случайные импульсы","Добавка к напряжению","Случайная добавка"])
        inspect.addItems(withTitles:["LC10a","LPLC2","DNa12","DNp01","DNa01","DNa02","DNg13","DNp09"])
        detail.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        inspect.target = self; inspect.action = #selector(refreshDetail)
        let protocolRow = Dashboard.row([profile,stimulus,inspect,NSView()])
        if inspectRun { mode.selectItem(at:4); profile.selectItem(at:1) }
        for control in [profile,stimulus,scene,mode,body,decoder,openLoop,mirror,reset] as [NSControl] {
            control.target = self; control.action = #selector(restart)
        }
        play.target = self; play.action = #selector(toggle)
        play.isEnabled = false; play.keyEquivalent = " "
        let actions = Dashboard.row([play,reset,scene,mode,openLoop,mirror])
        let names = ["Скорость, ш/с","Задержка, мс","Опыт, мс","Вперёд, ш","Вбок, ш","Размер, ×","Стимул, ш/с","Зерно","Показ, мс","Курс, рад/с"]
        let limits = ["0–12","0–500","20–60000","1–24","0–15","0,25–4","0–12","0–1000000","20–60000","0,1–12"]
        let inputs = zip(names.indices,fields).map { i,field -> NSView in
            let label = NSTextField(labelWithString:names[i])
            label.font = .systemFont(ofSize:11)
            field.toolTip = limits[i]+" · изменения после сброса"
            field.setAccessibilityLabel(names[i])
            let stack = Dashboard.column([label,field])
            field.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive = true
            return stack
        }
        let parameters = Dashboard.row(inputs,equally:true)
        let views = Dashboard.row([arena,model],equally:true)
        views.alignment = .height
        plot.series = [
            ("LC10a · П − Л","Гц",-120...120,.systemGreen),("LPLC2 · П − Л","Гц",-140...140,.systemOrange),
            ("DNa12 · П − Л","Гц",-250...250,.systemTeal),("DNp01 · П − Л","Гц",-250...250,.systemBlue),
            ("Поворот","",-1...1,.systemPink)]
        plot.trackLabel = "Контур / запрос разгона"
        plot.heightAnchor.constraint(equalToConstant:224).isActive = true
        let legend = NSTextField(labelWithString:"ш — ширина тела · белый — курс, розовый — команда · край поля зрения — стимулы, оранжевый — расширение · шаг 20 мс")
        legend.font = .systemFont(ofSize:12)
        for label in [status,rates] { label.font = .monospacedDigitSystemFont(ofSize:13,weight:.medium) }
        let children: [NSView] = [actions,dynamics,protocolRow,parameters,status,views,legend,rates,detail,plot]
        let layout = Dashboard.column(children,spacing:8)
        layout.edgeInsets = NSEdgeInsets(top:14,left:16,bottom:12,right:16)
        for v in children { v.widthAnchor.constraint(equalTo:layout.widthAnchor,constant:-32).isActive = true }
        window.contentView = layout
        window.setContentSize(CGSize(width:1110,height:810))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        queue.async {
            let result = Result { () -> LabExperiment in
                let lab = try LabExperiment(config:LabConfig())
                lab.keepCollision = true
                return lab
            }
            DispatchQueue.main.async {
                switch result {
                case .success(let lab):
                    let settings = lab.brain.settings
                    let names = [settings.foodType,settings.threatType,settings.turnType,settings.escapeType]
                    self.groupNames = names
                    for index in names.indices { self.plot.series[index].0 = names[index] + " · П − Л" }
                    self.simulation = lab; self.model.configure(lab.brain.cloud); self.restart()
                case .failure(let error): self.status.stringValue = error.localizedDescription
                }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval:0.02,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pulse() }
        }
    }

    @objc private func exportResult() {
        guard let completed else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Droslither-\(completed.trial).jsonl"
        panel.beginSheetModal(for:window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                var data = try JSONEncoder().encode(completed)
                data.append(10)
                try data.write(to:url, options:.atomic)
            } catch { self?.status.stringValue = "Не удалось сохранить результаты." }
        }
    }

    @objc private func refreshDetail() {
        guard let t = selectedTrace, let name = inspect.titleOfSelectedItem,
              let d = t.state[name], let rates = t.populationsHz[name] else {
            detail.stringValue = "Нет данных"
            return
        }
        var label = String(format:"%@ · %.1f/%.1f Гц   Импульсы %.0f/%.0f за 20 мс   V %.1f/%.1f мВ   g %.1f/%.1f мВ",name,rates[0],rates[1],d[0],d[6],d[3],d[9],d[4],d[10])
        if let i = groupNames.prefix(2).firstIndex(of:name) {
            label += String(format:"   Запрос %.1f/%.1f → %.1f/%.1f Гц",t.requestedHz[i].x,t.requestedHz[i].y,t.appliedHz[i].x,t.appliedHz[i].y)
        }
        detail.stringValue = label
    }

    @objc private func restart() {
        guard let simulation else { return }
        active = false; generation += 1
        selectedTrace = nil; refreshDetail()
        completed = nil; save.isEnabled = false
        play.title = "Старт"; play.isEnabled = false
        model.resetActivity(); model.setPhase("Ожидание")
        rates.stringValue = "Слева / справа · Гц"
        plot.samples = []
        arena.plant = nil; arena.last = nil; arena.needsDisplay = true
        let v = fields.map { $0.stringValue.replacingOccurrences(of:",",with:".") }
        var c = LabConfig()
        c.scene = LabScene.allCases[scene.indexOfSelectedItem]
        c.openLoop = openLoop.state == .on; c.mirror = mirror.state == .on
        let selection = mode.indexOfSelectedItem
        c.dynamics = ["legacy","exact","scale"][profile.indexOfSelectedItem]
        c.input = ["periodic","random","additive","additive-random"][stimulus.indexOfSelectedItem]
        c.shared = selection == 8
        c.coherent = selection == 6 || selection == 7
        c.retina = [4,5,7].contains(selection)
        c.visual = c.coherent || c.retina || selection == 1 || selection == 3
        c.spread = [2,3,5].contains(selection)
        c.body = body.indexOfSelectedItem == 1 ? .walk : .snake
        c.brake = c.body == .walk ? .dnp09 : .none
        c.decoder = [LabDecoder.bearing,.velocity,.transient][decoder.indexOfSelectedItem]
        c.speed = Float(v[0]) ?? -1; c.delayMs = Int(v[1]) ?? -1; c.durationMs = Int(v[2]) ?? -1
        c.distance = Float(v[3]) ?? -1; c.offset = Float(v[4]) ?? -1; c.size = Float(v[5]) ?? -1
        c.stimulusSpeed = Float(v[6]) ?? -1; c.seed = Int(v[7]) ?? -1
        c.exposureMs = Int(v[8]) ?? -1; c.maxTurn = Float(v[9]) ?? -1
        do { try c.validate() } catch { status.stringValue = error.localizedDescription; return }
        let config = c
        let ticket = generation
        queue.async {
            do {
                try simulation.reset(config)
                DispatchQueue.main.async {
                    guard self.generation == ticket else { return }
                    self.status.stringValue = "Готово · параметры применяются при сбросе · мышь отключена"
                    self.play.isEnabled = true
                    if self.inspectRun && ticket == 1 { self.toggle() }
                }
            }
            catch {
                DispatchQueue.main.async {
                    guard self.generation == ticket else { return }
                    self.active = false; self.play.isEnabled = false; self.status.stringValue = error.localizedDescription
                }
            }
        }
        plot.duration = max(1,Double(c.durationMs)*0.001)
        arena.plant = LabPlant(c); arena.last = nil; arena.trail = [.zero]; arena.needsDisplay = true
        status.stringValue = "Сброс модели…"
    }

    @objc private func toggle() {
        guard play.isEnabled else { return }
        active.toggle(); refreshDetail()
        play.title = active ? "Пауза" : "Продолжить"
        model.setPhase(active ? "Эксперимент" : "Пауза")
    }

    private func pulse() {
        guard active, !busy, let simulation else { return }
        let ticket = generation
        busy = true
        queue.async {
            let result = Result { try simulation.step(render:simulation.plant.elapsed % 60 == 0) }
            DispatchQueue.main.async {
                self.busy = false
                guard ticket == self.generation else { return }
                switch result {
                case .success(let value): self.display(value)
                case .failure(let error):
                    self.active = false; self.play.isEnabled = false; self.status.stringValue = error.localizedDescription
                }
            }
        }
    }

    private func display(_ frame: LabFrame) {
        let t = frame.trace, p = frame.plant
        arena.plant = p; arena.last = t; arena.trail.append(p.position); arena.needsDisplay = true
        if !frame.glow.isEmpty { model.update(frame.glow,elapsed:0.06) }
        let groups = [t.measuredHz[0],t.measuredHz[1],t.turnHz,t.escapeHz]
        let values: [Double?] = groups.map { Double($0.y-$0.x) } + [Double(t.steering)]
        plot.samples.append(ResearchSample(time:Double(t.ms)/1000,values:values,engaged:!p.config.openLoop,worldFresh:t.boostRequested))
        selectedTrace = t
        if t.ms % 100 == 0 || p.done || !active {
            refreshDetail()
            let state = p.collision == "wall" ? "Контакт с границей" : p.collision != nil ? "Столкновение" : p.done ? "Завершено" : "Опыт"
            status.stringValue = String(format:"%@ · %d мс   Собрано %d   Курс %.2f рад   Поворот %+.2f   %.2f ш/с   Metal %.1f мс",state,t.ms,t.collected,t.headingAfter,t.steering,t.actualSpeed,t.metalMs)
            rates.stringValue = zip(groupNames,groups).map {
                String(format:"%@  %.1f / %.1f", $0.0,$0.1.x,$0.1.y)
            }.joined(separator:"     ") + "   Гц · Л / П"
        }
        if p.done { completed = frame.result; save.isEnabled = completed != nil; active = false; play.title = "Старт"; play.isEnabled = false; model.setPhase("Опыт завершён") }
        if inspectRun && t.ms == 600 {
            toggle()
            window.contentView?.layoutSubtreeIfNeeded()
            print("Lab UI: paused at 600 ms; world=\(arena.bounds.size) brain=\(model.bounds.size) history=\(plot.samples.count)")
            if let content = window.contentView, let path = ProcessInfo.processInfo.environment["LAB_IMAGE"],
               let rep = content.bitmapImageRepForCachingDisplay(in:content.bounds) {
                content.cacheDisplay(in:content.bounds,to:rep)
                try? rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:path))
            }
            scene.selectItem(at:1); restart()
            guard arena.bounds.width > 250, model.bounds.height > 150, !active, plot.samples.isEmpty else { exit(1) }
            NSApp.terminate(nil)
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { timer?.invalidate() }
}
