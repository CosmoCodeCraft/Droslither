import Foundation
import Network

// Browser aim is diagnostic. Decode in Double, reduce on the circle, then
// narrow for rendering. Missing or malformed values do not affect geometry.
@propertyWrapper
struct BrowserAim: Decodable {
    var wrappedValue: Float?

    init(wrappedValue: Float?) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws {
        guard let value = try? decoder.singleValueContainer().decode(Double.self), value.isFinite else {
            wrappedValue = nil
            return
        }
        let wrapped = value.remainder(dividingBy: 2 * Double.pi)
        wrappedValue = Float(wrapped == -Double.pi ? Double.pi : wrapped)
    }
}

extension KeyedDecodingContainer {
    func decode(_ type: BrowserAim.Type, forKey key: Key) throws -> BrowserAim {
        (try? decodeIfPresent(type, forKey:key)) ?? BrowserAim(wrappedValue:nil)
    }
}

struct SafariSnapshot: Decodable {
    let seq: Int
    let player: Int
    let pose, camera: [Float]
    let food, prey: [[Float]]
    let snakes: [[[Float]]]
    @BrowserAim var aim: Float? = nil
    var proof: UInt32? = nil

    var ids: [Int]? = nil
    var widths: [Float]? = nil
    var playerWidth: Float? = nil
    var radius: Float? = nil
    var geometryKnown: Bool {
        guard let ids, let widths, let playerWidth, let radius, ids.count == snakes.count,
              widths.count == ids.count, !ids.contains(player), Set(ids).count == ids.count,
              (1...999999).contains(radius), (1...174).contains(playerWidth) else { return false }
        return widths.allSatisfy { (1...174).contains($0) }
    }

    var omittedFood: Int? = nil
    var skippedBodies: Int? = nil

    var validationIssue: SafariIssue? {
        func row(_ a: [Float], _ count: Int) -> Bool {
            a.count == count && a.allSatisfy { $0.isFinite && abs($0) < 1_000_000 }
        }
        guard proof.map({ $0 <= 0xFFFFFF }) ?? true else { return SafariIssue("native.proof") }
        guard row(pose, 3) else { return SafariIssue("native.player.pose", pose.count) }
        guard row(camera, 6), camera[5] > 0 else { return SafariIssue("native.camera.shape", camera.count) }
        guard (0.001...20).contains(camera[2]), (100...32000).contains(camera[3]),
              (100...32000).contains(camera[4]) else { return SafariIssue("native.camera.range") }
        guard geometryKnown else { return SafariIssue("native.dimensions_or_ids", snakes.count) }
        guard food.count + prey.count <= 2400, (food + prey).allSatisfy({ row($0, 3) && $0[2] > 0 })
        else { return SafariIssue("native.food", food.count + prey.count) }
        guard snakes.count <= 128, snakes.allSatisfy({ !$0.isEmpty && $0.count <= 4096 && $0.allSatisfy { row($0, 2) } })
        else { return SafariIssue("native.opponent.positions", snakes.count) }
        return nil
    }

    var valid: Bool { validationIssue == nil }

}

struct SafariIssue: Codable, Equatable {
    let rule: String
    let value: Int?

    init(_ rule: String, _ value: Int? = nil) {
        self.rule = rule
        self.value = value
    }

    var label: String {
        guard rule.utf8.count <= 64,
              rule.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 46 || $0 == 95 })
        else { return "[reader.schema]" }
        return "[\(rule)\(value.map { " value=\($0)" } ?? "")]"
    }
}

struct TimedWorld {
    let value: SafariSnapshot
    let time: Double
}

// One outstanding poll. A delayed reply cannot refresh the sensor clock.
final class SafariFeed: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.droslither.world", qos: .userInitiated)
    private let key = "dros-" + UUID().uuidString
    private var listener: NWListener?
    private var peer: NWConnection?
    private var serial = 0
    private var lastPose: [Float]?
    private var moved = 0.0
    private let lock = NSLock()
    private var latest: TimedWorld?
    private var status = "Ожидание Safari"
    private var listening = false
    private var connected = false
    private var dead = false
    private var issue: SafariIssue?
    private var stopped = false
    private struct Reply: Decodable { let seq: Int; let state: String; let proof: UInt32?; let restart: [Float]?; let player: Int?; let endedPlayer: Int?; let issue: SafariIssue? }
    private var lastReply: (Reply, Double)?
    func continuation() -> (String, Double, UInt32, [Float]?)? {
        lock.withLock {
            guard connected, let (message, sent) = lastReply, let proof = message.proof,
                  proof <= 0xffffff, monotonic() - sent < 0.105 else { return nil }
            return (message.state, sent, proof, message.restart)
        }
    }

    func read() -> (world: TimedWorld?, status: String, dead: Bool, proof: UInt32?, player: Int?, endedPlayer: Int?, hidden: Bool, issue: SafariIssue?) {
        lock.withLock {
            let recent = lastReply.flatMap { monotonic() - $0.1 < 0.105 ? $0.0 : nil }
            if let latest, monotonic() - latest.time >= 0.105 {
                return (nil, "Нет свежих данных [transport.stale]", false, nil, nil, nil, false, SafariIssue("transport.stale"))
            }
            return (latest, status, dead && recent != nil, recent?.proof, recent?.player, recent?.endedPlayer, recent?.state == "hidden", issue)
        }
    }

    func transport() -> (listening: Bool, connected: Bool) {
        lock.withLock { (listening, connected) }
    }

    private func publish(_ message: String, _ sample: TimedWorld? = nil, dead: Bool = false, issue: SafariIssue? = nil) {
        lock.withLock { latest = sample; status = message; self.dead = dead; self.issue = issue }
    }

    func start(_ ready: @escaping @MainActor (String?) -> Void) throws {
        let ws = NWProtocolWebSocket.Options()
        ws.maximumMessageSize = 512_000
        ws.autoReplyPing = true
        let token = key
        ws.setClientRequestHandler(queue) { protocols, headers in
            let origin = headers.first { $0.name.lowercased() == "origin" }?.value ?? ""
            let valid = ["slither.io","slither.com","www.slither.io","www.slither.com"].contains {
                origin == "http://" + $0 || origin == "https://" + $0
            }
            let ok = valid && protocols == [token]
            return .init(status: ok ? .accept : .reject, subprotocol: ok ? token : nil)
        }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcp)
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        let server = try NWListener(using: params)
        listener = server
        server.stateUpdateHandler = { [weak self, weak server] state in
            guard let self, !self.stopped else { return }
            switch state {
            case .ready:
                self.lock.withLock { self.listening = true }
                guard let port = server?.port else { return }
                let script = Bundle.main.url(forResource: "SafariWorld", withExtension: "js")
                    .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?
                    .replacingOccurrences(of: "__PORT__", with: String(port.rawValue))
                    .replacingOccurrences(of: "__KEY__", with: token)
                DispatchQueue.main.async { ready(script) }
            case .failed:
                self.lock.withLock { self.listening = false }
                self.publish("Ошибка подключения")
                DispatchQueue.main.async { ready(nil) }
            default: break
            }
        }
        server.newConnectionHandler = { [weak self] connection in
            guard let self, !self.stopped, self.peer == nil else { connection.cancel(); return }
            self.peer = connection
            connection.stateUpdateHandler = { [weak self, weak connection] state in
                guard let self, let connection, connection === self.peer else { return }
                switch state {
                case .ready:
                    self.lock.withLock { self.connected = true }
                    self.publish("Браузер подключён, ожидаем данные")
                    self.poll(connection)
                case .failed, .cancelled: self.drop(connection)
                default: break
                }
            }
            connection.start(queue: self.queue)
            self.queue.asyncAfter(deadline: .now() + 3) { [weak self, weak connection] in
                if let self, let connection, connection.state != .ready { self.drop(connection) }
            }
        }
        server.start(queue: queue)
    }

    private func drop(_ c: NWConnection, issue: SafariIssue = SafariIssue("transport.disconnected")) {
        guard c === peer else { return }
        peer = nil
        lock.withLock { connected = false; lastReply = nil }
        c.cancel()
        lastPose = nil
        publish("Safari отключён " + issue.label, issue: issue)
    }

    private func poll(_ c: NWConnection) {
        guard !stopped, c === peer else { return }
        serial += 1
        let seq = serial, sent = monotonic()
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "poll", metadata: [meta])
        c.send(content: Data(String(seq).utf8), contentContext: ctx, isComplete: true, completion: .idempotent)
        queue.asyncAfter(deadline: .now() + 2) { [weak self, weak c] in
            if let self, let c, self.serial == seq { self.drop(c, issue:SafariIssue("transport.timeout_ms",2000)) }
        }
        c.receiveMessage { [weak self, weak c] data, _, complete, error in
            guard let self, let c, c === self.peer, !self.stopped else { return }
            guard error == nil, complete, let data else {
                self.drop(c,issue:SafariIssue("transport.read"))
                return
            }
            guard data.count <= 512_000 else {
                self.drop(c,issue:SafariIssue("transport.bytes",data.count))
                return
            }
            guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.seq == seq else {
                self.lock.withLock { self.lastReply = nil }
                self.publish("Ответ Safari отклонён [reply.envelope]",issue:SafariIssue("reply.envelope"))
                self.pollAgain(c,sent:sent)
                return
            }
            self.lock.withLock { self.lastReply = (reply, sent) }
            let age = monotonic() - sent
            let snapshot = reply.state == "live" ? try? JSONDecoder().decode(SafariSnapshot.self, from: data) : nil
            let problem = reply.issue ?? snapshot?.validationIssue
            if reply.state == "live", let value = snapshot, value.proof != nil, problem == nil, age < 0.085 {
                let pos = Array(value.pose.prefix(2))
                if self.lastPose != pos { self.moved = sent; self.lastPose = pos }
                if sent - self.moved < 0.135 {
                    self.publish("Подключено", TimedWorld(value: value, time: sent))
                } else { self.publish("Координаты замерли [player.frozen]", issue: SafariIssue("player.frozen")) }
            } else {
                let issue: SafariIssue
                let message: String
                switch reply.state {
                case "dead" where age < 0.085:
                    issue = SafariIssue("round.dead"); message = "Партия завершена"
                case "hidden": issue = SafariIssue("tab.hidden"); message = "Игровая вкладка скрыта"
                case "idle": issue = SafariIssue("player.absent"); message = "Игрок не найден"
                case "live" where age >= 0.085:
                    issue = SafariIssue("transport.latency_ms", Int(age * 1000)); message = "Кадр игры запоздал"
                default:
                    issue = problem ?? SafariIssue(snapshot == nil ? "reader.schema" : "native.proof")
                    message = "Данные игры отклонены"
                }
                self.publish(message + " " + issue.label, dead: reply.state == "dead" && age < 0.085, issue: issue)
            }
            self.pollAgain(c,sent:sent)
        }
    }

    private func pollAgain(_ c: NWConnection, sent: Double) {
        queue.asyncAfter(deadline: .now() + max(0.001, sent + 1/30.0 - monotonic())) { [weak self, weak c] in
            if let c { self?.poll(c) }
        }
    }

    func stop() {
        queue.async {
            self.stopped = true
            self.lock.withLock { self.listening = false; self.connected = false }
            self.listener?.cancel()
            self.listener = nil
            if let peer = self.peer { self.drop(peer) }
        }
    }
}
