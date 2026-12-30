import Foundation
import simd

typealias Vec = SIMD2<Float>

enum LabScene: String, CaseIterable, Codable {
    case empty, target, symmetric, trail, choice, expanding, frontal, flank, crossing, parallel, wall, conflict, barrier, sweeping, approach
    case arc, parallelFood, remains, forage, passage
    var title: String {
        switch self {
        case .passage: return "Узкий проход"
        case .arc: return "Дуга границы"
        case .parallelFood: return "Две цепочки"
        case .remains: return "Скопление"
        case .forage: return "Арена с пополнением"
        case .barrier: return "Длинная преграда"
        case .sweeping: return "Подвижная преграда"
        case .approach: return "Встречное движение"
        case .empty: return "Пустое поле"
        case .target: return "Одна цель"
        case .symmetric: return "Симметричные цели"
        case .trail: return "Цепочка"
        case .choice: return "Две разные цели"
        case .expanding: return "Расширение"
        case .frontal: return "Лобовое препятствие"
        case .flank: return "Боковое препятствие"
        case .crossing: return "Пересечение"
        case .parallel: return "Параллельное движение"
        case .wall: return "Граница"
        case .conflict: return "Цель и препятствие"
        }
    }
}

struct LabConfig: Codable {
    var scene = LabScene.trail
    var dynamics = "legacy"
    var input = "periodic"
    var shared = false
    var motionOnset: Float?
    var boostExperiment: Bool?
    var silence = false
    var visual = false
    var retina = false
    var coherent = false
    var straight = false
    var spread = false
    var body = LabBody.snake
    var decoder = LabDecoder.bearing
    var brake = LabBrake.none
    var pulseMs = 0
    var isolated = false
    var gapMs = 0
    var perturb = "none"
    var alternate = false
    var openLoop = false
    var mirror = false
    var seed = 1
    var durationMs = 3000
    var delayMs = 60
    var speed: Float = 4.25
    var maxTurn: Float = 3.2
    var distance: Float = 4.5
    var offset: Float = 1.1
    var size: Float = 1
    var stimulusSpeed: Float = 3
    var exposureMs = 3000
    var side: Float { mirror ? -1 : 1 }

    func validate() throws {
        guard (!straight || openLoop), (0...60000).contains(gapMs), gapMs.isMultiple(of:20),
              ["none","g","spikes"].contains(perturb),
              (gapMs == 0 && perturb == "none" && !alternate || openLoop && pulseMs > 0),
              body == .walk || brake == .none, (0...60000).contains(pulseMs), pulseMs.isMultiple(of:20),
              pulseMs == 0 || openLoop, !isolated || pulseMs > 0,
              (0...1_000_000).contains(seed), (20...60000).contains(durationMs),
              (20...60000).contains(exposureMs), (0...500).contains(delayMs),
              [durationMs,exposureMs,delayMs].allSatisfy({$0.isMultiple(of:20)}),
              (0...12).contains(speed), (0.1...12).contains(maxTurn),
              (1...24).contains(distance), (0...15).contains(offset),
              (0.25...4).contains(size), (0...12).contains(stimulusSpeed) else {
            throw Failure("Проверьте диапазоны параметров. Время задаётся с шагом 20 мс.")
        }
        guard motionOnset.map({ (1...8).contains($0) }) ?? true,
              boostExperiment != true || body == .snake,
              ["legacy","exact","scale"].contains(dynamics),
              ["periodic","random","additive","additive-random"].contains(input),
              !(input.contains("random") && spread),
              !(input.contains("additive") && dynamics != "exact") else {
            throw Failure("Проверьте совместимость динамики и стимуляции.")
        }
        #if !LAB_DYNAMICS
        guard dynamics == "legacy" && input == "periodic" else { throw Failure("Обновите локальный модуль Metal.") }
        #endif
        #if !LAB_PHASE
        if spread { throw Failure("В локальной сборке нет поддержки распределения фаз.") }
        #endif
    }
}

struct LabDisc {
    var center: Vec
    var radius: Float
    var velocity = Vec.zero
    var growth: Float = 0
    var contrast: Float = 1
    var collectible = false
}

struct LabPlant {
    static let dt: Float = 0.02
    let config: LabConfig
    var discs = [LabDisc]()
    var wallNormal: Vec?
    var wallOffset: Float = 0
    var position = Vec.zero
    var heading: Float = 0
    var forward: Vec { Vec(cos(heading),sin(heading)) }
    var delay = [LabAct]()
    var executed: LabAct?
    var travelled: Float = 0
    var stoppedMs = 0
    var actualSpeed: Float = 0
    var elapsed = 0
    var collected = 0
    var clearance: Float?
    var collision: String?
    var done: Bool { elapsed >= config.durationMs || collision != nil }

    init(_ c: LabConfig) {
        config = c
        // One seeded nuisance variable per pair. Reflection never changes range.
        var x = UInt64(c.seed) &* 6364136223846793005 &+ 1442695040888963407
        x ^= x >> 33
        let jitter = c.seed == 0 ? 0 : (Float(x % 1001)/1000 - 0.5)*0.6
        let d = c.distance + jitter, y = c.side*c.offset
        func pellet(_ a: Float, _ b: Float, _ scale: Float = 1) -> LabDisc {
            LabDisc(center:Vec(a,b),radius:0.16*c.size*scale,collectible:true)
        }
        let obstacle = LabDisc(center:Vec(d,y*0.6),radius:0.67*c.size)
        switch c.scene {
        case .parallelFood,.remains:
            for i in 0..<14 {
                let a = d-1.5+Float(i)*0.45
                if c.scene == .parallelFood { discs += [pellet(a,y),pellet(a,-y)] }
                else { discs.append(pellet(d+Float(i%4)*0.45,y+Float(i/4)*0.45*c.side,1.45)) }
            }
        case .arc,.forage:
            let radius: Float = c.scene == .arc ? d : 13
            let count = Int(ceil(2*Float.pi*radius/0.55))
            for i in 0..<count {
                let angle = Float(i)*2*Float.pi/Float(count)
                discs.append(LabDisc(center:radius*Vec(cos(angle),sin(angle)),radius:0.34,contrast:0.72))
            }
            if c.scene == .forage {
                for i in -6...6 {
                    discs.append(LabDisc(center:Vec(d,Float(i)*0.5*c.side-y*2),radius:c.size*0.43,
                        velocity:Vec(0,c.side*c.stimulusSpeed)))
                }
                for i in 0..<24 { discs.append(pellet(Float(i%8)-3,Float(i/8)*3-3)) }
                discs.removeAll { $0.collectible && simd_length($0.center)<1 }
            }
        case .passage:
            let gap = max(0.95, 0.8*c.size+0.65)
            for i in 0..<18 {
                let x = d+Float(i)*0.45
                for side: Float in [-1,1] {
                    discs.append(LabDisc(center:Vec(x, y+side*gap),radius:0.45*c.size,contrast:0.75))
                }
                if i.isMultiple(of:2) { discs.append(pellet(x,y)) }
            }
        case .barrier,.sweeping:
            let moving = c.scene == .sweeping
            for i in 0...24 {
                let delta = Float(i)*0.42 - (moving ? 3.5 : 0.5)
                discs.append(LabDisc(center:Vec(d,y*0.6+c.side*delta), radius:0.5*c.size,
                    velocity:Vec(0,moving ? c.side*c.stimulusSpeed : 0), contrast:0.7))
            }
        case .approach:
            discs = [LabDisc(center:Vec(d,0),radius:obstacle.radius,velocity:Vec(-c.stimulusSpeed,0))]
        case .empty: break
        case .target: discs = [pellet(d,y)]
        case .symmetric: discs = [pellet(d,y),pellet(d,-y)]
        case .choice: discs = [pellet(d,y,1.6),pellet(d+1,-y)]
        case .trail,.conflict:
            for i in 0..<10 { discs.append(pellet(d-1.7+Float(i)*0.42,y+c.side*Float(i)*0.14)) }
            if c.scene == .conflict { discs.append(obstacle) }
        case .frontal: discs = [LabDisc(center:Vec(d,0),radius:obstacle.radius)]
        case .flank: discs = [obstacle]
        case .wall:
            wallNormal = simd_normalize(Vec(1,c.side*0.56))
            wallOffset = d*wallNormal!.x
        case .parallel: discs = [LabDisc(center:Vec(d,y),radius:obstacle.radius,velocity:Vec(c.stimulusSpeed,0))]
        case .crossing: discs = [LabDisc(center:Vec(d,y*3),radius:obstacle.radius,velocity:Vec(0,-c.side*c.stimulusSpeed))]
        case .expanding: discs = [LabDisc(center:Vec(d,y),radius:0.2*c.size,growth:c.stimulusSpeed)]
        }
    }

    // One body width is the diameter of the circular contact surface.
    mutating func advance(bearing: Vec) {
        advance(LabAct(bearing:bearing,yawRate:nil,speedFraction:1))
    }

    mutating func advance(_ act: LabAct) {
        let dt = Self.dt
        if !config.openLoop {
            delay.append(act)
            if delay.count > config.delayMs/20 {
                let command = delay.removeFirst()
                executed = command
                let aim = command.bearing
                let error = atan2(forward.x*aim.y-forward.y*aim.x,simd_dot(forward,aim))
                let limit = config.maxTurn*dt
                let delta = command.yawRate.map { $0 * dt } ?? error
                heading += min(limit,max(-limit,delta))
            }
            actualSpeed = config.speed * (executed?.speedFraction ?? 1)
            travelled += actualSpeed*dt
            if actualSpeed < 0.01 { stoppedMs += 20 }
            position += forward * (actualSpeed*dt)
        }
        if config.openLoop && config.straight {
            actualSpeed = config.speed
            position.x += actualSpeed*dt
            travelled += actualSpeed*dt
        }
        elapsed += 20
        for i in discs.indices {
            discs[i].center += discs[i].velocity*dt
            discs[i].radius += discs[i].growth*dt
        }
        if !config.openLoop {
            for disc in discs where !disc.collectible {
                contact(simd_distance(position,disc.center)-0.5-disc.radius, "disc")
            }
            if let n = wallNormal { contact(wallOffset-simd_dot(n,position)-0.5,"wall") }
            let p = position, before = discs.count
            discs.removeAll { $0.collectible && simd_distance(p,$0.center) <= 0.5+$0.radius }
            collected += before-discs.count
        }
        if config.scene == .forage && elapsed < config.exposureMs && elapsed % 400 == 0 {
            // Predefined schedule independent of agent trajectory.
            let k = Float(elapsed/400+config.seed%997)
            let p = Vec(cos(k*2.4),config.side*sin(k*2.4)) * (3+7*abs(sin(k*0.77)))
            discs.append(LabDisc(center:p,radius:0.16,collectible:true))
        }
        if elapsed >= config.exposureMs { discs.removeAll(); wallNormal = nil }
    }
    private mutating func contact(_ gap: Float, _ kind: String) {
        clearance = min(clearance ?? gap,gap)
        if gap <= 0 { collision = kind }
    }
}

// A visible patch has no object ID, collision flag, reward, velocity or desired turn.
// An overhead observer sees a circular field 30 body widths across. Overlap is
// resolved in the plane, not as occlusion along a fly's 3D line of sight.
struct OpticalPatch: Codable {
    let angle, extent, contrast: Float
    let expansion, slip: Float?
    var span: Float? = nil
    var elevation: Float? = nil
}
struct LabInput {
    var drive = Drive()
    var obstacles = [ObstacleStimulus]()
    var patches = [OpticalPatch]()
}

struct LabEye {
    private var prior = [OpticalPatch]()
    private var oldSurfaces = [Vec]()
    private var oldHead: Vec?

    mutating func sample(_ plant: LabPlant, sensitivity: Float) -> LabInput {
        let c = plant.config, p = plant.position
        if c.retina {
            let visible = LabRetina.project(plant,previous:prior)
            prior = visible
            return LabInput(drive: Self.optical(visible,coherent:c.coherent), patches:visible)
        }
        let pose = SensoryPose(head:p*16,forward:plant.forward,scale:16,fieldSide:480)
        var food = [FoodParticle](), surfaces = [Vec]()
        var patches = [OpticalPatch]()
        func patch(_ center: Vec, radius: Float, contrast: Float) {
            let delta = center-p
            let distance = simd_length(delta)
            guard distance <= 15 else { return }
            let angle = pose.azimuth(delta)
            let extent = 2 * atan2(radius, max(0.001,distance))
            func wrap(_ x: Float) -> Float { atan2(sin(x),cos(x)) }
            // Nearest visible feature in angle/log-size, with no world identity.
            var score: Float = 0.35
            var match: OpticalPatch?
            for prev in prior {
                let cost = abs(wrap(angle-prev.angle)) + abs(log(extent/prev.extent))*0.5
                if cost < score { score = cost; match = prev }
            }
            patches.append(OpticalPatch(angle:angle,extent:extent,contrast:contrast,
                expansion:match.map { log(extent/$0.extent) / LabPlant.dt },
                slip:match.map { wrap(angle-$0.angle) / LabPlant.dt }))
        }
        for disc in plant.discs where simd_distance(disc.center,p) <= 15 {
            patch(disc.center,radius:disc.radius,contrast:disc.contrast)
            if disc.collectible {
                food.append(FoodParticle(position:disc.center*16,diameter:disc.radius*32,
                    relativeValue:min(4,disc.radius/0.16),confidence:disc.contrast))
            } else {
                let delta = disc.center-p
                surfaces.append((disc.center-delta*(disc.radius/max(0.001,simd_length(delta))))*16)
            }
        }
        if let n = plant.wallNormal {
            let tangent = Vec(-n.y,n.x)
            for i in -40...40 {
                let q = n*plant.wallOffset + tangent*(Float(i)*0.5)
                if simd_distance(q,p) <= 15 {
                    surfaces.append(q*16)
                    patch(q,radius:0.25,contrast:0.72)
                }
            }
        }
        defer { prior = patches; oldHead = pose.head; oldSurfaces = surfaces }
        if c.visual { return LabInput(drive: Self.optical(patches,coherent:c.coherent), patches:patches) }
        let f = encodeFood(food,pose:pose,sensitivity:sensitivity,legacy:!c.shared)
        let t = encodeThreat(surfaces,prior:oldSurfaces,pose:pose,previousHead:oldHead,
            elapsed:LabPlant.dt,cameraShift:.zero,kind:plant.wallNormal == nil ? "body" : "boundary",confidence:0.95)
        var drive = Drive(food:f.input,threat:combineThreat(staticInput:t.staticInput,looming:t.dynamicInput))
        if c.shared, let oldHead { drive.flow = motionDrive(oldHead-pose.head,plant.forward,16,LabPlant.dt) }
        return LabInput(drive:drive,obstacles:t.obstacles,patches:patches)
    }

    // Experimental bilateral proxies. Direction of stimulus motion is logged,
    // never interpreted as a preferred motor direction or a T4/T5 subtype.
    static func optical(_ patches: [OpticalPatch], coherent:Bool = false) -> Drive {
        var small = Vec.zero, expansion = Vec.zero
        for item in patches {
            let lateral = sin(item.angle)
            let sides = Vec(0.5-lateral*0.5,0.5+lateral*0.5)
            let size = item.extent
            let local = patches.reduce(0) { count, q in
                let diff = abs(atan2(sin(item.angle-q.angle),cos(item.angle-q.angle)))
                return count + (diff < 0.55*(size+q.extent) ? 1 : 0)
            }
            let selective = min(1,size/0.06)*exp(-pow(size/0.17,2)) / Float(max(1,local))
            let frontal = 0.5+0.5*cos(item.angle)
            small += sides * (selective * item.contrast * frontal)
            let increase = max(0,item.expansion ?? 0)
            // Test bilateral edge divergence against image translation.
            // Weight by visible support. This cannot identify object identity.
            let width = item.span ?? size
            let radial = increase*width*0.5
            let edgeSupport = min(1,max(0,1-abs(item.slip ?? 0)/max(radial,0.0001)))
            let support = sin(min(Float.pi,width)*0.5)*edgeSupport
            let looming = (coherent ? support : 1) * (1-exp(-increase)) * min(1,size/0.30) * item.contrast
            expansion = simd_max(expansion,sides*looming)
        }
        return Drive(food:Vec(1-exp(-small.x),1-exp(-small.y)),threat:expansion)
    }
}
