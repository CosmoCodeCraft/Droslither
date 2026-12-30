import Foundation
import simd

struct Settings: Codable {
    let foodType, threatType, flowType, turnType, escapeType: String
    let foodHz, threatHz, flowHz, turnGain, escapeGain, boostOnHz, boostOffHz: Float
    let mouseInset, headSearchRadius: Double
    let perception: PerceptionSettings?

    static func load() throws -> Settings {
        let path = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("config.json")
        let settings = try JSONDecoder().decode(Self.self, from: Data(contentsOf: path))
        let vision = settings.perception ?? PerceptionSettings()
        let numbers = [settings.foodHz, settings.threatHz, settings.flowHz, settings.turnGain,
                       settings.escapeGain, settings.boostOnHz, settings.boostOffHz]
        guard numbers.allSatisfy({ $0.isFinite && $0 >= 0 }),
              settings.boostOnHz > settings.boostOffHz,
              (12...100).contains(settings.mouseInset),
              (0.05...0.4).contains(settings.headSearchRadius),
              (0.1...4).contains(vision.foodValueScale), (0.05...10).contains(vision.foodSensitivity),
              vision.hud.allSatisfy({ $0.count == 4 && $0.allSatisfy { (0...1).contains($0) } &&
                  $0[2] > 0 && $0[3] > 0 && $0[0] + $0[2] <= 1.0001 && $0[1] + $0[3] <= 1.0001 }) else {
            throw Failure("Проверьте численные параметры config.json.")
        }
        return settings
    }
}

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Drive {
    var food = SIMD2<Float>.zero
    var threat = SIMD2<Float>.zero
    var flow = SIMD2<Float>.zero
}

// A single startle-linked pulse after steering has developed. All inputs are
// measured neural quantities. The game plant decides how the pulse affects speed.
struct StartlePulse {
    private var remaining: Float = 0
    private var refractory: Float = 0

    mutating func update(coordinated: Bool, spike: Bool, seconds: Float) -> Bool {
        refractory = max(0,refractory-seconds)
        if !coordinated { remaining = 0; return false }
        if spike && refractory == 0 { remaining = 0.06; refractory = 0.65 }
        let act = remaining > 0
        remaining = max(0,remaining-seconds)
        return act
    }
}

struct NetworkActivity: Encodable {
    let batchSpikes, injectedEvents, spikesUnderExternalDrive: Int
    let simulatedMs, neurons: Int
    let unique100Ms, unique1Second: Int
    var activeFraction: Double { Double(unique1Second) / Double(neurons) }
}

// Counts use existing coherent Metal buffers. Unique counts assign spikes
// to their batch end, so the first included batch may cross the time boundary.
struct NetworkActivityMeter {
    private var lastActive = [Int32]()
    private var tick: Int32 = 0

    mutating func clear() {
        lastActive.removeAll(keepingCapacity:true)
        tick = 0
    }

    mutating func update(_ counts: UnsafePointer<UInt32>, neurons: Int, elapsed: Int) -> NetworkActivity {
        if lastActive.count != neurons { lastActive = Array(repeating:-1001,count:neurons) }
        tick += Int32(elapsed)
        let short = tick - 100, long = tick - 1000
        var spikes = 0, events = 0, driven = 0, near = 0, recent = 0
        for i in 0..<neurons {
            let count = counts[i*4]
            spikes += Int(count)
            events += Int(counts[i*4+1])
            driven += Int(counts[i*4+3])
            if count > 0 { lastActive[i] = tick }
            let last = lastActive[i]
            if last > short { near += 1 }
            if last > long { recent += 1 }
        }
        return NetworkActivity(batchSpikes:spikes,injectedEvents:events,spikesUnderExternalDrive:driven,
            simulatedMs:elapsed,neurons:neurons,unique100Ms:near,unique1Second:recent)
    }
}

struct BrainReading {
    let turnRate, escapeRate: SIMD2<Float>
    let sensoryRates: [SIMD2<Float>]
    let requestedRates: [SIMD2<Float>]
    let appliedRates: [SIMD2<Float>]
    let beforeFilter: Float
    let angle: Float
    let escapeFraction: Float
    let boost: Bool
    let experimentalBoost: Bool
    let motionOnsetHz: Float
    let dynamics: String
    let groupSpikes: [[UInt32]]
    let externalEvents: [[UInt32]]
    let networkActivity: NetworkActivity?
    let spikes: UInt32
    let simulatedMilliseconds: Int
    let computeMilliseconds: Double
    let metalMilliseconds: Double
    let speed: Double
    let glow: [Float]
}

struct BrainMetadata: Decodable {
    let release: String
    let neurons, edges, synapses, mapped_points: Int
}

struct PointCloud {
    let rows: [UInt32]
    let positions: [SIMD3<Float>]

    init(_ url: URL, neurons: Int, expected: Int, include: Set<UInt32>) throws {
        let data = try Data(contentsOf: url)
        guard expected > 0, data.count == expected * 16 else { throw Failure("Повреждены координаты FlyWire.") }
        var rows = [UInt32]()
        var positions = [SIMD3<Float>]()
        data.withUnsafeBytes { source in
            // Sample the rendering only. The simulator keeps every packed row.
            for index in 0..<expected {
                let offset = index * 16
                let row = source.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                guard index % 5 == 0 || include.contains(row) else { continue }
                rows.append(row)
                positions.append(SIMD3(source.loadUnaligned(fromByteOffset: offset + 4, as: Float.self),
                                       source.loadUnaligned(fromByteOffset: offset + 8, as: Float.self),
                                       source.loadUnaligned(fromByteOffset: offset + 12, as: Float.self)))
            }
        }
        guard rows.allSatisfy({ $0 < neurons }) else { throw Failure("Координаты не соответствуют модели.") }
        self.rows = rows
        self.positions = positions
    }
}

func filteredTurn(_ previous:Float,_ target:Float,_ seconds:Float) -> Float {
    let bound = 5.3*seconds
    let delta = (1-exp(-seconds/0.075))*(target-previous)
    return previous + min(bound,max(-bound,delta))
}

// Mutable simulation state is confined to Application.modelQueue (or the standalone probe).
final class Brain: @unchecked Sendable {
    let metadata: BrainMetadata
    private(set) var cloud: PointCloud!
    let settings: Settings
    private let modelURL: URL
    private var sim: OpaquePointer?
    private var inputs = [[FlySet]]()
    private var outputs = [[FlySet]]()
    // A positive FlySim clamp replaces intrinsic firing, even at 0.001 Hz.
    // Use a release band for weak drives. No steering decision is made here.
    private var applied = [SIMD2<Float>](repeating: .zero, count: 3)
    private var turn: Float = 0
    private var boost = false
    private var boostLoad: Float = 0
    private var boostDwell: Float = 0
    private var startle = StartlePulse()
    private var flowOnset: Float = 8
    private var activityMeter = NetworkActivityMeter()
    private(set) var highlightGroups: [[UInt32]] = []
    private var previousTick: TimeInterval?
    private(set) var counts = [String: [UInt32]]()
    var backend: String { sim.map { flysim_backend($0) == FLYSIM_GPU ? "Metal" : "CPU" } ?? "—" }

    init(_ resources: URL, settings: Settings) throws {
        self.settings = settings
        metadata = try JSONDecoder().decode(BrainMetadata.self, from:
            Data(contentsOf: resources.appendingPathComponent("flywire.json")))
        guard metadata.release == "FlyWire FAFB v783", metadata.neurons == 139_255,
              metadata.edges == 19_773_733 else { throw Failure("Требуется полный пакет FlyWire FAFB v783.") }
        modelURL = resources.appendingPathComponent("flywire.bin")
        try open()
        let motorRows = Set(outputs.flatMap { $0 }.flatMap { group in
            (0..<flysim_set_size(sim, group)).map { droslither_row(sim, group, $0) }
        })
        cloud = try PointCloud(resources.appendingPathComponent("points.bin"),
                               neurons: metadata.neurons, expected: metadata.mapped_points, include: motorRows)
        highlightGroups = (inputs + outputs).map { pair in
            pair.flatMap { set in (0..<flysim_set_size(sim,set)).map { droslither_row(sim,set,$0) } }
        }
    }

    deinit { if let sim { flysim_close(sim) } }

    func diagnostics(_ groups:[String:[[UInt32]]]) -> [String:[Float]] {
        var out = [String:[Float]]()
        #if LAB_DYNAMICS
        guard let sim, let d = dr_counts(sim), let v = dr_field(sim,0),
            let g = dr_field(sim,1), let r = dr_field(sim,2) else { return out }
        var total = 0, driven = 0
        for i in 0..<Int(metadata.neurons) {
            total += Int(d[i*4]); driven += Int(d[i*4+3])
        }
        out["network"] = [Float(total),Float(driven)]
        for name in ["LC10a","LPLC2","DNa12","DNp01","DNa01","DNa02","DNg13","DNp09"] {
            guard let pair = groups[name] else { continue }
            var values = [Float]()
            for rows in pair {
                var spikes:UInt32=0, events:UInt32=0, first:UInt32=0
                var volts:Float=0, syn:Float=0, refractory:Float=0
                for raw in rows {
                    let i = Int(raw)
                    spikes += d[4*i]; events += d[4*i+1]
                    let t = d[4*i+2]
                    if t > 0 && (first == 0 || t < first) { first = t }
                    volts += v[i]; syn += g[i]; refractory += max(0,r[i])*1000
                }
                let n = Float(rows.count)
                values += [Float(spikes),Float(events),Float(first),volts/n,syn/n,refractory/n]
            }
            out[name] = values
        }
        #endif
        return out
    }

    func interruptFeedback(_ code:String) {
        #if LAB_DYNAMICS
        dr_ablate(sim,code == "g" ? 1 : 2)
        #endif
    }

    private(set) var profile = "legacy"
    private var countRows = [[UInt32]]()
    private var diagnosticsActive = false
    func configureLab(_ config: LabConfig) {
        flowOnset = config.motionOnset ?? 8
        #if LAB_DYNAMICS
        var flags: UInt32 = config.dynamics == "exact" ? 1 : 0
        if config.dynamics == "scale" { flags |= 16 }
        if config.input.contains("random") { flags |= 2 }
        if config.input.contains("additive") { flags |= 4 }
        dr_profile(sim, flags, UInt32(config.seed))
        profile = config.dynamics
        diagnosticsActive = true
        if countRows.isEmpty {
            countRows = (inputs + outputs).flatMap { $0 }.map { set in
                (0..<flysim_set_size(sim,set)).map { droslither_row(sim,set,$0) }
            }
        }
        #endif
    }

    func reset() {
        if let sim { droslither_reset(sim) }
        activityMeter.clear()
        applied = Array(repeating: .zero, count: 3)
        previousTick = nil
        turn = 0
        boost = false
        boostLoad = 0
        boostDwell = 0
        startle = StartlePulse()
    }

    private func open() throws {
        guard let model = flysim_open(modelURL.path, FLYSIM_CPU) else { throw Failure("FlySim не загрузился.") }
        sim = model
        guard flysim_neuron_count(model) == metadata.neurons, flysim_edge_count(model) == metadata.edges
        else { throw Failure("Параметры модели расходятся с паспортом FlyWire.") }
        guard flysim_set_backend(model, FLYSIM_GPU) == FLYSIM_GPU else {
            throw Failure("Metal недоступен. Управление отключено.")
        }
        // Only an initialized Metal context receives the event-driven flag.
        flysim_set_eventdriven(model, 1)
        let types = [settings.foodType, settings.threatType, settings.flowType, settings.turnType, settings.escapeType]
        guard types.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              [settings.foodHz, settings.threatHz, settings.flowHz].allSatisfy({ (0...250).contains($0) }) else {
            throw Failure("Проверьте группы и частоты стимуляции.")
        }
        var used = Set<UInt32>()
        for (index, type) in types.enumerated() {
            let sets = [0, 1].map { flysim_set_by_celltype_prefix(model, type, Int32($0)) }
            let sizes = sets.map { flysim_set_size(model, $0) }
            // A prefix can include unrelated types (e.g. LC4 vs LC40/45/46).
            // Verify the exact row set before using the API's sided prefix sets.
            let exact = flysim_set_by_celltype(model, type)
            let exactRows = Set((0..<flysim_set_size(model,exact)).map { droslither_row(model,exact,$0) })
            guard !exactRows.isEmpty, exactRows.count == Int(sizes[0]+sizes[1]) else {
                throw Failure("Нет точного двустороннего соответствия для группы \(type).")
            }
            guard sizes.allSatisfy({ $0 > 0 }) else { throw Failure("Группа \(type) отсутствует на одной из сторон: \(sizes).") }
            for (group, count) in zip(sets, sizes) {
                for i in 0..<count {
                    let row = droslither_row(model, group, i)
                    guard row < metadata.neurons, exactRows.contains(row), used.insert(row).inserted else {
                        throw Failure("Пересекающиеся группы нейронов в config.json.")
                    }
                }
            }
            counts[type] = sizes
            if index < 3 { inputs.append(sets) } else { outputs.append(sets) }
        }
    }

    func pause() {
        if let sim { droslither_release(sim) }
        applied = Array(repeating: .zero, count: 3)
        previousTick = nil
        turn = 0
        boost = false
        boostLoad = 0
        boostDwell = 0
        startle = StartlePulse()
    }

    // Passive lab taps on the already-downloaded production rate buffer.
    func rates(at groups: [String:[[UInt32]]]) -> [String:[Float]] {
        guard let sim, let rates = flysim_rate_buffer(sim,nil) else { return [:] }
        return groups.mapValues { pair in
            pair.map { rows in rows.reduce(Float(0)) { $0 + rates[Int($1)] } / Float(rows.count) }
        }
    }

    func step(_ drive: Drive, render: Bool = true, fixedSteps: Int32? = nil, spreadOnset: Bool = false) -> BrainReading? {
        guard let sim, inputs.count == 3, outputs.count == 2,
              [drive.food, drive.threat, drive.flow].allSatisfy({
                  (0...1.0001).contains($0.x) && (0...1.0001).contains($0.y)
              }) else { return nil }
        let start = ProcessInfo.processInfo.systemUptime
        let elapsed = previousTick.map { start - $0 } ?? 1.0 / 30
        previousTick = start
        let ticks = fixedSteps ?? Int32(min(42, max(1, Int(elapsed * 1000))))
        let requested = [drive.food * settings.foodHz, drive.threat * settings.threatHz, drive.flow * settings.flowHz]
        for group in inputs.indices {
            for side in 0..<2 {
                let hz = requested[group][side]
                // Keep the tested 6.25 Hz contralateral looming response.
                let onset: Float = group == 1 ? 6 : group == 2 ? flowOnset : 8
                let threshold: Float = applied[group][side] > 0 ? onset * 0.75 : onset
                #if LAB_PHASE
                if spreadOnset && hz >= threshold && applied[group][side] == 0 {
                    droslither_spread_phase(sim, inputs[group][side])
                }
                #endif
                applied[group][side] = hz >= threshold ? hz : 0
                flysim_clamp(sim, inputs[group][side], applied[group][side])
            }
        }
        let metalStart = monotonic()
        let span = runtimeSignposts.beginInterval("FlySim batch")
        flysim_run(sim, 0.001, ticks)
        runtimeSignposts.endInterval("FlySim batch", span)
        let metalMilliseconds = (monotonic() - metalStart) * 1000
        guard droslither_batch_ok(sim) != 0, let rates = flysim_rate_buffer(sim, nil) else { return nil }
        func read(_ sets: [FlySet]) -> SIMD2<Float> {
            SIMD2(flysim_set_rate(sim, sets[0]), flysim_set_rate(sim, sets[1]))
        }
        let steering = read(outputs[0])
        let escape = read(outputs[1])
        let sensory = inputs.map(read)
        guard (sensory + [steering, escape]).allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let escapeDifference = escape.x - escape.y
        let escapeBalance = abs(escapeDifference) / (escape.x + escape.y + 10)
        // A small rate deadband rejects the nearly equal DNp01 transients seen
        // at stimulus onset. Clear directional responses retain the old gain.
        let directionalEscape = escapeDifference - min(6, max(-6, escapeDifference))
        let pursuitDrive = (steering.y - steering.x) * settings.turnGain
        let escapeDrive = directionalEscape * settings.escapeGain
        let target = pursuitDrive + escapeDrive
        let escapeFraction = abs(escapeDrive) / max(0.01, abs(pursuitDrive) + abs(escapeDrive))
        let command = tanh(target * 1.40)
        let targetAngle = abs(command) < 0.025 ? 0 : command
        let escapePeak = max(escape.x, escape.y)
        let seconds = Float(ticks) * 0.001
        turn = filteredTurn(turn,targetAngle,seconds)
        boostLoad += (escapePeak - boostLoad) * (1 - exp(-seconds / 0.095))
        // An engineered motor interlock using measured neural rates only.
        // DNp01 also fires during food stimulation. Require looming-pathway
        // activity and a decoded turn that agrees with the directional escape.
        let coordinated = sensory[1].max() >= 38 && abs(turn) >= 0.27 &&
            escapeBalance >= 0.22 && turn * escapeDifference > 0
        boostDwell = coordinated && boostLoad >= settings.boostOnHz ? boostDwell + seconds : 0
        boost = coordinated && (boost ? boostLoad >= settings.boostOffHz : boostDwell >= 0.06)
        let glow = render ? cloud.rows.map { rates[Int($0)] } : []
        var counts = [[UInt32]](), events = [[UInt32]]()
        var networkActivity: NetworkActivity?
        #if LAB_DYNAMICS
        if diagnosticsActive, let d = dr_counts(sim) {
            networkActivity = activityMeter.update(d,neurons:Int(metadata.neurons),elapsed:Int(ticks))
            for index in stride(from:0,to:countRows.count,by:2) {
                let rows = countRows[index...index+1]
                counts.append(rows.map { $0.reduce(UInt32(0)) { $0 + d[Int($1)*4] } })
                events.append(rows.map { $0.reduce(UInt32(0)) { $0 + d[Int($1)*4+1] } })
            }
        }
        #endif
        let dominant = escapeDifference > 0 ? 0 : 1
        let spike = counts.last?[dominant] ?? 0
        let experimentalBoost = startle.update(
            coordinated: coordinated && abs(turn) >= 0.40, spike: spike > 0, seconds: seconds)
        let compute = ProcessInfo.processInfo.systemUptime - start
        return BrainReading(turnRate: steering, escapeRate: escape, sensoryRates: sensory, requestedRates: requested, appliedRates: applied,
                            beforeFilter: targetAngle, angle: turn, escapeFraction: escapeFraction, boost: boost, experimentalBoost:experimentalBoost, motionOnsetHz:flowOnset, dynamics:profile, groupSpikes:counts, externalEvents:events, networkActivity:networkActivity, spikes: droslither_spikes_in_last_tick(sim),
                            simulatedMilliseconds: Int(ticks), computeMilliseconds: compute * 1000,
                            metalMilliseconds: metalMilliseconds,
                            speed: Double(ticks) / 1000 / max(elapsed, compute), glow: glow)
    }
}

func brainProbe() throws {
    let brain = try Brain(Bundle.main.resourceURL!, settings: Settings.load())
    print("\(brain.metadata.release) \(brain.metadata.neurons) neurons, \(brain.metadata.edges) edges, \(brain.metadata.synapses) chemical synapses, \(brain.metadata.mapped_points) anatomical positions · \(brain.backend)")
    print(brain.counts.sorted { $0.key < $1.key })
    func scenario(_ name: String, _ drive: Drive) throws -> BrainReading {
        brain.reset()
        let start = ProcessInfo.processInfo.systemUptime
        var result: BrainReading?
        for _ in 0..<18 { result = brain.step(drive, fixedSteps: 30) }
        guard let result else { throw Failure("Нет сигнала от модели.") }
        let compute = ProcessInfo.processInfo.systemUptime - start
        print("\(name): in=\(result.sensoryRates) DNa=\(result.turnRate) DNp=\(result.escapeRate) angle=\(result.angle) boost=\(result.boost) sampled active=\(result.glow.filter { $0 > 0.1 }.count) realtime=\(0.54 / compute)")
        return result
    }
    let idle = try scenario("idle", Drive())
    var pulse = StartlePulse()
    guard !pulse.update(coordinated:false,spike:true,seconds:0.02),
          pulse.update(coordinated:true,spike:true,seconds:0.02),
          !pulse.update(coordinated:false,spike:false,seconds:0.02),
          !pulse.update(coordinated:true,spike:true,seconds:0.02),
          pulse.update(coordinated:true,spike:true,seconds:0.65) else {
        throw Failure("Startle pulse coordination or refractory timing failed.")
    }
    var meter = NetworkActivityMeter()
    let counters: [UInt32] = [3,1,1,1, 0,1,0,0]
    let activity = counters.withUnsafeBufferPointer {
        meter.update($0.baseAddress!,neurons:2,elapsed:20)
    }
    guard activity.batchSpikes == 3, activity.injectedEvents == 2,
          activity.spikesUnderExternalDrive == 1, activity.unique100Ms == 1,
          activity.unique1Second == 1 else { throw Failure("Network activity counter semantics failed.") }
    let left = try scenario("food L", Drive(food: SIMD2(1, 0)))
    let right = try scenario("food R", Drive(food: SIMD2(0, 1)))
    let threat = try scenario("loom R", Drive(threat: SIMD2(0, 1)))
    let flow = try scenario("flow L", Drive(flow: SIMD2(1, 0)))
    guard idle.glow.allSatisfy({ $0 == 0 }), left.sensoryRates[0].x > 10,
          right.sensoryRates[0].y > 10, threat.sensoryRates[1].y > 10,
          flow.sensoryRates[2].x > 10, left.angle < 0, right.angle > 0, threat.angle < 0,
          right.glow.contains(where: { $0 > 0.1 }) else {
        throw Failure("Контрольный профиль сенсомоторных реакций не пройден.")
    }
}
