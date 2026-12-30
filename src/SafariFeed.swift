import Foundation
import Network

struct SafariSnapshot: Decodable {
    let seq: Int
    let player: Int
    let pose, camera: [Float]
    let food, prey: [[Float]]
    let snakes: [[[Float]]]
    var aim: Float? = nil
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

    var valid: Bool {
        func row(_ a: [Float], _ count: Int) -> Bool {
            a.count == count && a.allSatisfy { $0.isFinite && abs($0) < 1_000_000 }
        }
        return (proof.map { $0 <= 0xFFFFFF } ?? true) && (aim.map { $0.isFinite && abs($0) <= .pi } ?? true) && row(pose, 3) && row(camera, 6) && camera[5] > 0 && geometryKnown && (0.001...20).contains(camera[2])
            && (100...32000).contains(camera[3]) && (100...32000).contains(camera[4])
            && food.count + prey.count <= 2400 && snakes.count <= 128
            && (food + prey).allSatisfy { row($0, 3) && $0[2] > 0 }
            && snakes.allSatisfy { !$0.isEmpty && $0.count <= 4096 && $0.allSatisfy { row($0, 2) } }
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
    private var stopped = false
    private struct Reply: Decodable { let seq: Int; let state: String; let proof: UInt32?; let restart: [Float]? }
    private var lastReply: (Reply, Double)?
    func continuation() -> (String, Double, UInt32, [Float]?)? {
        lock.withLock {
            guard connected, let (message, sent) = lastReply, let proof = message.proof,
                  proof <= 0xffffff, monotonic() - sent < 0.105 else { return nil }
            return (message.state, sent, proof, message.restart)
        }
    }

    func read() -> (world: TimedWorld?, status: String, dead: Bool) {
        lock.withLock {
            if let latest, monotonic() - latest.time >= 0.105 { return (nil, "Нет свежих данных", false) }
            return (latest, status, dead)
        }
    }

    func transport() -> (listening: Bool, connected: Bool) {
        lock.withLock { (listening, connected) }
    }

    private func publish(_ message: String, _ sample: TimedWorld? = nil, dead: Bool = false) {
        lock.withLock { latest = sample; status = message; self.dead = dead }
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

    private func drop(_ c: NWConnection) {
        guard c === peer else { return }
        peer = nil
        lock.withLock { connected = false; lastReply = nil }
        c.cancel()
        lastPose = nil
        publish("Safari отключён")
    }

    private func poll(_ c: NWConnection) {
        guard !stopped, c === peer else { return }
        serial += 1
        let seq = serial, sent = monotonic()
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "poll", metadata: [meta])
        c.send(content: Data(String(seq).utf8), contentContext: ctx, isComplete: true, completion: .idempotent)
        queue.asyncAfter(deadline: .now() + 2) { [weak self, weak c] in
            if let self, let c, self.serial == seq { self.drop(c) }
        }
        c.receiveMessage { [weak self, weak c] data, _, complete, error in
            guard let self, let c, c === self.peer, !self.stopped else { return }
            guard error == nil, complete, let data, data.count <= 512_000,
                  let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.seq == seq
            else { self.drop(c); return }
            self.lock.withLock { self.lastReply = (reply, sent) }
            if reply.state == "live", let value = try? JSONDecoder().decode(SafariSnapshot.self, from: data),
               value.valid, monotonic() - sent < 0.085 {
                let pos = Array(value.pose.prefix(2))
                if self.lastPose != pos { self.moved = sent; self.lastPose = pos }
                if sent - self.moved < 0.135 {
                    self.publish("Подключено", TimedWorld(value: value, time: sent))
                } else { self.publish("Координаты замерли") }
            } else {
                let message: String
                switch reply.state {
                case "radius": message = "Радиус границы неизвестен. Дождитесь данных карты."
                case "limit": message = "Превышен предел 2400 частиц. Управление выключено."
                case "live" where (try? JSONDecoder().decode(SafariSnapshot.self, from:data))?.geometryKnown != true:
                    message = "Нет размеров тел или границы. Повторите «Код Safari»."
                case "dead": message = "Партия завершена"
                case "hidden": message = "Игровая вкладка скрыта"
                case "idle": message = "Игрок не найден"
                case "live" where monotonic() - sent >= 0.085: message = "Кадр игры запоздал"
                default: message = "Недопустимая геометрия игры"
                }
                self.publish(message, dead: reply.state == "dead" && monotonic()-sent < 0.085)
            }
            self.queue.asyncAfter(deadline: .now() + max(0.001, sent + 1/30.0 - monotonic())) { [weak self, weak c] in
                if let c { self?.poll(c) }
            }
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
