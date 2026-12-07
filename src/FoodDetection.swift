import CoreGraphics
import simd

struct FoodDetection {
    let particles: [FoodParticle]
    let protectedPixels: [UInt8]
}

extension Raster {
    // The luminous mask is independent of the body foreground and never undergoes closing.
    func findFood(_ mask: [UInt8], excluded: [UInt8], scale: Float, valueScale: Float) -> FoodDetection {
        let (objects, ids) = components(mask)
        let axes = [SIMD2<Float>(1, 0), SIMD2(0.707, 0.707), SIMD2(0, 1), SIMD2(-0.707, 0.707),
                    SIMD2(-1, 0), SIMD2(-0.707, -0.707), SIMD2(0, -1), SIMD2(0.707, -0.707)]
        var pellets: [FoodParticle] = []
        var reserved = [UInt8](repeating: 0, count: mask.count)
        let scaleSquared = scale * scale
        func add(_ center: SIMD2<Float>, diameter: Float, contrast: Float, confidence: Float, label: Int32, radius: Float) {
            let normalizedArea = Float.pi * diameter * diameter / (4 * scaleSquared)
            let value = min(4, max(0.45, pow(normalizedArea / 0.11, 0.56)
                * (0.88 + 0.22 * contrast) * valueScale))
            pellets.append(FoodParticle(position: center, diameter: diameter, relativeValue: value, confidence: confidence))
            let r = Int(radius.rounded(.up)), cx = Int(center.x.rounded()), cy = Int(center.y.rounded())
            for y in max(1, cy-r)...min(height-2, cy+r) {
                for x in max(1,cx-r)...min(width-2,cx+r) {
                    let i = y * width + x
                    if ids[i] == label, simd_distance_squared(center, SIMD2(Float(x), Float(y))) <= (radius+1)*(radius+1) {
                        reserved[i] = 1
                    }
                }
            }
        }
        for object in objects where object.area >= 2 {
            guard let center = index(object.center), excluded[center] == 0 else { continue }
            let diameter = 2 * sqrt(Float(object.area) / .pi)
            let aspect = object.longSide / max(object.shortSide, 1)
            let compact = aspect <= (object.longSide > scale * 0.62 ? 1.19 : 1.72) &&
                object.circularity >= 0.41 && object.fill >= 0.43
            if compact, object.longSide <= max(5, scale * 1.18), Float(object.area) <= scaleSquared * 1.1 {
                let distance = max(3, object.longSide * 0.75 + 1)
                let around = axes.compactMap { axis -> Float? in
                    guard let i = index(object.center + axis * distance), excluded[i] == 0, ids[i] == 0 else { return nil }
                    return color(i).max()
                }
                guard around.count >= 3 else { continue }
                let contrast = min(1, max(0, (Float(object.peak) - around.sorted()[around.count / 2]) / 150))
                if contrast >= 0.21 {
                    add(object.center, diameter: diameter, contrast: contrast,
                        confidence: min(1, 0.52 + 0.3 * contrast + 0.16 * object.circularity),
                        label: object.id, radius: object.longSide * 0.68)
                }
                continue
            }
            // Resolve touching pellets only when a bright local peak falls away
            // quickly on most sides, including across more than one axis.
            guard object.area >= 10, object.area <= max(1800, Int(scaleSquared * 16)), object.peak >= 166 else { continue }
            let r = max(3, min(10, scale * 0.40))
            let b = object.bounds
            var peaks: [(point: SIMD2<Float>, contrast: Float)] = []
            for y in Int(b.minY)..<Int(b.maxY) {
                for x in Int(b.minX)..<Int(b.maxX) {
                    let i = y * width + x
                    guard ids[i] == object.id, excluded[i] == 0 else { continue }
                    let hi = color(i).max()
                    let minimum = object.area > Int(scaleSquared * 5) ? Float(210) : 166
                    guard hi >= minimum, hi >= Float(object.peak) - 54 else { continue }
                    let lx = hi - color(i - 1).max(), rx = hi - color(i + 1).max()
                    let ly = hi - color(i - width).max(), ry = hi - color(i + width).max()
                    guard min(lx, rx, ly, ry) >= 3 else { continue }
                    let point = SIMD2(Float(x), Float(y))
                    let contrasts = axes.compactMap { axis in
                        index(point + axis * r).map { hi - color($0).max() }
                    }
                    guard contrasts.filter({ $0 >= 51 }).count >= 5 else { continue }
                    let strength = contrasts.reduce(0, +) / Float(contrasts.count)
                    if let duplicate = peaks.firstIndex(where: { simd_distance_squared($0.point, point) < r * r * 0.72 }) {
                        if strength > peaks[duplicate].contrast { peaks[duplicate] = (point, strength) }
                    } else if peaks.count < 24 { peaks.append((point, strength)) }
                }
            }
            for peak in peaks {
                add(peak.point, diameter: r * 1.2, contrast: min(1, peak.contrast / 150), confidence: 0.73,
                    label: object.id, radius: r * 0.79)
            }
        }
        return FoodDetection(particles: pellets, protectedPixels: reserved)
    }
}

func occupancyProbe() throws {
    let width = 360, height = 240
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    func dot(_ x: Int, _ y: Int, _ radius: Int, _ rgb: SIMD3<UInt8>, falloff: Bool = false) {
        for dy in -radius...radius {
            for dx in -radius...radius where dx * dx + dy * dy <= radius * radius {
                let px = x + dx, py = y + dy
                guard px > 0, px < width - 1, py > 0, py < height - 1 else { continue }
                let intensity = falloff ? max(0, 1 - sqrt(Double(dx * dx + dy * dy)) / Double(2 * radius)) : 1
                let i = (py * width + px) * 4
                for (k, value) in [rgb.z, rgb.y, rgb.x].enumerated() {
                    pixels[i + k] = max(pixels[i + k], UInt8(Double(value) * intensity))
                }
            }
        }
    }
    let head = SIMD2<Float>(163, 115)
    for x in stride(from: 72, through: 163, by: 6) { dot(x, 115, 8, SIMD3(183, 84, 187)) }
    for y in stride(from: 49, through: 115, by: 5) { dot(94, y, 6, SIMD3(62, 196, 161)) }
    for x in stride(from: 1, to: 64, by: 6) { dot(x, 185, 9, SIMD3(188, 25, 20)) }
    for x in stride(from: 206, through: 234, by: 7) { dot(x, 86, 4, SIMD3(240, 188, 68), falloff: true) }
    dot(103, 48, 3, SIMD3(255, 228, 84), falloff: true) // Touches the overlapping opponent.
    for y in 1..<(height - 1) {
        let edge = 349 - y / 42
        for x in edge..<(width - 1) {
            pixels[(y * width + x) * 4 + 2] = x - edge < 2 ? 198 : 64
        }
    }
    try pixels.withUnsafeBufferPointer { buffer in
        let raster = Raster(width: width, height: height, stride: 4 * width, bytes: buffer.baseAddress!)
        let hud = [UInt8](repeating: 0, count: width * height)
        let history = [SIMD2<Float>(94, 60), SIMD2(94, 80)]
        let first = raster.world(hud: hud, scale: 17, head: head, direction: SIMD2(1,0), eyes: [],
                                 previousBoundary: [], previousForeign: history, settings: PerceptionSettings())
        let confirmed = raster.world(hud: hud, scale: 17, head: head, direction: SIMD2(1,0), eyes: [],
            previousBoundary: first.boundary.candidates, previousForeign: history, settings: PerceptionSettings())
        let trail = confirmed.food.filter { (200...240).contains($0.position.x) && abs($0.position.y - 86) < 8 }
        let trailBodies = confirmed.foreign.runs.filter { (78...94).contains($0.y) && $0.x + $0.length >= 200 && $0.x <= 241 }
        let mergedOccupancy = confirmed.foreign.uncertainSectors.contains { $0.x < 110 && $0.y < 91 }
        let nearBody = confirmed.food.contains { simd_distance($0.position, SIMD2(103,48)) < 4 }
        let redSnake = confirmed.foreign.runs.contains { $0.x < 16 && (176...194).contains($0.y) }
        guard first.boundary.contour.isEmpty, first.boundary.provisional.contains(where: { $0.x > 335 }),
              confirmed.boundary.contour.contains(where: { $0.x > 335 }), redSnake,
              trail.count >= 4, trailBodies.isEmpty, nearBody, mergedOccupancy
        else { throw Failure("Mask fixture: trail \(trail.count), false body runs \(trailBodies.count), adjacent food \(nearBody), merged occupancy \(mergedOccupancy), red snake \(redSnake), provisional/confirmed arcs \(first.boundary.provisional.count)/\(confirmed.boundary.contour.count).") }
        let threat = encodeThreat(first.boundary.provisionalSectors, prior: [],
            pose: SensoryPose(head: SIMD2(315,115), forward: SIMD2(1,0), scale: 17, fieldSide: 240),
            previousHead: nil, elapsed: nil, cameraShift: nil, kind: "exteriorCandidate", confidence: 0.72)
        guard threat.staticInput.max() > 0.1 else { throw Failure("The provisional wall did not reach threat encoding.") }
        print(String(format: "Occupancy OK: %d trail cores, no trail body runs, adjacent pellet, merged opponent, red snake, narrow arc threat %.2f/%.2f.",
                     trail.count, threat.staticInput.x, threat.staticInput.y))
    }
}
