import CoreGraphics
import Foundation
import simd

// A deterministic local kinematic test. The plant models bounded turn rate,
// fixed motor transport delay, and circular collision surfaces in body widths.
func behaviorProbe() throws {
    let brain = try Brain(Bundle.main.resourceURL!, settings: Settings.load())
    let crop = CGRect(x: 0, y: 0, width: 640, height: 480)
    let target = Target(id: 0, pid: 0, window: crop, crop: crop, displayBounds: crop,
                        display: 0, displayPixels: crop.size, inset: 15, title: "")
    let center = SIMD2<Float>(320, 240)
    print("scenario,mirror,survivalMs,pellets,firstCorrectSteeringMs,escapeRequests")
    typealias Point = SIMD2<Float>
    for scenario in ["food", "body", "boundary", "conflict", "frontal"] {
        for side: Float in [-1, 1] {
            brain.reset()
            var position = Point.zero
            var heading: Float = 0
            var previousHead: Point?
            var previousObstacle: [Point] = []
            var hits = 0
            var firstCorrect: Int?
            var alive = 3000
            var delay: [Point] = []
            var escapeRequests = 0
            let body = Point(4.5, scenario == "frontal" ? 0 : side * 0.65)
            let foodSide = scenario == "conflict" ? side : -side
            var pellets = (0..<10).map { i in Point(2.8 + Float(i) * 0.42, foodSide * (1.1 + Float(i) * 0.14)) }
            if scenario != "food", scenario != "conflict" { pellets = [] }
            for tick in 1...150 {
                let forward = Point(cos(heading), sin(heading))
                let food = pellets.map { FoodParticle(position: $0, diameter: 0.25, relativeValue: 1, confidence: 1) }
                var obstacle: [Point] = []
                if scenario == "boundary" {
                    obstacle = (-14...14).map { Point(4.5 - side * Float($0) * 0.225, Float($0) * 0.4) }
                } else if scenario != "food" {
                    let delta = body - position
                    obstacle = [body - delta / max(0.001, simd_length(delta)) * 0.67]
                }
                let pose = SensoryPose(head: position, forward: forward, scale: 1, fieldSide: 30)
                let f = encodeFood(food, pose: pose, sensitivity: 1.45)
                let t = encodeThreat(obstacle, prior: previousObstacle, pose: pose,
                                     previousHead: previousHead, elapsed: 0.02, cameraShift: .zero,
                                     kind: scenario == "boundary" ? "boundary" : "body", confidence: 0.95)
                previousHead = position
                previousObstacle = obstacle
                let drive = Drive(food: f.input, threat: combineThreat(staticInput: t.staticInput, looming: t.dynamicInput))
                guard let reading = brain.step(drive, render: false, fixedSteps: 20) else { throw Failure("Behavior probe lost model output in \(scenario) \(side) at \(tick * 20) ms: \(drive).") }
                // Use a displaced visible head to exercise the distinct game input origin.
                let scene = VisionReading(head: center + Point(0, 40), forward: forward, tracked: false, poseTime: 0,
                    world: .empty, hud: [], scale: 16, foodBySide: .zero, foreignBySide: .zero,
                    boundaryBySide: .zero, loomingBySide: .zero, drive: drive, foodSectors: [], obstacleStimuli: [],
                    menu: false, width: 640, height: 480, worldTime: 0)
                guard let cursor = scene.cursor(reading.angle, target: target, escapeFraction: reading.escapeFraction) else { throw Failure("Behavior probe lost cursor output.") }
                let bearing = Point(Float(cursor.x), Float(cursor.y)) - center
                let expectedYaw = reading.angle * (0.74 + 0.66 * reading.escapeFraction)
                guard abs(pose.azimuth(bearing) - expectedYaw) < 0.001 else {
                    throw Failure("Viewport heading differs from decoded neural steering.")
                }
                delay.append(bearing)
                if reading.boost { escapeRequests += 1 }
                if firstCorrect == nil, scenario != "frontal", reading.angle * -side >= 0.16 { firstCorrect = tick * 20 }
                if delay.count > 3 {
                    let aim = delay.removeFirst()
                    let error = pose.azimuth(aim)
                    heading += min(0.064, max(-0.064, error))
                    position += Point(cos(heading), sin(heading)) * 0.085
                }
                pellets.removeAll {
                    if simd_distance($0, position) > 0.43 { return false }
                    hits += 1
                    return true
                }
                if (scenario == "boundary" && position.x + side * position.y * 0.5625 > 4.14)
                    || (scenario != "food" && scenario != "boundary" && simd_distance(body, position) < 0.98) {
                    alive = tick * 20
                    break
                }
            }
            print("\(scenario),\(Int(side)),\(alive),\(hits),\(firstCorrect.map(String.init) ?? "-"),\(escapeRequests)")
        }
    }
}
