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

    func active(at point: CGPoint? = nil) -> Bool { inactiveReason(at: point) == nil }

    func inactiveReason(at point: CGPoint? = nil) -> String? {
        guard WindowSnapshot.foregroundPID() == pid else { return "Игровое окно не на переднем плане." }
        guard CGDisplayIsActive(display) != 0, CGDisplayBounds(display) == displayBounds,
              Self.pixels(display) == displayPixels else { return "Параметры монитора изменились." }
        let windows = WindowSnapshot.list()
        guard let current = windows.first(where: { $0.pid == pid && $0.usableWindow }),
              current.id == id, current.bounds == window else { return "Окно изменилось или закрыто." }
        if !title.isEmpty, !current.title.isEmpty, current.title != title { return "Заголовок окна изменился." }
        let check = point ?? CGPoint(x: safe.midX, y: safe.midY)
        guard permits(check) else { return "Команда за пределами игровой области." }
        let covering = windows.first { candidate in
            guard candidate.layer >= 0 && candidate.bounds.contains(check) else { return false }
            // Dock owns fullscreen compositing layers in addition to the actual launcher.
            // The launcher's own window is smaller and remains covered by the hit check.
            let backdrop = candidate.owner == "Dock" && candidate.layer != 0
                && candidate.bounds.contains(displayBounds.insetBy(dx: 2, dy: 2))
            return !backdrop
        }
        guard covering?.id == id else { return "Игровая точка перекрыта другим окном." }
        return nil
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
    private var tap: CFMachPort?
    private let source = CGEventSource(stateID: .privateState)
    private var lastLeftDown: Double = 0
    private var lastCommandPoint: CGPoint?
    private var lastCommandID: Int?
    private var lastPostedAt: Double?
    private var commands = 0
    private var lastReport = 0.0
    private var pointerConfirmed = false

    private func notice(_ kind: String, _ detail: String = "", point: CGPoint? = nil) {
        let value = MouseNotice(kind: kind, detail: detail, point: point, time: monotonic(),
                                listening: tap != nil, posting: CGPreflightPostEventAccess(),
                                commands: commands, cursorVerified: pointerConfirmed, token: gate.token,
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
        if let cursor, target.active(at: cursor),
           !CGEventSource.buttonState(.hidSystemState, button: .left) {
            _ = post(.leftMouseUp, cursor)
        } else {
            // Release the original receiver without posting a global pointer move or click.
            _ = post(.leftMouseUp, heldAt, releaseTo: target.pid)
        }
        if test { notice("test-up", point: heldAt) }
    }

    private func stop(_ reason: String, announce: Bool = true) {
        let wasArmed = gate.token != nil
        gate.stop()
        release()
        target = nil
        if announce && wasArmed {
            if !test { logger.notice("Game controller paused after \(self.commands) commands: \(reason, privacy: .public)") }
            notice("paused", reason)
        }
        test = false
        lastCommandPoint = nil
        pointerConfirmed = false
    }

    private func tick() {
        guard let target else { return }
        if gate.expired(at: monotonic()) { stop("Watchdog: истёк срок команды."); return }
        if let problem = target.inactiveReason() { stop(problem); return }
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
        case "arm":
            stop("", announce: false)
            guard let candidate = input.target, let token = input.token, let tap,
                  CGEvent.tapIsEnabled(tap: tap), CGPreflightPostEventAccess() else {
                notice("paused", "macOS не разрешила события мыши или системный монитор отключён.")
                return
            }
            guard input.test == (candidate.pid == getppid()) else {
                notice("paused", "Процесс окна не соответствует режиму проверки.")
                return
            }
            guard now - lastLeftDown > 0.20, !CGEventSource.buttonState(.hidSystemState, button: .left) else {
                notice("paused", "Физическая кнопка мыши нажата. Отпустите её и повторите.")
                return
            }
            if let problem = candidate.inactiveReason() {
                logger.notice("Arm rejected: \(problem, privacy: .public)")
                notice("paused", problem)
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
            guard let target, gate.allows(input, at: now), let point = input.point else { return }
            if gate.expired(at: now) { stop("Watchdog: истёк срок команды."); return }
            if let problem = target.inactiveReason(at: point) { stop(problem); return }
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
                guard target.active(at: point), gate.allows(input, at: monotonic()),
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
