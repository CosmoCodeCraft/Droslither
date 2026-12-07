import Foundation

struct PerceptionSample: Encodable {
    let frameID: Int
    let frameTime: Double
    let food, valuableFood, clusters, foreignBodies, boundarySpans: Int
    let head: Bool
    let frameAgeAtVisionMs, visionMs, frameAgeAtPerceptionReadyMs: Double
    let foreignThreat, boundaryThreat: [Float]
    let foodSectors: [Float]
    let obstacles: [ObstacleStimulus]
}

struct NeuralSample: Encodable {
    let frameID, batchID: Int
    let started, time, frameAgeAtStimulusMs: Double
    let batchRealtimeRatio, computeMs, metalMs: Double
    let batchSimMs: Int
    // This is the full population's count in the last tick of the batch.
    let spikesInLastTick: UInt32
    let spikeIntervalSimMs = 1
    let sensoryInputHz, sensoryOutputHz: [[Float]]
    let steeringOutputHz, escapeOutputHz: [Float]
    let steering: Float
    let boostRequested: Bool

    init(_ output: NeuralOutput) {
        let reading = output.reading
        let frame = output.observation.frame
        frameID = frame.id
        batchID = output.totalBatches
        started = output.started
        time = output.finished
        frameAgeAtStimulusMs = (output.started - frame.time) * 1000
        batchRealtimeRatio = reading.speed
        computeMs = reading.computeMilliseconds
        metalMs = reading.metalMilliseconds
        batchSimMs = reading.simulatedMilliseconds
        spikesInLastTick = reading.spikes
        sensoryInputHz = reading.appliedRates.map { [$0.x, $0.y] }
        sensoryOutputHz = reading.sensoryRates.map { [$0.x, $0.y] }
        steeringOutputHz = [reading.turnRate.x, reading.turnRate.y]
        escapeOutputHz = [reading.escapeRate.x, reading.escapeRate.y]
        steering = reading.angle
        boostRequested = reading.boost
    }
}

struct MotorSample: Encodable {
    let commandID, frameID, batchID: Int
    let frameTime, dispatchTime, frameToDispatchMs: Double
    let x, y: Double
    let boost: Bool
}

struct MouseConfirmation: Encodable {
    let motor: MotorSample
    let postedAt, confirmedAt, frameToPostMs, frameToCursorConfirmationMs: Double
}

struct TelemetryRecord: Encodable {
    let schemaVersion = 2
    let unixTime, uptime: Double
    let sessionID: UUID
    let state: String
    let transitionReason: String?
    let mouseArmed, perceptionLive, neuralLive: Bool
    let perception: PerceptionSample?
    let neural: NeuralSample?
    let runtime: RuntimeRates?
    let motor: MotorSample?
    let mouseConfirmation: MouseConfirmation?
    let previewCopyMs, brainDrawMs: Double?
}

final class Telemetry: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.droslither.telemetry", qos: .utility)
    private let handle: FileHandle
    private let encoder = JSONEncoder()
    private let lock = NSLock()
    private var pending: [TelemetryRecord] = []
    private var draining = false
    private var closed = false
    private var dropped = 0

    static var url: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/Droslither/telemetry.jsonl")
    }

    init(url: URL = Telemetry.url) throws {
        let files = FileManager.default
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        if !files.fileExists(atPath: url.path) {
            _ = files.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    func write(_ record: TelemetryRecord) {
        let schedule = lock.withLock {
            guard !closed else { return false }
            if pending.count >= 32 {
                let index = pending.firstIndex(where: { $0.transitionReason == nil }) ?? 0
                pending.remove(at: index)
                dropped += 1
            }
            pending.append(record)
            if draining { return false }
            draining = true
            return true
        }
        if schedule { queue.async { self.drain() } }
    }

    private func drain() {
        while true {
            let batch = lock.withLock { () -> ([TelemetryRecord], Int)? in
                if pending.isEmpty { draining = false; return nil }
                let batch = (pending, dropped)
                pending.removeAll(keepingCapacity: true)
                dropped = 0
                return batch
            }
            guard let (records, skipped) = batch else { return }
            do {
                var data = Data()
                if skipped > 0 {
                    data.append(contentsOf: "{\"schemaVersion\":2,\"droppedRecords\":\(skipped)}\n".utf8)
                }
                for record in records {
                    data.append(try encoder.encode(record))
                    data.append(10)
                }
                try handle.write(contentsOf: data)
            } catch {
                lock.withLock { closed = true; pending.removeAll(); draining = false }
                return
            }
        }
    }

    func finish(wait: Bool = false) {
        lock.withLock { closed = true }
        let closedFile = DispatchSemaphore(value: 0)
        queue.async {
            try? self.handle.close()
            closedFile.signal()
        }
        if wait { _ = closedFile.wait(timeout: .now() + .milliseconds(150)) }
    }
}

func telemetryProbe() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("smoke.jsonl")
    let writer = try Telemetry(url: file)
    let id = UUID()
    writer.write(TelemetryRecord(unixTime: Date().timeIntervalSince1970, uptime: monotonic(), sessionID: id,
        state: "Пауза", transitionReason: "Проверка", mouseArmed: false, perceptionLive: false, neuralLive: false,
        perception: nil, neural: nil, runtime: nil, motor: nil, mouseConfirmation: nil, previewCopyMs: nil, brainDrawMs: nil))
    writer.finish(wait: true)
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
    guard json?["schemaVersion"] as? Int == 2, json?["sessionID"] as? String == id.uuidString,
          json?["neuralLive"] as? Bool == false, json?["transitionReason"] as? String == "Проверка"
    else { throw Failure("JSONL transition or shutdown flush failed.") }
    print("JSONL OK: session, paused state, transition reason and shutdown flush.")
}
