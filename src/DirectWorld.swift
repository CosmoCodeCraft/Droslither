import Foundation
import simd

// Browser coordinates are camera pixels. Anchor at the independently verified
// head in the calibrated capture. No browser coordinates reach the mouse API.
extension SafariSnapshot {
    func project(head: SIMD2<Float>, forward: SIMD2<Float>, scale: Float,
                 width: Int, height: Int, setting: PerceptionSettings) -> WorldFrame? {
        guard valid, width > 0, height > 0 else { return nil }
        let screen = SIMD2(Float(width), Float(height))
        let cameraSize = SIMD2(camera[3], camera[4])
        let factors = screen / cameraSize
        let playerXY = SIMD2(pose[0], pose[1])
        let projected = ((playerXY - SIMD2(camera[0], camera[1])) * camera[2] + cameraSize / 2) * factors
        let px = camera[2] * min(factors.x, factors.y)
        guard let widths, let ids, let radiusWorld = radius else { return nil }
        guard (0.76...1.32).contains(factors.x / factors.y),
              simd_distance(head, projected) < max(scale * 2.5, screen.min() * 0.12),
              simd_dot(forward, SIMD2(cos(pose[2]), sin(pose[2]))) > 0.20 else { return nil }
        func xy(_ row: [Float]) -> SIMD2<Float> { head + (SIMD2(row[0], row[1]) - playerXY) * camera[2] * factors }
        func visible(_ p: SIMD2<Float>) -> Bool {
            p.x >= 0 && p.y >= 0 && p.x < screen.x && p.y < screen.y
        }
        let particles = (food + prey).compactMap { item -> FoodParticle? in
            let point = xy(item)
            guard visible(point) else { return nil }
            let value = min(4, max(0.25, item[2] / 5 * setting.foodValueScale))
            return FoodParticle(position: point, diameter: min(scale, max(2, item[2] * px)),
                                relativeValue: value, confidence: 1)
        }
        // Store nearest occupied surface per bearing to bound looming comparisons.
        struct Surface {
            var runs: [MaskRun] = []
            var bins = [SIMD2<Float>?](repeating: nil, count: 48)
            mutating func add(_ p: SIMD2<Float>, head: SIMD2<Float>, radius: Float, width: Int) {
                let v = p - head
                let d = simd_length(v)
                guard d > 0.1 else { return }
                let edge = head + v * (max(0.25, d - radius) / d)
                let bin = min(47, max(0, Int((atan2(v.y,v.x) + Float.pi) * (24 / Float.pi))))
                if bins[bin].map({ simd_distance_squared(head, edge) < simd_distance_squared(head,$0) }) ?? true {
                    bins[bin] = edge
                }
                let x = max(0,Int(p.x-radius))
                runs.append(MaskRun(x: x, y: Int(p.y), length: max(1,min(width,Int(p.x+radius)+1)-x)))
            }
            func points(_ h: SIMD2<Float>) -> [SIMD2<Float>] {
                bins.compactMap { $0 }.sorted { simd_distance_squared(h,$0) < simd_distance_squared(h,$1) }
            }
        }
        var body = Surface(), rim = Surface()
        var heads: [SIMD2<Float>] = []
        var count = 0
        var owners = [Vec:Int]()
        for (slot,snake) in snakes.enumerated() {
            let radius = widths[slot]*px*0.5
            var local = Surface()
            var previous: SIMD2<Float>?
            let start = body.runs.count
            for (index, item) in snake.enumerated() {
                let p = xy(item)
                if index == 0, visible(p) { heads.append(p) }
                let a = previous ?? p
                previous = p
                let gap = simd_distance(a, p)
                // Never bridge distant segments across a discontinuity in the client's point list.
                let steps = gap > 6 * radius * 2 ? 1 : min(48, max(1, Int(ceil(gap / 2))))
                for j in 1...steps {
                    let q = a + (p-a) * (Float(j) / Float(steps))
                    if visible(q) {
                        local.add(q,head:head,radius:radius,width:width)
                    }
                }
                guard body.runs.count + local.runs.count < 25000 else { return nil }
            }
            body.runs += local.runs
            for (bin,edge) in local.bins.enumerated() {
                guard let edge else { continue }
                if body.bins[bin].map({simd_distance_squared(head,edge)<simd_distance_squared(head,$0)}) ?? true {
                    body.bins[bin]=edge
                    owners[edge]=ids[slot]
                }
            }
            if body.runs.count > start { count += 1 }
        }
        // Slither's positive quadrant convention places the circle center at (grd,grd).
        let center = SIMD2<Float>(repeating: camera[5])
        let v = playerXY - center
        let r = radiusWorld * px, dist = simd_length(v) * px
        if r > 0, dist > 0, abs(r-dist) <= simd_length(screen), dist <= r + scale {
            let theta = atan2(v.y, v.x)
            let step = max(0.0000001, min(0.1, 1.5 / r))
            let extent = min(1400, Int(ceil(min(Float.pi, 2 * simd_length(screen) / r) / step)))
            for i in -extent...extent {
                let t = theta + Float(i) * step
                let p = head + (SIMD2(cos(t),sin(t))*radiusWorld-v)*camera[2]*factors
                if visible(p) { rim.add(p, head: head, radius: 1, width: width) }
            }
        }
        let occupied = body.points(head), edge = rim.points(head)
        return WorldFrame(food: particles, clusters: foodClusters(particles, scale: scale), player: [],
            foreign: BodyObservation(runs: body.runs, nearest: occupied.first, sectors: occupied, count: count, uncertainSectors: [], owners:occupied.map { owners[$0]! }),
            foreignHeads: heads, boundary: BoundaryObservation(exterior: [], contour: rim.runs, nearest: edge.first,
                sectors: edge, candidates: [], provisional: [], provisionalSectors: []), uncertain: [])
    }
}

func directWorldProbe() throws {
    let snapshot = SafariSnapshot(seq: 1, player: 10, pose: [1960,1000,0], camera: [1960,1000,1,640,360,1000],
        food: [[1980,980,7], [4500,1000,2]], prey: [[1992,978,6]], snakes: [[[1990,1018],[1950,1018]]],ids:[11],widths:[16],playerWidth:16,radius:1000)
    let head = SIMD2<Float>(320,180), forward = SIMD2<Float>(1,0)
    let pose = SensoryPose(head: head, forward: forward, scale: 16, fieldSide: 360)
    guard let w = snapshot.project(head: head, forward: forward, scale: 16, width: 640, height: 360, setting: PerceptionSettings()),
          w.food.count == 2, w.foreign.count == 1, w.foreignHeads.first == SIMD2(350,198),
          w.foreign.runs.count > 10, let wall = w.boundary.nearest, abs(wall.x - 360) < 2,
          snapshot.project(head: head, forward: -forward, scale: 16, width: 640, height: 360, setting: PerceptionSettings()) == nil
    else { throw Failure("World projection or pose validation failed.") }
    var enlarged = snapshot
    enlarged.widths = [32]; enlarged.radius = 990
    guard let large = enlarged.project(head:head,forward:forward,scale:16,width:640,height:360,setting:PerceptionSettings()),
          large.foreign.owners.allSatisfy({$0==11}), let a = large.foreign.nearest, let b = w.foreign.nearest,
          abs(simd_distance(b,head)-simd_distance(a,head)-8)<0.1,
          abs((large.boundary.nearest?.x ?? 0)-350)<2 else { throw Failure("Diameter or independent boundary projection") }
    enlarged.radius=nil
    guard !enlarged.valid else { throw Failure("Unknown radius accepted") }
    let food = encodeFood(w.food, pose: pose, sensitivity: 1.45)
    let threat = encodeThreat(w.foreign.sectors, prior: [], pose: pose, previousHead: nil, elapsed: nil,
        cameraShift: nil, kind: "body", confidence: 0.9)
    guard food.input.x > food.input.y, threat.staticInput.y > threat.staticInput.x else {
        throw Failure("World stimulus polarity failed.")
    }
    print("Direct world OK: camera, body, food, prey, rim, mismatch rejection and sensory polarity")
}
