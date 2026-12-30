import Foundation
import simd

// Evaluation is downstream of the decoder. Neither accuracy nor trial outcome
// is available to Brain, LabEye or the movement integrator.
struct LabMetrics: Encodable {
    var samples = 0, silent = 0, turnMs = 0, cancellations = 0, boostRequests = 0
    var onsetMs: Int?, firstSide: Int?, expectedSide: Int?, correctOnsetMs: Int?
    var peakYaw: Float = 0
    var metalMs = 0.0
    var exposureOnsetMs: Int?
    mutating func add(_ r: BrainReading, at ms: Int, config c: LabConfig) {
        samples += 1
        metalMs += r.metalMilliseconds
        if r.boost { boostRequests += 1 }
        if exposureOnsetMs == nil && r.appliedRates.contains(where: { $0.max() > 0 }) { exposureOnsetMs = ms-20 }
        switch c.scene {
        case .trail,.target: expectedSide = c.offset == 0 ? nil : Int(c.side)
        case .wall: expectedSide = -Int(c.side)
        case .flank,.expanding: expectedSide = c.offset == 0 ? nil : -Int(c.side)
        default: break
        }
        if max(r.turnRate.max(),r.escapeRate.max()) < 1 { silent += 1 }
        else if abs(r.angle) < 0.025 { cancellations += 1 }
        if abs(r.angle) > abs(peakYaw) { peakYaw = r.angle }
        if abs(r.angle) >= 0.16 {
            let direction = r.angle < 0 ? -1 : 1
            if onsetMs == nil { onsetMs = ms; firstSide = direction }
            if direction == expectedSide && correctOnsetMs == nil { correctOnsetMs = ms }
            turnMs += 20
        }
    }
}

struct LabTrace: Encodable {
    let trial: Int
    let ms: Int
    let stimulusOn, resetAtOnset: Bool
    let experimentalBoost: Bool
    let beforeMotorFilter: Float
    let command: LabAct
    let executed: LabAct?
    let actualSpeed: Float
    let clearanceSoFar: Float?
    let obstacleEvidence: [ObstacleStimulus]
    let sensory: [OpticalPatch]
    let requestedHz, appliedHz, measuredHz: [Vec]
    let state: [String:[Float]]
    let populationsHz: [String:[Float]]
    let turnHz, escapeHz: Vec
    let steering, bearing, headingBefore, headingAfter: Float
    let boostRequested: Bool
    let position: Vec
    let collected: Int
    let metalMs: Double
}

struct LabSummary: Encodable {
    let schema = 10
    let trial: Int
    let config: LabConfig
    let neuralConfig: Settings
    let metrics: LabMetrics
    let elapsedMs: Int
    let collision: String?
    let travelled: Float
    let stoppedMs: Int
    let analysis: CollisionReport?
    let clearance: Float?
    let collected: Int
    let heading: Float
    let simulationPerWallSecond: Double
}

struct LabFrame {
    let plant: LabPlant
    let trace: LabTrace
    let glow: [Float]
    let result: LabSummary?
}

// Single owner: interactive serial lab queue or the synchronous batch loop.
// Only immutable samples and the immutable point cloud cross to AppKit.
final class LabExperiment: @unchecked Sendable {
    let brain: Brain
    let rows: [String:[[UInt32]]]
    var plant: LabPlant
    private var eye = LabEye()
    private var metrics = LabMetrics()
    private var elapsedWall = 0.0
    private var trial = 0
    private var previousCursor: Vec?
    private var motor = LabMotor()
    private var replay: LabCounterfactual?
    private var recent: [LabTrace] = []
    var keepCollision = false
    private let target: Target

    init(config: LabConfig) throws {
        try config.validate()
        let resources = Bundle.main.resourceURL!
        brain = try Brain(resources, settings:Settings.load())
        let file = resources.appendingPathComponent("lab-rows.json")
        guard let bytes = try? Data(contentsOf:file),
              let groups = try? JSONDecoder().decode([String:[[UInt32]]].self,from:bytes),
              groups.count == 24, groups.values.allSatisfy({ pair in
                  pair.count == 2 && pair.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0 < 139255 } })
              }) else { throw Failure("Нет проверенного индекса групп v783. Восстановите таблицу аннотаций и пересоберите приложение.") }
        rows = groups
        plant = LabPlant(config)
        let crop = CGRect(x:0,y:0,width:640,height:480)
        target = Target(id:0,pid:0,window:crop,crop:crop,displayBounds:crop,display:0,displayPixels:crop.size,inset:15,title:"")
    }

    func reset(_ config: LabConfig) throws {
        try config.validate()
        brain.configureLab(config)
        brain.reset()
        eye = LabEye()
        plant = LabPlant(config)
        trial += 1
        previousCursor = nil
        metrics = LabMetrics()
        elapsedWall = 0
        motor = LabMotor()
        recent.removeAll(keepingCapacity:true)
        replay = keepCollision && !config.openLoop ? LabCounterfactual(config) : nil
    }

    func step(render: Bool) throws -> LabFrame {
        let start = monotonic()
        let c = plant.config
        let period = max(1,c.pulseMs + (c.gapMs == 0 ? c.pulseMs : c.gapMs))
        let on = plant.elapsed < c.exposureMs && (c.pulseMs == 0 || plant.elapsed % period < c.pulseMs)
        let isolated = c.isolated && on && plant.elapsed > 0 && plant.elapsed % period == 0
        if c.perturb != "none" && !on { brain.interruptFeedback(c.perturb) }
        if isolated {
            // Open-loop ablation only. No refresh or periodic reset in live control.
            brain.reset()
            motor = LabMotor()
            previousCursor = nil
        }
        if !on { eye = LabEye() }
        var observer = plant
        if c.alternate && (plant.elapsed / period) % 2 == 1 {
            for i in observer.discs.indices { observer.discs[i].center.y *= -1 }
            if let n = observer.wallNormal { observer.wallNormal = Vec(n.x,-n.y) }
        }
        let sample = on ? eye.sample(observer,sensitivity:brain.settings.perception?.foodSensitivity ?? 1.45) : LabInput()
        guard let r = brain.step(c.silence ? Drive() : sample.drive, render:render, fixedSteps:20, spreadOnset:c.spread)
        else { throw Failure("Ошибка вычисления модели Metal.") }
        let aim = try labBearing(plant,r.angle,r.escapeFraction,target,&previousCursor)
        let heading = plant.heading
        let groups = brain.rates(at:rows)
        guard let defence = groups["DNp09"], defence.count == 2 else { throw Failure("Нет данных DNp09.") }
        var command = motor.decode(bearing:aim,turn:r.angle,common:(defence[0]+defence[1])*0.5,
            body:c.body,decoder:c.decoder,brake:c.brake,limit:c.maxTurn)
        if c.boostExperiment == true, r.experimentalBoost {
            command = LabAct(bearing:command.bearing,yawRate:command.yawRate,speedFraction:1.6)
        }
        plant.advance(command)
        replay?.replay(command)
        metrics.add(r,at:plant.elapsed,config:c)
        let trace = LabTrace(trial:trial,ms:plant.elapsed,stimulusOn:on,resetAtOnset:isolated,experimentalBoost:r.experimentalBoost,
            beforeMotorFilter:r.beforeFilter,command:command,executed:plant.executed,
            actualSpeed:plant.actualSpeed,clearanceSoFar:plant.clearance,obstacleEvidence:sample.obstacles,
            sensory:sample.patches,
            requestedHz:r.requestedRates,appliedHz:r.appliedRates,measuredHz:r.sensoryRates,
            state:brain.diagnostics(rows),populationsHz:groups,turnHz:r.turnRate,escapeHz:r.escapeRate,
            steering:r.angle,bearing:atan2(aim.y,aim.x),headingBefore:heading,headingAfter:plant.heading,
            boostRequested:r.boost,position:plant.position,collected:plant.collected,metalMs:r.metalMilliseconds)
        if keepCollision {
            if recent.count >= 50 { recent.removeFirst() }
            recent.append(trace)
        }
        elapsedWall += monotonic()-start
        return LabFrame(plant:plant,trace:trace,glow:r.glow,result:plant.done ? summary : nil)
    }

    private var report: CollisionReport? {
        guard let kind = plant.collision, let replay else { return nil }
        return CollisionReport(contact:kind,replayHorizonMs:plant.elapsed,
            zeroDelayHit:replay.noDelay.collision != nil,doubleTurnLimitHit:replay.fastTurn.collision != nil,
            recent:recent)
    }
    var summary: LabSummary {
        LabSummary(trial:trial,config:plant.config,neuralConfig:brain.settings,metrics:metrics,
            elapsedMs:plant.elapsed,collision:plant.collision,travelled:plant.travelled,stoppedMs:plant.stoppedMs,analysis:report,clearance:plant.clearance,collected:plant.collected,
            heading:plant.heading,simulationPerWallSecond:Double(plant.elapsed)/1000/max(1e-9,elapsedWall))
    }
}

func labBatch(_ args: [String]) throws {
    var base = LabConfig()
    var exposureSet = false
    var scenarios = LabScene.allCases
    var trials = 1
    var modes = ["reference"]
    var both = false, trace = false, history = false
    var items = args.makeIterator()
    func argument<T: LosslessStringConvertible>() throws -> T {
        guard let text = items.next(), let value = T(text) else { throw Failure("Invalid lab option value") }
        return value
    }
    var suppressBrake = false
    while let item = items.next() {
        switch item {
        case "--scenes":
            let raw: String = try argument()
            scenarios = try raw.components(separatedBy:",").map {
                guard let scene = LabScene(rawValue:$0) else { throw Failure("Unknown scenario: "+$0) }
                return scene
            }
        case "--modes":
            let raw: String = try argument()
            modes = raw.components(separatedBy:",")
            guard modes.allSatisfy({["reference","shared","visual","spread","visual-spread","retina","retina-spread","edges","retina-edges"].contains($0)}) else {
                throw Failure("Unknown experimental mode")
            }
        case "--dynamics": base.dynamics = try argument()
        case "--motion-onset": base.motionOnset = try argument()
        case "--boost-experiment": base.boostExperiment = true
        case "--input": base.input = try argument()
        case "--seed": base.seed = try argument()
        case "--trials": trials = try argument()
        case "--duration": base.durationMs = try argument()
        case "--exposure": base.exposureMs = try argument(); exposureSet = true
        case "--remove-input": base.silence = true
        case "--delay": base.delayMs = try argument()
        case "--speed": base.speed = try argument()
        case "--turn": base.maxTurn = try argument()
        case "--distance": base.distance = try argument()
        case "--offset": base.offset = try argument()
        case "--size": base.size = try argument()
        case "--stimulus-speed": base.stimulusSpeed = try argument()
        case "--history": history = true
        case "--body":
            guard let body = LabBody(rawValue:try argument()) else { throw Failure("Unknown body") }
            base.body = body
            base.brake = body == .walk ? .dnp09 : .none
        case "--decoder":
            guard let decoder = LabDecoder(rawValue:try argument()) else { throw Failure("Unknown decoder") }
            base.decoder = decoder
        case "--no-brake": suppressBrake = true
        case "--gap": base.gapMs = try argument()
        case "--interrupt": base.perturb = try argument()
        case "--alternate": base.alternate = true
        case "--pulse": base.pulseMs = try argument()
        case "--isolated": base.isolated = true
        case "--straight": base.straight = true; base.openLoop = true
        case "--open": base.openLoop = true
        case "--pairs": both = true
        case "--trace": trace = true
        default: throw Failure("Unknown lab option: "+item)
        }
    }
    guard (1...100).contains(trials) else { throw Failure("Trials must be in 1...100") }
    if !exposureSet { base.exposureMs = base.durationMs }
    if suppressBrake { base.brake = .none }
    let lab = try LabExperiment(config:base)
    lab.keepCollision = history
    let encoder = JSONEncoder()
    func emit<T:Encodable>(_ record:T) throws {
        var bytes = try encoder.encode(record)
        bytes.append(10)
        try FileHandle.standardOutput.write(contentsOf:bytes)
    }
    for i in 0..<trials {
        for scene in scenarios {
            for mirror in both ? [false,true] : [false] {
                for name in modes {
                    var c = base
                    c.seed += i; c.scene = scene; c.mirror = mirror
                    c.shared = name == "shared"
                    c.retina = name.hasPrefix("retina")
                    c.coherent = name.hasSuffix("edges")
                    c.visual = c.coherent || c.retina || name.hasPrefix("visual")
                    c.spread = name.hasSuffix("spread")
                    try lab.reset(c)
                    while !lab.plant.done {
                        let sample = try lab.step(render:false)
                        if trace { try emit(sample.trace) }
                    }
                    try emit(lab.summary)
                }
            }
        }
    }
}

func labCheck() throws {
    var c = LabConfig()
    c.scene = .frontal
    c.visual = true
    var eye = LabEye()
    var parallel = c
    parallel.scene = .parallel; parallel.stimulusSpeed = parallel.speed
    var plant = LabPlant(parallel)
    _ = eye.sample(plant,sensitivity:1.45)
    plant.advance(bearing:Vec(1,0))
    guard eye.sample(plant,sensitivity:1.45).drive.threat.max() < 0.001 else { throw Failure("Parallel motion generated looming") }
    eye = LabEye()
    plant = LabPlant(c)
    _ = eye.sample(plant,sensitivity:1.45)
    plant.advance(bearing:Vec(1,0))
    let threat = eye.sample(plant,sensitivity:1.45).drive.threat
    guard threat.x > 0, threat.x == threat.y, plant.heading == 0 else { throw Failure("Symmetric approach failed") }
    c.distance = 20
    eye = LabEye()
    guard eye.sample(LabPlant(c),sensitivity:1).patches.isEmpty else { throw Failure("Off-field leakage") }
    c.distance = 4.5
    c.scene = .target
    let lab = try LabExperiment(config:c)
    var first = [Float]()
    for i in 0...1 {
        try lab.reset(c)
        for j in 0..<20 {
            let r = try lab.step(render:i == 1)
            if i == 0 { first.append(r.trace.steering) }
            guard abs(first[j]-r.trace.steering) < 0.0001,
                  r.trace.populationsHz["DNa12"] == [r.trace.turnHz.x,r.trace.turnHz.y],
                  r.trace.populationsHz["DNp01"] == [r.trace.escapeHz.x,r.trace.escapeHz.y] else {
                throw Failure("Reset/render equivalence or passive readout failed")
            }
        }
    }
    var view = LabPlant(c)
    view.discs = [LabDisc(center:Vec(3,0),radius:0.7),LabDisc(center:Vec(5,0),radius:0.2)]
    let projected = LabRetina.project(view,previous:[])
    view.discs.removeLast()
    let foreground = LabRetina.project(view,previous:[])
    guard projected.count == 1, foreground.first?.span == projected.first?.span,
          projected.first?.elevation == foreground.first?.elevation else { throw Failure("Hidden surface leaked") }
    view.discs[0].center = Vec(2.9,0.09)
    let moved = LabRetina.project(view,previous:foreground)
    guard (moved.first?.expansion ?? 0) > 0, (moved.first?.slip ?? 0) > 0 else { throw Failure("Retinal motion failed") }
    var motor = LabMotor()
    var stop: LabAct?
    for _ in 0..<4 {
        stop = motor.decode(bearing:Vec(1,0),turn:0,common:25,body:.walk,decoder:.velocity,brake:.dnp09,limit:3.2)
    }
    guard stop?.speedFraction == 0, stop?.yawRate == 0 else { throw Failure("Common drive forced yaw or failed to brake.") }
    print("Lab OK: field limits, parallel vs radial motion, symmetry, delay, reset, rendering, exact v783 readouts")
}

func labBearing(_ plant:LabPlant,_ turn:Float,_ escape:Float,_ target:Target,_ previousCursor:inout Vec?) throws -> Vec {
        let scene = VisionReading(head:Vec(320,240),forward:plant.forward,tracked:false,poseTime:0,
            world:.empty,hud:[],scale:16,foodBySide:.zero,foreignBySide:.zero,boundaryBySide:.zero,loomingBySide:.zero,
            drive:Drive(),foodSectors:[],obstacleStimuli:[],menu:false,width:640,height:480,worldTime:0)
        guard let cursor = scene.cursor(turn,target:target,escapeFraction:escape) else {
            throw Failure("Не удалось вычислить угол поворота.")
        }
        let raw = Vec(Float(cursor.x)-320,Float(cursor.y)-240)
        let aim = previousCursor.map { $0 + (raw - $0) * Float(1-exp(-0.020/0.024)) } ?? raw
        previousCursor = aim
        return aim
}
