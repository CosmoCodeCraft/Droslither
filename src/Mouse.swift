import AppKit
import ApplicationServices
import os
import Carbon
import CoreGraphics
import QuartzCore

func monotonic() -> Double { CACurrentMediaTime() }

struct WindowSnapshot {
    let id: CGWindowID
    let pid: pid_t
    let bounds: CGRect
    let layer: Int
    let title: String
    let owner: String

    var usableWindow: Bool { layer == 0 && bounds.width >= 160 && bounds.height >= 120 }

    static func foregroundPID() -> pid_t? {
        if AXIsProcessTrusted() {
            var value: CFTypeRef?
            let system = AXUIElementCreateSystemWide()
            _ = AXUIElementSetMessagingTimeout(system, 0.035)
            if AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &value) == .success,
               let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
                var result: pid_t = 0
                if AXUIElementGetPid(value as! AXUIElement, &result) == .success { return result }
            }
        }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    func raise() {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.035)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXWindowsAttribute as CFString, &value) == .success,
              let elements = value as? [AXUIElement] else { return }
        let matching = elements.filter { element in
            var position: CFTypeRef?, size: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
                  AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
                  let position, CFGetTypeID(position) == AXValueGetTypeID(),
                  let size, CFGetTypeID(size) == AXValueGetTypeID() else { return false }
            var point = CGPoint.zero
            var dimensions = CGSize.zero
            return AXValueGetValue(position as! AXValue, .cgPoint, &point)
                && AXValueGetValue(size as! AXValue, .cgSize, &dimensions)
                && CGRect(origin: point, size: dimensions) == bounds
        }
        if matching.count == 1 { AXUIElementPerformAction(matching[0], kAXRaiseAction as CFString) }
    }

    static func list(visibleOnly: Bool = true) -> [Self] {
        let options: CGWindowListOption = visibleOnly ? [.optionOnScreenOnly, .excludeDesktopElements] : [.excludeDesktopElements]
        let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        return info.compactMap { row in
            guard let id = row[kCGWindowNumber as String] as? UInt32,
                  let pid = row[kCGWindowOwnerPID as String] as? Int32,
                  let raw = row[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: raw as CFDictionary),
                  let layer = row[kCGWindowLayer as String] as? Int,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0.08 else { return nil }
            return Self(id: id, pid: pid, bounds: rect, layer: layer,
                        title: row[kCGWindowName as String] as? String ?? "",
                        owner: row[kCGWindowOwnerName as String] as? String ?? "")
        }
    }
}

struct Target: Codable, Equatable {
    let id: CGWindowID
    let pid: pid_t
    let window, crop, displayBounds: CGRect
    let display: CGDirectDisplayID
    let displayPixels: CGSize
    let inset: Double
    let title: String

    var safe: CGRect { crop.insetBy(dx: inset, dy: inset) }

    static func make(window: WindowSnapshot, crop: CGRect, inset: Double) -> Self? {
        guard window.bounds.contains(crop), crop.width >= 160, crop.height >= 120 else { return nil }
        for screen in NSScreen.screens {
            guard let display = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
            else { continue }
            let bounds = CGDisplayBounds(display)
            let usable = screen.visibleFrame
            let usableQuartz = CGRect(x: usable.minX, y: bounds.minY + screen.frame.maxY - usable.maxY,
                                     width: usable.width, height: usable.height)
            guard usableQuartz.insetBy(dx: 2, dy: 2).contains(crop) else { continue }
            return Self(id: window.id, pid: window.pid, window: window.bounds, crop: crop,
                        displayBounds: bounds, display: display,
                        displayPixels: Self.pixels(display), inset: inset, title: window.title)
        }
        return nil
    }

    static func pixels(_ display: CGDirectDisplayID) -> CGSize {
        guard let mode = CGDisplayCopyDisplayMode(display) else { return .zero }
        return CGSize(width: mode.pixelWidth, height: mode.pixelHeight)
    }

    func active(at point: CGPoint? = nil, test: Bool = false) -> Bool {
        inactiveReason(at: point, test: test) == nil
    }

    func inactiveReason(at point: CGPoint? = nil, test: Bool = false) -> String? {
        let foreground = WindowSnapshot.foregroundPID()
        guard foreground == pid else {
            let guidance = test ? "Вернитесь к окну проверки Droslither." : "Вернитесь к выбранному окну Safari."
            return "Целевое приложение не на переднем плане. \(guidance) [focus expected=\(pid) actual=\(foreground ?? -1)]"
        }
        guard CGDisplayIsActive(display) != 0, CGDisplayBounds(display) == displayBounds,
              Self.pixels(display) == displayPixels else {
            let guidance = test ? "Повторите проверку мыши." : "Проверьте калибровку."
            return "Изменились параметры дисплея. \(guidance) [display id=\(display)]"
        }
        return windowRejection(in: WindowSnapshot.list(), at: point, test: test)
    }

    func windowRejection(in windows: [WindowSnapshot], at point: CGPoint? = nil, test: Bool = false) -> String? {
        let name = test ? "окна проверки Droslither" : "окна Safari"
        let retry = test ? "Повторите проверку мыши." : "Проверьте область игры."
        guard let current = windows.first(where: { $0.id == id && $0.pid == pid }) else {
            return "Окно не видно на экране. \(retry) [window ID=\(id) PID=\(pid) not on screen]"
        }
        guard current.layer == 0 else {
            return "Недопустимый уровень \(name). \(retry) [level expected=0 actual=\(current.layer)]"
        }
        guard current.bounds.width >= 160, current.bounds.height >= 120, current.bounds == window else {
            return "Изменилась геометрия \(name). \(retry) [geometry expected=\(window) actual=\(current.bounds)]"
        }
        if !title.isEmpty, !current.title.isEmpty, current.title != title {
            return test ? "Изменился заголовок окна проверки Droslither. \(retry) [title changed for window \(id)]"
                        : "Изменилась вкладка Safari. Вернитесь к игровой вкладке. [title changed for window \(id)]"
        }
        let check = point ?? CGPoint(x: safe.midX, y: safe.midY)
        guard permits(check) else {
            let area = test ? "окна проверки" : "игровой области"
            return "Команда за пределами \(area). [point outside safe crop]"
        }
        let covering = windows.first { candidate in
            guard candidate.layer >= 0 && candidate.bounds.contains(check) else { return false }
            let backdrop = candidate.owner == "Dock" && candidate.layer != 0
                && candidate.bounds.contains(displayBounds.insetBy(dx: 2, dy: 2))
            // WindowServer can list the hardware cursor sprite directly above our
            // last command. Never exempt a process, arbitrary high layers or a fixed ID.
            let cursor = candidate.owner == "Window Server"
                && candidate.layer == CGWindowLevelForKey(.cursorWindow)
                && candidate.bounds.width <= 128 && candidate.bounds.height <= 128
            return !backdrop && !cursor
        }
        guard covering?.id == id else {
            return "Точка внутри \(name) перекрыта. Освободите её. [occlusion expected=\(id) actual=\(covering?.id ?? 0) owner=\(covering?.owner ?? "-") layer=\(covering?.layer ?? -1) rect=\(covering?.bounds ?? .zero)]"
        }
        return nil
    }

    func translated(to current: WindowSnapshot) -> Target? {
        guard current.id == id, current.pid == pid, current.usableWindow,
              abs(current.bounds.width - window.width) <= 3, abs(current.bounds.height - window.height) <= 3,
              title.isEmpty || current.title.isEmpty || current.title == title else { return nil }
        var shifted = crop.offsetBy(dx: current.bounds.minX - window.minX, dy: current.bounds.minY - window.minY)
        // Keep the old margins. Never expand the authorized region for a small resize.
        shifted.size.width += min(0, current.bounds.width - window.width)
        shifted.size.height += min(0, current.bounds.height - window.height)
        guard let next = Target.make(window: current, crop: shifted, inset: inset),
              next.display == display, next.displayPixels == displayPixels,
              next.displayBounds == displayBounds else { return nil }
        return next
    }

    func permits(_ point: CGPoint) -> Bool {
        point.x.isFinite && point.y.isFinite && point.x > safe.minX && point.x < safe.maxX
            && point.y > safe.minY && point.y < safe.maxY
    }
}

struct MousePacket: Codable {
    let kind: String
    var token: UUID? = nil
    var target: Target? = nil
    var point: CGPoint? = nil
    var boost: Bool = false
    var time: Double = 0
    var test: Bool = false
    var commandID: Int? = nil
    var continuation: UUID? = nil
}

struct MouseNotice: Codable {
    let kind: String
    var detail: String = ""
    var point: CGPoint? = nil
    var time: Double = 0
    var listening = false
    var posting = false
    var commands = 0
    var cursorVerified = false
    var token: UUID? = nil
    var commandID: Int? = nil
    var postedAt: Double? = nil
}

private let eventMarker: Int64 = 0x44524F534C495448

private struct MouseGate {
    static let freshness: Double = 0.16
    var token: UUID?
    var last: Double = 0

    mutating func arm(_ new: UUID, at now: Double) { token = new; last = now }
    mutating func stop() { token = nil }

    func allows(_ packet: MousePacket, at now: Double) -> Bool {
        guard let token, packet.token == token else { return false }
        return now >= packet.time && now - packet.time < Self.freshness
    }

    func expired(at now: Double) -> Bool { token != nil && now - last >= Self.freshness }
}

final class MouseGuard {
    private let logger = Logger(subsystem: "local.droslither.app", category: "mouse")
    private var gate = MouseGate()
    private var target: Target?
    private var heldAt: CGPoint?
    private var test = false
    private var waiting = false
    private var observationDeadline: Double?
    private var clicked = false
    private var tap: CFMachPort?
    private let source = CGEventSource(stateID: .privateState)
    private var lastLeftDown: Double = 0
    private var lastCommandPoint: CGPoint?
    private var lastCommandID: Int?
    private var lastPostedAt: Double?
    private var commands = 0
    private var lastReport = 0.0
    private var pointerConfirmed = false

    private func notice(_ kind: String, _ detail: String = "", point: CGPoint? = nil, session: UUID? = nil) {
        let value = MouseNotice(kind: kind, detail: detail, point: point, time: monotonic(),
                                listening: tap != nil, posting: CGPreflightPostEventAccess(),
                                commands: commands, cursorVerified: pointerConfirmed, token: session ?? gate.token,
                                commandID: kind == "command" ? lastCommandID : nil,
                                postedAt: kind == "command" ? lastPostedAt : nil)
        if let data = try? JSONEncoder().encode(value), let line = String(data: data, encoding: .utf8) {
            print(line)
            fflush(stdout)
        }
    }

    private func post(_ type: CGEventType, _ point: CGPoint, releaseTo pid: pid_t? = nil) -> Bool {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                  mouseCursorPosition: point, mouseButton: .left) else { return false }
        event.setIntegerValueField(.eventSourceUserData, value: eventMarker)
        event.setIntegerValueField(.mouseEventClickState, value: type == .leftMouseDown || type == .leftMouseUp ? 1 : 0)
        if let pid { event.postToPid(pid) } else { event.post(tap: .cgSessionEventTap) }
        return true
    }

    private func release() {
        guard let heldAt, let target else { return }
        self.heldAt = nil
        let cursor = CGEvent(source: nil)?.location
        if let cursor, target.active(at: cursor, test: test),
           !CGEventSource.buttonState(.hidSystemState, button: .left) {
            _ = post(.leftMouseUp, cursor)
        } else {
            // Release the original receiver without posting a global pointer move or click.
            _ = post(.leftMouseUp, heldAt, releaseTo: target.pid)
        }
        if test { notice("test-up", point: heldAt) }
    }

    private func stop(_ reason: String, announce: Bool = true) {
        let ended = gate.token
        waiting = false
        observationDeadline = nil
        clicked = false
        gate.stop()
        release()
        target = nil
        if announce, let ended {
            if !test { logger.notice("Game controller paused after \(self.commands) commands: \(reason, privacy: .public)") }
            notice("paused", reason, session: ended)
        }
        test = false
        lastCommandPoint = nil
        pointerConfirmed = false
    }

    private func tick() {
        guard let target else { return }
        let tickTime = monotonic()
        if let observationDeadline, tickTime >= observationDeadline {
            stop("Время восстановления связи истекло.")
            return
        }
        if gate.expired(at: tickTime) { stop("Watchdog: истёк срок команды."); return }
        if let problem = target.inactiveReason(test: test) { stop(problem); return }
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { stop("Системный монитор ввода отключён."); return }
        let now = monotonic()
        if let lastCommandPoint, let cursor = CGEvent(source: nil)?.location,
           hypot(cursor.x - lastCommandPoint.x, cursor.y - lastCommandPoint.y) <= 3,
           now - lastReport > 0.25 {
            if !pointerConfirmed, !test {
                logger.notice("Game controller verified the actual cursor position")
            }
            pointerConfirmed = true
            lastReport = now
            notice("command")
        }
    }

    private func receive(_ input: MousePacket) {
        let now = monotonic()
        switch input.kind {
        case "observe-wait", "observe-resume":
            guard !test, !waiting, let target, !gate.expired(at: now), gate.allows(input, at: now),
                  let tap, CGEvent.tapIsEnabled(tap: tap), CGPreflightPostEventAccess(),
                  target.active() else { stop("Восстановление отменено. Проверьте окно и управление."); return }
            if input.kind == "observe-wait" {
                if observationDeadline == nil {
                    observationDeadline = now + ObservationRecovery.timeout
                    release()
                    lastCommandPoint = nil
                }
                guard let observationDeadline, now < observationDeadline else { stop("Время восстановления связи истекло."); return }
            } else {
                guard let observationDeadline, now < observationDeadline else { stop("Восстановление не подтверждено."); return }
                self.observationDeadline = nil
            }
            guard gate.allows(input, at: monotonic()), !gate.expired(at: monotonic()) else {
                stop("Команда восстановления устарела."); return
            }
            gate.last = now
        case "hold", "restart":
            guard !test, let target, !gate.expired(at: now), gate.allows(input, at: now),
                  let tap, CGEvent.tapIsEnabled(tap: tap), CGPreflightPostEventAccess(),
                  target.active(at: input.point), !CGEventSource.buttonState(.hidSystemState, button: .left)
            else { stop("Продолжение отменено. Проверьте окно и управление."); return }
            if input.kind == "hold" {
                if !waiting { release(); lastCommandPoint = nil; observationDeadline = nil; waiting = true }
                gate.last = now
            } else {
                guard waiting, !clicked, let point = input.point, target.permits(point),
                      gate.allows(input, at: monotonic()), !gate.expired(at: monotonic()),
                      CGWarpMouseCursorPosition(point) == .success, post(.mouseMoved, point),
                      target.active(at: point), gate.allows(input, at: monotonic()),
                      !gate.expired(at: monotonic()), !CGEventSource.buttonState(.hidSystemState, button: .left),
                      post(.leftMouseDown, point) else { stop("Кнопка повтора недоступна."); return }
                clicked = true
                heldAt = point
                release()
                notice("clicked")
            }
        case "arm":
            if let previous = input.continuation {
                guard waiting, clicked, gate.token == previous, input.target == target,
                      !gate.expired(at: now) else {
                    stop("Продолжение отозвано.")
                    notice("paused", "Продолжение отозвано.", session: input.token)
                    return
                }
            }
            stop("", announce: false)
            guard let candidate = input.target, let token = input.token, let tap,
                  CGEvent.tapIsEnabled(tap: tap), CGPreflightPostEventAccess() else {
                notice("paused", "macOS не разрешила события мыши или системный монитор отключён.", session: input.token)
                return
            }
            guard input.test == (candidate.pid == getppid()) else {
                notice("paused", "Процесс окна не соответствует режиму проверки.", session: input.token)
                return
            }
            guard now - lastLeftDown > 0.20, !CGEventSource.buttonState(.hidSystemState, button: .left) else {
                notice("paused", "Физическая кнопка мыши нажата. Отпустите её и повторите.", session: input.token)
                return
            }
            if let problem = candidate.inactiveReason(test: input.test) {
                logger.notice("Arm rejected: \(problem, privacy: .public)")
                notice("paused", problem, session: input.token)
                return
            }
            target = candidate
            test = input.test
            commands = 0
            lastReport = 0
            gate.arm(token, at: now)
            if !test { logger.notice("Game controller armed") }
            notice("armed", test ? "test" : "")
        case "command":
            guard !waiting, observationDeadline == nil, let target, gate.allows(input, at: now), let point = input.point else { return }
            if gate.expired(at: now) { stop("Watchdog: истёк срок команды."); return }
            if let problem = target.inactiveReason(at: point, test: test) { stop(problem); return }
            guard heldAt != nil || !CGEventSource.buttonState(.hidSystemState, button: .left) else {
                stop("Ручное управление мышью.")
                return
            }
            // WindowServer/AX queries can consume the rest of the freshness budget.
            let checked = monotonic()
            guard gate.allows(input, at: checked), !gate.expired(at: checked) else {
                stop("Команда устарела во время проверки окна."); return
            }
            // Warping updates the system pointer. Publish a separate, tagged event
            // because the warp alone does not send a mouse-move event to the game.
            guard CGWarpMouseCursorPosition(point) == .success,
                  post(heldAt == nil ? .mouseMoved : .leftMouseDragged, point) else {
                stop("macOS не приняла перемещение курсора.")
                return
            }
            gate.last = checked
            lastCommandPoint = point
            lastCommandID = input.commandID
            lastPostedAt = monotonic()
            commands += 1
            if heldAt != nil { heldAt = point }
            if input.boost && heldAt == nil {
                guard target.active(at: point, test: test), gate.allows(input, at: monotonic()),
                      !gate.expired(at: monotonic()), !CGEventSource.buttonState(.hidSystemState, button: .left),
                      post(.leftMouseDown, point) else { stop("Не удалось нажать кнопку мыши."); return }
                heldAt = point
                if test { notice("test-down", point: point) }
            } else if !input.boost { release() }
        case "pause": stop("Пауза.", announce: false)
        case "quit": stop("Завершение.", announce: false); CFRunLoopStop(CFRunLoopGetMain())
        default: break
        }
    }

    fileprivate func event(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            stop("Системный монитор ввода был отключён.")
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        if event.getIntegerValueField(.eventSourceUserData) == eventMarker { return }
        if type == .keyDown {
            let modifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
            if event.flags.intersection(modifiers) == [.maskControl, .maskAlternate] {
                if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
                switch Int(event.getIntegerValueField(.keyboardEventKeycode)) {
                case kVK_ANSI_P: stop("Горячая клавиша паузы."); notice("pause"); return
                case kVK_ANSI_S: stop("Аварийная остановка."); notice("stop"); return
                case kVK_ANSI_R: notice("resume"); return
                case kVK_ANSI_Q: stop("Завершение."); notice("quit"); return
                case kVK_ANSI_1: notice("corner1", point: CGEvent(source: nil)?.location); return
                case kVK_ANSI_2: notice("corner2", point: CGEvent(source: nil)?.location); return
                case kVK_ANSI_3: notice("head", point: CGEvent(source: nil)?.location); return
                default: break
                }
            }
        }
        if type == .leftMouseDown { lastLeftDown = monotonic() }
        if gate.token != nil { stop("Ручной ввод. Для продолжения нужен явный запуск.") }
    }

    func run() {
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp,
            .scrollWheel, .keyDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                eventsOfInterest: mask, callback: mouseTap, userInfo: context)
        if let tap, let runSource = CFMachPortCreateRunLoopSource(nil, tap, 0) {
            CFRunLoopAddSource(CFRunLoopGetMain(), runSource, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        notice(tap != nil && CGPreflightPostEventAccess() ? "ready" : "permission")
        let watchdog = Timer(timeInterval: 0.025, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(watchdog, forMode: .common)
        DispatchQueue.global().async { [weak self] in
            while let line = readLine() {
                if let packet = try? JSONDecoder().decode(MousePacket.self, from: Data(line.utf8)) {
                    DispatchQueue.main.async { [weak self] in self?.receive(packet) }
                }
            }
            DispatchQueue.main.async { [weak self] in
                self?.stop("Основной процесс отключился.", announce: false)
                CFRunLoopStop(CFRunLoopGetMain())
            }
        }
        CFRunLoopRun()
        watchdog.invalidate()
    }
}

private func mouseTap(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent,
                      _ context: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if let context { Unmanaged<MouseGuard>.fromOpaque(context).takeUnretainedValue().event(type, event) }
    return Unmanaged.passUnretained(event)
}

final class MouseConnection {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()

    init(_ receive: @escaping (MouseNotice) -> Void) throws {
        process.executableURL = Bundle.main.executableURL
        process.arguments = ["--mouse-guard"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        try process.run()
        let fd = input.fileHandleForWriting.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK) }
        let read = output.fileHandleForReading
        DispatchQueue.global().async {
            var pending = Data()
            // availableData returns after a short pipe write without waiting for EOF.
            while true {
                let bytes = read.availableData
                if bytes.isEmpty { break }
                pending.append(bytes)
                while let end = pending.firstIndex(of: 10) {
                    let line = pending.prefix(upTo: end)
                    pending.removeSubrange(...end)
                    if let notice = try? JSONDecoder().decode(MouseNotice.self, from: line) {
                        DispatchQueue.main.async { receive(notice) }
                    }
                }
            }
            DispatchQueue.main.async { receive(MouseNotice(kind: "disconnect")) }
        }
    }

    @discardableResult
    func send(_ message: MousePacket) -> Bool {
        guard process.isRunning, var bytes = try? JSONEncoder().encode(message) else { return false }
        bytes.append(10)
        do { try input.fileHandleForWriting.write(contentsOf: bytes); return true }
        catch { return false }
    }

    func close() {
        send(MousePacket(kind: "quit"))
        try? input.fileHandleForWriting.close()
    }
}

func mouseProbe() throws {
    let token = UUID()
    let point = CGPoint(x: 60, y: 50)
    let rect = CGRect(x: -400, y: -200, width: 800, height: 400)
    let target = Target(id: 1, pid: 23, window: rect, crop: rect, displayBounds: rect, display: 1,
                        displayPixels: rect.size, inset: 20, title: "")
    let selected = WindowSnapshot(id: 1, pid: 23, bounds: rect, layer: 0, title: "", owner: "Safari")
    let sibling = WindowSnapshot(id: 2, pid: 23, bounds: rect.offsetBy(dx: 900, dy: 0), layer: 0, title: "", owner: "Safari")
    let resized = WindowSnapshot(id: 1, pid: 23, bounds: rect.insetBy(dx: 20, dy: 20), layer: 0, title: "", owner: "Safari")
    let raised = WindowSnapshot(id: 1, pid: 23, bounds: rect, layer: 3, title: "", owner: "Safari")
    let occluder = WindowSnapshot(id: 2, pid: 23, bounds: rect, layer: 0, title: "", owner: "Safari")
    let cursor = WindowSnapshot(id: 99, pid: 8, bounds: CGRect(x: -3, y: -3, width: 28, height: 40),
        layer: Int(CGWindowLevelForKey(.cursorWindow)), title: "", owner: "Window Server")
    let overlay = WindowSnapshot(id: 3, pid: 8, bounds: cursor.bounds, layer: cursor.layer, title: "", owner: "Overlay")
    guard target.windowRejection(in: [cursor,selected]) == nil,
          target.windowRejection(in: [overlay,selected])?.contains("owner=Overlay") == true else {
        throw Failure("Cursor and ordinary overlay were not distinguished.")
    }
    for attempt in 0..<10 {
        let order = attempt.isMultiple(of: 2) ? [sibling, selected] : [selected, sibling]
        guard target.windowRejection(in: order) == nil else { throw Failure("Selected-window startup rejected a non-overlapping sibling.") }
    }
    guard target.windowRejection(in: [sibling])?.contains("not on screen") == true,
          target.windowRejection(in: [resized])?.contains("[geometry") == true,
          target.windowRejection(in: [raised])?.contains("[level expected=0 actual=3]") == true,
          target.windowRejection(in: [occluder, selected])?.contains("[occlusion") == true else {
        throw Failure("Selected-window rejection reasons were inconsistent.")
    }
    print("Selected-window gate: 10/10 valid samples, hidden, resized, elevated and occluded cases rejected distinctly.")
    var gate = MouseGate()
    gate.arm(token, at: 7)
    let valid = MousePacket(kind: "command", token: token, point: point, time: 7)
    let wrong = MousePacket(kind: "command", token: UUID(), point: point, time: 7)
    guard gate.allows(valid, at: 7.1), !gate.allows(wrong, at: 7.1),
          !gate.allows(valid, at: 7.2), gate.expired(at: 7.2), target.permits(point),
          !target.permits(CGPoint(x: -380, y: 0)), !target.permits(CGPoint(x: 399, y: 0)),
          !target.permits(CGPoint(x: CGFloat.nan, y: 0)) else { throw Failure("Проверка границ или watchdog не прошла.") }
    gate.stop()
    guard !gate.allows(valid, at: 7.01) else { throw Failure("Старый сеанс разрешён после паузы.") }
    var helperReported = false
    let connection = try MouseConnection { notice in
        if notice.kind == "ready" || notice.kind == "permission" { helperReported = true }
    }
    let deadline = Date(timeIntervalSinceNow: 2)
    while !helperReported && Date() < deadline {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.03))
    }
    connection.close()
    guard helperReported else { throw Failure("Контроллер мыши не подтвердил запуск по каналу IPC.") }
    print("Mouse gate OK: live helper IPC, signed multi-display coordinates, strict margins, stale packets, session revocation, 160 ms watchdog")
}
