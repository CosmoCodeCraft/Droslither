import Foundation

struct PerceptionSample: Encodable {
    let frameTime: Double
    let food, valuableFood, clusters, foreignBodies, boundarySpans: Int
    let head: Bool
    let latencyMs, processingMs: Double
    let foreignThreat, boundaryThreat: [Float]
}

struct NeuralSample: Encodable {
    let time: Double
    let realtimeRatio, computeMs: Double
    let batchSimMs: Int
    // This is the full population's count in the last tick of the batch.
    let spikesInLastTick: UInt32
    let spikeIntervalSimMs = 1
    let sensoryInputHz, sensoryOutputHz: [[Float]]
    let steeringOutputHz, escapeOutputHz: [Float]
    let steering: Float
    let boostRequested, commandSent, boostCommandSent: Bool

    init(_ reading: BrainReading, time: Double, sent: Bool, boostSent: Bool) {
        self.time = time
        realtimeRatio = reading.speed
        computeMs = reading.computeMilliseconds
        batchSimMs = reading.simulatedMilliseconds
        spikesInLastTick = reading.spikes
        sensoryInputHz = reading.appliedRates.map { [$0.x, $0.y] }
        sensoryOutputHz = reading.sensoryRates.map { [$0.x, $0.y] }
        steeringOutputHz = [reading.turnRate.x, reading.turnRate.y]
        escapeOutputHz = [reading.escapeRate.x, reading.escapeRate.y]
        steering = reading.angle
        boostRequested = reading.boost
        commandSent = sent
        boostCommandSent = boostSent
    }
}

struct TelemetryRecord: Encodable {
    let unixTime, uptime: Double
    let state: String
    let mouseArmed, perceptionLive, neuralLive: Bool
    let perception: PerceptionSample?
    let neural: NeuralSample?
}

final class Telemetry: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.droslither.telemetry", qos: .utility)
    private let handle: FileHandle
    private let encoder = JSONEncoder()
    private var failed = false

    static var url: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/Droslither/telemetry.jsonl")
    }

    init() throws {
        let url = Self.url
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
        queue.async {
            guard !self.failed else { return }
            do {
                var line = try self.encoder.encode(record)
                line.append(10)
                try self.handle.write(contentsOf: line)
            } catch {
                self.failed = true
            }
        }
    }

    func finish() { queue.sync { try? handle.close() } }
}
