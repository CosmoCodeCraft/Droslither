import Foundation
import simd

struct SensoryPose {
    let head, forward: SIMD2<Float>
    let scale, fieldSide: Float

    func azimuth(_ delta: SIMD2<Float>) -> Float {
        atan2(forward.x * delta.y - forward.y * delta.x, simd_dot(forward, delta))
    }
}

struct FoodStimulus {
    var sectors: [Float] = []
    var sides = SIMD2<Float>.zero
    var input = SIMD2<Float>.zero
}

func encodeFood(_ particles: [FoodParticle], pose: SensoryPose, sensitivity: Float, legacy: Bool = false) -> FoodStimulus {
    let count = 16
    let angularStep = 2 * Float.pi / Float(count)
    let reach = min(pose.fieldSide * 0.58, max(pose.scale * 13, pose.fieldSide * 0.20))
    var bins = [Float](repeating: 0, count: count)
    for particle in particles {
        let offset = particle.position - pose.head
        let distance = simd_length(offset)
        guard distance > 1, distance < reach else { continue }
        let angle = pose.azimuth(offset)
        let scaled = angle / angularStep
        let lower = Int(floor(scaled))
        let fraction = scaled - Float(lower)
        let frontage = 0.12 + 0.88 * pow(max(0, (cos(angle) + 1) * 0.5), 2)
        let proximity = pow(1 - distance / reach, 2)
        let salience = particle.relativeValue * particle.confidence * frontage * proximity
        bins[(lower + count) % count] += salience * (1 - fraction)
        bins[(lower + 1 + count) % count] += salience * fraction
    }
    var sides = SIMD2<Float>.zero
    for i in bins.indices {
        let neighborhood = bins[(i + count - 1) % count] + bins[(i + 1) % count]
        let local = bins[i] * (1 + 0.28 * min(1, neighborhood))
        let pan = min(1, max(-1, sin(Float(i) * angularStep) * 1.42))
        let weights = SIMD2(0.5 - pan * 0.5, 0.5 + pan * 0.5)
        sides += weights * (1 - exp(-0.65 * local))
    }
    let common = min(sides.x, sides.y)
    let contrast = sides - SIMD2(repeating: common)
    // Common stimulation is bounded; directional contrast keeps a separate range.
    let baseline: Float = (legacy ? 0.14 : 0.5) * (1 - exp(-common * sensitivity))
    let differential = (contrast / (contrast + SIMD2(repeating: 0.48 / sensitivity))) * (0.98 - baseline)
    return FoodStimulus(sectors: bins, sides: sides, input: differential + SIMD2(repeating: baseline))
}

struct ObstacleStimulus: Encodable {
    let kind: String
    let distanceBodyWidths, azimuthRadians, confidence: Float
    let relativeClosingBodyWidthsPerSecond, independentClosingBodyWidthsPerSecond: Float?
    let leftContribution, rightContribution: Float
}

struct ThreatStimulus {
    var staticInput = SIMD2<Float>.zero
    var dynamicInput = SIMD2<Float>.zero
    var obstacles: [ObstacleStimulus] = []
}

func encodeThreat(_ points: [SIMD2<Float>], prior: [SIMD2<Float>], pose: SensoryPose,
                  previousHead: SIMD2<Float>?, elapsed: Float?, cameraShift: SIMD2<Float>?,
                  kind: String, confidence: Float, owners:[Int] = [], priorOwners:[Int] = []) -> ThreatStimulus {
    let reach = min(pose.fieldSide * 0.64, max(pose.scale * 12, pose.fieldSide * 0.32))
    var result = ThreatStimulus()
    var occupancy = SIMD2<Float>.zero
    for (index,point) in points.enumerated() {
        let delta = point - pose.head
        let distance = simd_length(delta)
        guard distance > 0.1, distance < reach else { continue }
        let angle = pose.azimuth(delta)
        let pan = min(1, max(-1, sin(angle) * 1.36))
        let sides = SIMD2(0.5 - 0.5 * pan, 0.5 + 0.5 * pan)
        let proximity = pow(1 - distance / reach, 1.6)
        let angleWeight = 0.33 + 0.67 * (cos(angle) + 1) * 0.5
        let weight = proximity * angleWeight * confidence
        let staticContribution = sides * weight
        result.staticInput = simd_max(result.staticInput, staticContribution)
        occupancy += staticContribution
        var relative: Float?
        var independent: Float?
        if let previousHead, let elapsed, (0.012...0.17).contains(elapsed), !prior.isEmpty {
            let projected = point - (cameraShift ?? (pose.head - previousHead))
            let direction = delta / distance
            var best: SIMD2<Float>?
            var error = pow(pose.scale * 0.8 + elapsed * pose.scale * 22, 2)
            for (previous,candidate) in prior.enumerated() {
                if !owners.isEmpty || !priorOwners.isEmpty {
                    guard owners.indices.contains(index), priorOwners.indices.contains(previous),
                          owners[index] == priorOwners[previous] else { continue }
                }
                let offset = candidate - previousHead
                let length = simd_length(offset)
                guard length > 0.1, simd_dot(offset / length, direction) > 0.92 else { continue }
                let candidateError = simd_distance_squared(candidate, projected)
                if candidateError < error { best = candidate; error = candidateError }
            }
            if let best {
                let units = pose.scale * elapsed
                relative = (simd_distance(best, previousHead) - distance) / units
                if let cameraShift, kind == "body" {
                    independent = simd_dot(best + cameraShift - point, direction) / units
                }
            }
        }
        // Inverse time to contact gives the same response to equivalent
        // retinal expansion at different zoom levels and absolute velocities.
        let distanceWidths = distance / pose.scale
        let closing = 1 - exp(-max(0, (relative ?? 0)) / max(0.5, distanceWidths))
        let dynamicContribution = staticContribution * closing
        result.dynamicInput = simd_max(result.dynamicInput, dynamicContribution)
        result.obstacles.append(ObstacleStimulus(kind: kind, distanceBodyWidths: distance / pose.scale,
            azimuthRadians: angle, confidence: confidence, relativeClosingBodyWidthsPerSecond: relative,
            independentClosingBodyWidthsPerSecond: independent, leftContribution: staticContribution.x * 0.72 + dynamicContribution.x * 0.9,
            rightContribution: staticContribution.y * 0.72 + dynamicContribution.y * 0.9))
    }
    // Broad surfaces add occupancy evidence, but saturation must preserve
    // Drive's [0, 1] contract even when many nearby samples agree.
    result.staticInput = simd_min(SIMD2(repeating: 1),
        result.staticInput * 0.83 + simd_min(result.staticInput, occupancy * 0.17))
    return result
}

func motionDrive(_ shift:Vec,_ heading:Vec,_ scale:Float,_ dt:Float) -> Vec {
    guard (0.012...0.17).contains(dt) else { return .zero }
    let motion = shift * (0.037 / dt)
    let lateral = heading.x*motion.y-heading.y*motion.x
    let intensity = min(0.64,simd_length(motion)/max(5,scale))
    let pan = min(1,max(-1,lateral/max(2,scale*0.52)))
    return Vec(0.5-pan*0.5,0.5+pan*0.5)*intensity
}

func sensoryProbe() throws {
    let pose = SensoryPose(head: .zero, forward: SIMD2(1, 0), scale: 16, fieldSide: 360)
    func pellet(_ x: Float, _ y: Float) -> FoodParticle {
        FoodParticle(position: SIMD2(x, y), diameter: 5, relativeValue: 1.2, confidence: 1)
    }
    let symmetric = encodeFood([pellet(30, -17), pellet(30, 17)], pose: pose, sensitivity: 1.45)
    let trail = encodeFood([pellet(30, -17), pellet(38, -22), pellet(46, -27), pellet(30, 17)],
                           pose: pose, sensitivity: 1.45)
    guard symmetric.sectors.count == 16, symmetric.input.x > 0.025,
          abs(symmetric.input.x - symmetric.input.y) < 0.001,
          trail.input.x > trail.input.y + 0.15 else { throw Failure("Food sector symmetry or trail encoding failed.") }

    func rate(_ offsets:[Float], _ old:Bool)->Vec {
        let items=offsets.map { FoodParticle(position:Vec(64,$0*16),diameter:5,relativeValue:1,confidence:1) }
        return encodeFood(items,pose:pose,sensitivity:1.45,legacy:old).input*104
    }
    print("Food Hz old/new center, paired, single",rate([0],true),rate([0],false),rate([-1,1],true),rate([-1,1],false),rate([1],true))
    guard rate([0],true).max()<8, rate([-1,1],true).max()<8,
        rate([0],false).min()>8,rate([-1,1],false).min()>8,
        rate([1],false).y>rate([1],false).x,
        encodeThreat([Vec(20,0)],prior:[Vec(28,0)],pose:pose,previousHead:.zero,elapsed:0.03,cameraShift:.zero,
            kind:"body",confidence:1,owners:[5],priorOwners:[3]).dynamicInput == .zero else { throw Failure("Dead zone or identity regression") }
    let closeWall = Array(repeating: SIMD2<Float>(1, 6), count: 48)
    let wall = encodeThreat(closeWall, prior: [], pose: pose, previousHead: nil,
                            elapsed: nil, cameraShift: nil, kind: "boundary", confidence: 0.97)
    guard wall.staticInput.max() <= 1,
          combineThreat(staticInput: wall.staticInput, looming: SIMD2(repeating: 0.97)).max() <= 1 else {
        throw Failure("Dense obstacle exceeded the neural input range.")
    }

    let obstacle = SIMD2<Float>(34, 21)
    let stationary = encodeThreat([obstacle], prior: [obstacle], pose: pose, previousHead: .zero,
                                  elapsed: 1 / 30, cameraShift: nil, kind: "boundary", confidence: 0.9)
    let fast = encodeThreat([obstacle], prior: [SIMD2(39, 24)], pose: pose, previousHead: .zero,
                            elapsed: 1 / 30, cameraShift: nil, kind: "boundary", confidence: 0.9)
    let slow = encodeThreat([obstacle], prior: [SIMD2(39, 24)], pose: pose, previousHead: .zero,
                            elapsed: 1 / 15, cameraShift: nil, kind: "body", confidence: 0.9)
    let flank = encodeThreat([SIMD2(-12, 14)], prior: [], pose: pose, previousHead: nil,
                             elapsed: nil, cameraShift: nil, kind: "body", confidence: 0.9)
    guard stationary.staticInput.y > 0.15, stationary.dynamicInput.y == 0,
          fast.dynamicInput.y > slow.dynamicInput.y, slow.dynamicInput.y > 0.05,
          flank.staticInput.y > 0.10 else { throw Failure("Static, flank or time-normalized looming response failed.") }
}

func combineThreat(staticInput: SIMD2<Float>, looming: SIMD2<Float>) -> SIMD2<Float> {
    let one = SIMD2<Float>(repeating: 1)
    return one - (one - staticInput * 0.72) * (one - looming * 0.90)
}
