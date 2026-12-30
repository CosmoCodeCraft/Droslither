import Foundation
import simd

// Ray intersections with upright cylinders and a plane. The 1° panoramic
// horizon has one visible surface per bearing. All columns are opaque at
// eye level, so a hidden object contributes no features to the encoder.
enum LabRetina {
    private struct Hit {
        var depth: Float = 15
        var contrast: Float = 0
        var elevation: Float = 0
        mutating func update(_ d: Float, _ h: Float, _ c: Float) {
            guard d >= 0, d < depth else { return }
            depth = d
            contrast = c
            elevation = 2 * atan2(h,max(0.01,d))
        }
    }
    private static let delta = Float.pi/180
    static func project(_ world: LabPlant, previous: [OpticalPatch]) -> [OpticalPatch] {
        var scan = [Hit](repeating: Hit(), count:360)
        for i in scan.indices {
            let angle = world.heading + (Float(i)-179.5)*delta
            let ray = Vec(cos(angle),sin(angle))
            if let n = world.wallNormal, simd_dot(n,ray) > 0 {
                let depth = (world.wallOffset - simd_dot(n,world.position))/simd_dot(n,ray)
                scan[i].update(depth,1,0.72)
            }
            for obj in world.discs {
                let v = obj.center-world.position
                let a = simd_dot(v,ray)
                let d2 = simd_length_squared(v)
                let sq = obj.radius*obj.radius - (d2-a*a)
                if sq < 0 || a+sqrt(sq) <= 0 { continue }
                scan[i].update(max(0,a-sqrt(sq)),obj.radius,obj.contrast)
            }
        }
        func split(_ a: Hit, _ b: Hit) -> Bool {
            if a.contrast != b.contrast { return true }
            return abs(a.depth-b.depth) > 0.15*max(0.1,min(a.depth,b.depth))
        }
        let start = scan.indices.first { split(scan[($0+359)%360],scan[$0]) } ?? 0
        var result = [OpticalPatch]()
        var i = start
        while i < start+360 {
            var end = i+1
            while end < start+360 && !split(scan[(end-1)%360],scan[end%360]) { end += 1 }
            defer { i = end }
            let hit = scan[((i+end-1)/2)%360]
            if hit.contrast == 0 { continue }
            let width = Float(end-i)*delta
            let center = Float(i-180)*delta + width*0.5
            let theta = atan2(sin(center),cos(center))
            let angularSize = sqrt(width*hit.elevation)
            var best: OpticalPatch?
            var match: Float = 0.42
            for old in previous {
                let diff = abs(atan2(sin(old.angle-theta),cos(old.angle-theta)))
                let cost = diff + 0.4*abs(log(angularSize/old.extent))
                if cost < match { best = old; match = cost }
            }
            let flow = best.map { atan2(sin(theta-$0.angle),cos(theta-$0.angle))/LabPlant.dt }
            let growth = best.map { log(angularSize/$0.extent)/LabPlant.dt }
            result.append(OpticalPatch(angle:theta,extent:angularSize,contrast:hit.contrast,
                expansion:growth,slip:flow,span:width,elevation:hit.elevation))
        }
        return result
    }
}
