import CoreGraphics
import simd

struct FoodParticle: Encodable {
    let position: SIMD2<Float>
    let diameter: Float
    let relativeValue: Float
    let confidence: Float
    var valuable: Bool { relativeValue >= 1.65 }
}

struct FoodCluster {
    let position: SIMD2<Float>
    let count: Int
    let totalValue: Float
    let radius: Float
    var density: Float { totalValue / max(1, .pi * radius * radius) }
}

struct MaskRun {
    let x: Int
    let y: Int
    let length: Int
}

struct BodyObservation {
    let runs: [MaskRun]
    let nearest: SIMD2<Float>?
    let sectors: [SIMD2<Float>]
    let count: Int
    let uncertainSectors: [SIMD2<Float>]
    var owners: [Int] = []
}

struct BoundaryObservation {
    let exterior: [MaskRun]
    let contour: [MaskRun]
    let nearest: SIMD2<Float>?
    let sectors: [SIMD2<Float>]
    let candidates: [CGRect]
    let provisional: [MaskRun]
    let provisionalSectors: [SIMD2<Float>]
}

struct PerceptionSettings: Codable {
    // Bounds are relative to the calibrated content rectangle, with top-left origin.
    var hud: [[Float]] = [[0.80, 0, 0.20, 0.05], [0.85, 0.05, 0.15, 0.18],
                          [0.90, 0.82, 0.10, 0.18], [0, 0.95, 0.08, 0.05]]
    var foodValueScale: Float = 1
    var foodSensitivity: Float = 1.45
}

struct VisualObject {
    let id: Int32
    let area: Int
    let bounds: CGRect
    let center: SIMD2<Float>
    let peak: Int
    let rgb: SIMD3<Float>
    let perimeter: Int

    var longSide: Float { Float(max(bounds.width, bounds.height)) }
    var shortSide: Float { Float(min(bounds.width, bounds.height)) }
    var fill: Float { Float(area) / Float(bounds.width * bounds.height) }
    var circularity: Float { min(1, 4 * .pi * Float(area) / pow(Float(max(1, perimeter)), 2)) }
}

struct Raster {
    let width: Int
    let height: Int
    let stride: Int
    let bytes: UnsafePointer<UInt8>

    @inline(__always) func color(_ index: Int) -> SIMD3<Float> {
        let p = bytes + (index / width) * stride + (index % width) * 4
        return SIMD3(Float(p[2]), Float(p[1]), Float(p[0]))
    }

    func index(_ point: SIMD2<Float>) -> Int? {
        let x = Int(point.x.rounded()), y = Int(point.y.rounded())
        guard x >= 0, x < width, y >= 0, y < height else { return nil }
        return y * width + x
    }

    func point(_ index: Int) -> SIMD2<Float> {
        SIMD2(Float(index % width), Float(index / width))
    }

    // Moore connectivity joins diagonal contours and adjacent skin stripes.
    // A four-edge perimeter independently estimates the shape's compactness.
    func components(_ mask: [UInt8]) -> ([VisualObject], [Int32]) {
        var labels = [Int32](repeating: 0, count: mask.count)
        var regions: [VisualObject] = []
        var queue: [Int] = []
        let neighbors = [-width - 1, -width, -width + 1, -1, 1, width - 1, width, width + 1]
        for seed in mask.indices where mask[seed] == 1 && labels[seed] == 0 {
            let id = Int32(regions.count + 1)
            queue.removeAll(keepingCapacity: true)
            queue.append(seed)
            labels[seed] = id
            var cursor = 0, sumX = 0, sumY = 0, perimeter = 0, peak = 0
            var minX = width, maxX = 0, minY = height, maxY = 0
            var rgb = SIMD3<Float>.zero
            while cursor < queue.count {
                let i = queue[cursor]
                cursor += 1
                let x = i % width, y = i / width
                sumX += x; sumY += y
                minX = min(x, minX); maxX = max(x, maxX)
                minY = min(y, minY); maxY = max(y, maxY)
                let pixel = color(i)
                peak = max(peak, Int(pixel.max()))
                rgb += pixel
                perimeter += Int(mask[i - 1] == 0 ? 1 : 0) + Int(mask[i + 1] == 0 ? 1 : 0)
                perimeter += Int(mask[i - width] == 0 ? 1 : 0) + Int(mask[i + width] == 0 ? 1 : 0)
                for offset in neighbors {
                    let j = i + offset
                    if mask[j] == 1 && labels[j] == 0 {
                        labels[j] = id
                        queue.append(j)
                    }
                }
            }
            let count = queue.count
            regions.append(VisualObject(id: id, area: count,
                                        bounds: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1),
                                        center: SIMD2(Float(sumX), Float(sumY)) / Float(count),
                                        peak: peak, rgb: rgb / Float(count), perimeter: perimeter))
        }
        return (regions, labels)
    }
}

struct WorldFrame {
    let food: [FoodParticle]
    let clusters: [FoodCluster]
    let player: [MaskRun]
    let foreign: BodyObservation
    let foreignHeads: [SIMD2<Float>]
    let boundary: BoundaryObservation
    let uncertain: [CGRect]

    static let empty = WorldFrame(food: [], clusters: [], player: [],
        foreign: BodyObservation(runs: [], nearest: nil, sectors: [], count: 0, uncertainSectors: []),
        foreignHeads: [],
        boundary: BoundaryObservation(exterior: [], contour: [], nearest: nil, sectors: [], candidates: [], provisional: [], provisionalSectors: []),
        uncertain: [])
}

extension Raster {
    // Slither's game-over/menu form uses centered, vertically separated warm
    // and green controls on an otherwise flat backdrop.
    func hasMenuButtons() -> Bool {
        let sample = color((height / 4) * width + width / 7)
        guard sample.max() < 85 else { return false }
        var flat = 0
        for y in [height / 5, height / 3, height / 2, height * 2 / 3, height * 4 / 5] {
            for x in [width / 7, width / 4, width * 3 / 4, width * 6 / 7] {
                if simd_reduce_max(simd_abs(color(y * width + x) - sample)) < 13 { flat += 1 }
            }
        }
        guard flat >= 17 else { return false }
        var warm: Int?, green: Int?
        for y in Swift.stride(from: height * 3 / 8, through: height * 3 / 4, by: max(1, height / 130)) {
            var warmCount = 0, greenCount = 0
            for step in -5...5 {
                let x = width / 2 + step * max(1, width / 180)
                let c = color(y * width + x)
                if c.x > 110, c.x > c.y + 23, c.y > c.z + 8 { warmCount += 1 }
                if c.y > 105, c.y > c.x + 9, c.y > c.z + 23 { greenCount += 1 }
            }
            if warmCount >= 9 { warm = y }
            if greenCount >= 9 { green = y }
        }
        if let warm, let green { return green - warm > height / 30 && green - warm < height / 5 }
        return false
    }

    // The exterior fills substantial depth from a frame edge and has a darker
    // interior behind a brighter rim. Red foreground that fails stays eligible as a body.
    func boundaryLabel(_ object: VisualObject, labels: [Int32]) -> Bool {
        let side = min(width, height)
        guard object.area >= max(40, side / 2), object.longSide >= Float(side) * 0.13 else { return false }
        let b = object.bounds
        let edges = [(b.minX <= 2, 1, width, 1, height, width),
                     (b.maxX >= CGFloat(width - 2), width - 2, width, -1, height, width),
                     (b.minY <= 2, width, 1, width, width, height),
                     (b.maxY >= CGFloat(height - 2), (height - 2) * width, 1, -width, width, height)]
        for (touches, origin, across, inward, length, depth) in edges where touches {
            let minimum = max(12, Int(Float(side) * 0.078))
            var deep = 0, rimmed = 0, thin = 0
            var longest = 0, consecutive = 0
            for offset in Swift.stride(from: 2, to: length - 2, by: 3) {
                let first = origin + across * offset
                guard labels[first] == object.id else { consecutive = 0; continue }
                var d = 1
                while d < depth - 2, labels[first + inward * d] == object.id { d += 1 }
                guard d >= 3, d < depth - 2 else { consecutive = 0; continue }
                let interior = color(first + inward * max(0, (d - 3) / 3)).x
                let rim = max(color(first + inward * (d - 1)).x, color(first + inward * (d - 2)).x)
                let world = color(first + inward * d)
                let profile = interior < 130 && rim > interior * 1.23 + 16 && rim >= 100 &&
                    world.z >= world.x * 0.78
                if d >= minimum {
                    deep += 1
                    if profile { rimmed += 1 }
                }
                if profile {
                    thin += 1
                    consecutive += 1
                    longest = max(longest, consecutive)
                } else { consecutive = 0 }
            }
            if deep >= max(4, length / 25), rimmed * 3 >= deep { return true }
            if thin >= max(7, side / 29), longest >= max(5, side / 55) { return true }
        }
        return false
    }

    func world(hud: [UInt8], scale: Float, head: SIMD2<Float>?, direction: SIMD2<Float>?,
               eyes: [VisualObject], previousBoundary: [CGRect], previousForeign: [SIMD2<Float>], settings: PerceptionSettings) -> WorldFrame {
        let length = width * height
        var solids = [UInt8](repeating: 0, count: length)
        var red = solids
        var luminous = solids
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                guard hud[i] == 0 else { continue }
                let c = color(i)
                let hi = c.max(), lo = c.min()
                if (hi >= 105 && hi - lo >= 43) || lo >= 146 {
                    solids[i] = 1
                } else if hi >= 68 {
                    // Dark colored patches may still stand out from the blue tiled field.
                    let warm = max(c.x, c.y + 4) - c.z
                    if warm >= 19, hi - lo >= 31 {
                        let surroundings = color(i - 1) + color(i + 1) + color(i - width) + color(i + width)
                        let nearby = surroundings * 0.25
                        if simd_reduce_max(simd_abs(c - nearby)) >= 9 || warm >= 27 { solids[i] = 1 }
                    }
                }
                if (hi >= 98 && hi - lo >= 36) || lo >= 145 { luminous[i] = 1 }
                if c.x >= 25 && c.x >= c.y * 1.55 + 9 && c.x >= c.z * 1.36 + 10 {
                    red[i] = 1
                }
            }
        }

        let (redObjects, redLabels) = components(red)
        let exteriorCandidates = redObjects.filter { boundaryLabel($0, labels: redLabels) }
        // A first observation contributes as a provisional obstacle. Matching exterior
        // geometry on a second frame promotes it without a duplicate body stimulus.
        let boundaryIDs = Set(exteriorCandidates.filter { candidate in
            previousBoundary.contains {
                let overlap = $0.intersection(candidate.bounds)
                return !overlap.isNull && overlap.width * overlap.height >=
                    0.32 * max($0.width * $0.height, candidate.bounds.width * candidate.bounds.height)
            }
        }.map(\.id))
        var exterior = [UInt8](repeating: 0, count: length)
        var contour = exterior
        var provisional = exterior
        let provisionalIDs = Set(exteriorCandidates.map(\.id)).subtracting(boundaryIDs)
        if !exteriorCandidates.isEmpty {
            let known = Set(exteriorCandidates.map(\.id))
            for i in redLabels.indices {
                let label = redLabels[i]
                if known.contains(label) { luminous[i] = 0; solids[i] = 0 }
                if boundaryIDs.contains(label) { exterior[i] = 1; solids[i] = 0 }
            }
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let i = y * width + x
                    let label = redLabels[i]
                    guard known.contains(label) else { continue }
                    func exteriorEnds(at neighbor: Int) -> Bool {
                        hud[neighbor] == 0 && redLabels[neighbor] != label
                    }
                    let horizontal = (x > 1 && exteriorEnds(at: i - 1)) ||
                        (x < width - 2 && exteriorEnds(at: i + 1))
                    let vertical = (y > 1 && exteriorEnds(at: i - width)) ||
                        (y < height - 2 && exteriorEnds(at: i + width))
                    let innerRim = horizontal || vertical
                    if innerRim && boundaryIDs.contains(label) { contour[i] = 1 }
                    if innerRim && provisionalIDs.contains(label) { provisional[i] = 1 }
                }
            }
        }
        let foundFood = findFood(luminous, excluded: hud, scale: scale, valueScale: settings.foodValueScale)
        let protected = foundFood.protectedPixels
        for i in solids.indices where protected[i] != 0 { solids[i] = 0 }
        // Rejoin dark stripes only when both facing ends have body-width cross-sections.
        // Search along four directions and keep the original narrow pellet components.
        let imageSide = Float(min(width, height))
        let gap = max(3, min(10, Int(imageSide * 0.027)))
        let crossSection = max(2, min(4, Int(imageSide * 0.009)))
        let margin = crossSection + 1
        if width > 2 * margin && height > 2 * margin {
            var bridged = solids
            let directions = [(1, 0), (0, 1), (1, 1), (-1, 1)]
            func broad(_ i: Int, across: Int, along: Int, behind: Int) -> Bool {
                solids[i - across] == 1 && solids[i + across] == 1 &&
                solids[i - behind * along] == 1
            }
            for y in margin..<(height - margin) {
                for x in margin..<(width - margin) {
                    let i = y * width + x
                    guard solids[i] == 1 else { continue }
                    for (dx, dy) in directions {
                        let along = dx + dy * width
                        let across = (dx * width - dy) * crossSection
                        guard solids[i + along] == 0, broad(i, across: across, along: along, behind: 1) else { continue }
                        for step in 2...gap + 1 {
                            let endX = x + dx * step, endY = y + dy * step
                            guard endX >= margin, endX < width - margin, endY < height - margin else { break }
                            let end = i + step * along
                            guard hud[end] == 0, exterior[end] == 0, protected[end] == 0 else { break }
                            if solids[end] == 0 { continue }
                            if broad(end, across: across, along: along, behind: -1) {
                                // Longer repairs require support parallel to the gap line.
                                let neighbor = (dx * width - dy)
                                let extended = step <= 5 ||
                                    ((solids[i - neighbor] == 1 && solids[end - neighbor] == 1) &&
                                     (solids[i + neighbor] == 1 && solids[end + neighbor] == 1))
                                if extended && (1..<step).allSatisfy({ offset in
                                    let at = i + offset * along
                                    return hud[at] == 0 && exterior[at] == 0 && protected[at] == 0
                                }) {
                                    for offset in 1..<step { bridged[i + offset * along] = 1 }
                                }
                            }
                            break
                        }
                    }
                }
            }
            solids = bridged
        }

        let (objects, labels) = components(solids)
        var owner: Int32 = 0
        if let head, let direction {
            for distance: Float in [0.45, 0.75, 1.05, 1.5] {
                if let i = index(head - direction * scale * distance), labels[i] > 0 {
                    let candidate = objects[Int(labels[i] - 1)]
                    if candidate.longSide > scale * 0.85 && Float(candidate.area) > scale * scale * 0.34 {
                        owner = candidate.id
                        break
                    }
                }
            }
        }
        // A nearby pair of eyes on an occupied component gives an approximate foreign head.
        var headsByBody: [Int32: [SIMD2<Float>]] = [:]
        let candidates = eyes.filter { $0.area >= 2 && $0.longSide <= scale * 1.4 }.prefix(150)
        for (offset, left) in candidates.enumerated() {
            for right in candidates.dropFirst(offset + 1) {
                let spacing = simd_distance(left.center, right.center)
                guard spacing >= scale * 0.22, spacing <= scale * 1.65,
                      Float(min(left.area, right.area)) >= Float(max(left.area, right.area)) * 0.38 else { continue }
                let midpoint = (left.center + right.center) * 0.5
                if let head, simd_distance(head, midpoint) < scale * 1.4 { continue }
                let n = (right.center - left.center) / spacing
                let normal = SIMD2(-n.y, n.x)
                for sign: Float in [-1, 1] {
                    guard let i = index(midpoint + normal * spacing * sign * 0.8), labels[i] > 0 else { continue }
                    let object = objects[Int(labels[i] - 1)]
                    guard object.longSide > scale * 1.6, Float(object.area) > scale * scale * 0.48 else { continue }
                    if headsByBody[object.id, default: []].allSatisfy({ simd_distance($0, midpoint) > scale }) {
                        headsByBody[object.id, default: []].append(midpoint)
                    }
                    break
                }
            }
        }
        var food = foundFood.particles
        var foreignIDs = Set<Int32>()
        var uncertainIDs = Set<Int32>()
        var uncertain: [CGRect] = []
        let minimumThickness = max(2.3, imageSide * 0.009)
        let minimumLength = max(8, imageSide * 0.026)
        for object in objects where object.area >= 2 {
            if owner == object.id {
                if headsByBody[owner]?.isEmpty == false {
                    // A merged body can include the player and an opponent.
                    uncertain.append(object.bounds)
                }
                continue
            }
            let normalizedArea = Float(object.area) / (scale * scale)
            let thickness = Float(object.area) / max(object.longSide, 1)
            let elongated = object.longSide / max(object.shortSide, 1) >= 1.65
            let bodyLike = object.longSide >= minimumLength && thickness >= minimumThickness &&
                ((elongated && object.circularity < 0.68) ||
                 (object.longSide >= max(minimumLength * 2, scale * 1.4) &&
                  (object.circularity < 0.48 || normalizedArea > 0.85)))
            if bodyLike || headsByBody[object.id] != nil {
                foreignIDs.insert(object.id)
                continue
            }
            if elongated, object.longSide >= minimumLength * 0.8,
               thickness >= minimumThickness * 0.7, object.circularity < 0.48, uncertain.count < 35 {
                uncertain.append(object.bounds)
                uncertainIDs.insert(object.id)
            }
        }

        func runs(_ step: Int, accepting contains: (Int) -> Bool) -> [MaskRun] {
            var result: [MaskRun] = []
            for y in Swift.stride(from: 1, to: height - 1, by: step) {
                var x = 1
                while x < width - 1 {
                    if !contains(y * width + x) { x += 1; continue }
                    let first = x
                    repeat { x += 1 } while x < width - 1 && contains(y * width + x)
                    result.append(MaskRun(x: first, y: y, length: x - first))
                }
            }
            return result
        }
        func sectors(_ spans: [MaskRun]) -> ([SIMD2<Float>], SIMD2<Float>?) {
            guard let head else { return ([], nil) }
            let step = max(2, Int(scale * 0.32))
            var nearest: [SIMD2<Float>?] = Array(repeating: nil, count: 24)
            var distances = [Float](repeating: .infinity, count: nearest.count)
            for span in spans {
                let closeX = min(span.x + span.length - 1, max(span.x, Int(head.x.rounded())))
                let end = span.x + span.length - 1
                func sample(_ x: Int) {
                    let p = SIMD2(Float(x), Float(span.y))
                    let delta = p - head
                    let distance = simd_length_squared(delta)
                    let bearing = atan2(delta.y, delta.x)
                    let turns = (bearing + Float.pi) / (2 * Float.pi)
                    let bin = min(nearest.count - 1, max(0, Int(turns * Float(nearest.count))))
                    if distance < distances[bin] {
                        distances[bin] = distance
                        nearest[bin] = p
                    }
                }
                for x in Swift.stride(from: span.x, through: end, by: step) { sample(x) }
                sample(closeX)
                sample(end)
            }
            let closest = distances.indices.min(by: { distances[$0] < distances[$1] }).flatMap { nearest[$0] }
            return (nearest.compactMap { $0 }, closest)
        }

        let own = owner == 0 ? [] : runs(2) { labels[$0] == owner }
        let others = foreignIDs.isEmpty ? [] : runs(2) { foreignIDs.contains(labels[$0]) }
        // A compact colored patch enclosed by the same body on both sides is a
        // skin marking. A neighboring pellet on the outside remains available.
        food.removeAll { particle in
            if let head, simd_distance(head, particle.position) < scale * 0.62 { return true }
            if let at = index(particle.position) {
                let label = labels[at]
                if label > 0, label == owner || foreignIDs.contains(label) || uncertainIDs.contains(label) { return true }
                if exterior[at] != 0 || provisional[at] != 0 { return true }
                let redLabel = redLabels[at]
                if redLabel > 0 {
                    let redObject = redObjects[Int(redLabel - 1)]
                    if redObject.longSide > max(8, scale * 0.40),
                       redObject.longSide > redObject.shortSide * 2.8 { return true }
                }
            }
            let radius = max(3, particle.diameter * 0.6 + 2)
            var neighbors: [Int32: Int] = [:]
            for offset in [SIMD2<Float>(1,0), SIMD2(0.707,0.707), SIMD2(0,1), SIMD2(-0.707,0.707),
                           SIMD2(-1,0), SIMD2(-0.707,-0.707), SIMD2(0,-1), SIMD2(0.707,-0.707)] {
                guard let at = index(particle.position + offset * radius) else { continue }
                let label = labels[at]
                if label > 0, label == owner || foreignIDs.contains(label) {
                    neighbors[label, default: 0] += 1
                    if neighbors[label] == 4 { return true }
                }
            }
            let step = max(2, particle.diameter * 0.55)
            for axis in [SIMD2<Float>(1, 0), SIMD2(0, 1), SIMD2(0.707, 0.707), SIMD2(-0.707, 0.707)] {
                func body(_ sign: Float) -> Int32 {
                    for offset in 0...gap {
                        let p = particle.position + axis * (sign * (step + Float(offset)))
                        guard let i = index(p), hud[i] == 0, exterior[i] == 0 else { return 0 }
                        let label = labels[i]
                        if label > 0, label == owner || foreignIDs.contains(label) { return label }
                    }
                    return 0
                }
                let before = body(-1)
                if before > 0 && body(1) == before { return true }
            }
            return false
        }
        let mergedHeads = (headsByBody[owner] ?? []) + previousForeign.filter { at in
            guard owner > 0, let i = index(at), let head else { return false }
            return labels[i] == owner && simd_distance_squared(head, at) > scale * scale * 1.7
        }
        let ambiguous = uncertainIDs.isEmpty && mergedHeads.isEmpty ? [] : runs(3) { index in
            if uncertainIDs.contains(labels[index]) { return true }
            guard owner != 0, labels[index] == owner, !mergedHeads.isEmpty, let head else { return false }
            let point = self.point(index)
            return simd_distance_squared(point, head) > scale * scale * 0.81 &&
                mergedHeads.contains { simd_distance_squared($0, point) < scale * scale * 5 }
        }
        let outside = boundaryIDs.isEmpty ? [] : runs(2) { exterior[$0] == 1 }
        let rim = boundaryIDs.isEmpty ? [] : runs(1) { contour[$0] == 1 }
        let (foreignSectors, nearestForeign) = sectors(others)
        let (uncertainSectors, _) = sectors(ambiguous)
        let (boundarySectors, nearestBoundary) = sectors(rim)
        let provisionalRuns = provisionalIDs.isEmpty ? [] : runs(1) { provisional[$0] == 1 }
        let (provisionalSectors, _) = sectors(provisionalRuns)
        return WorldFrame(food: food, clusters: foodClusters(food, scale: scale), player: own,
                          foreign: BodyObservation(runs: others, nearest: nearestForeign, sectors: foreignSectors,
                                                   count: foreignIDs.count, uncertainSectors: uncertainSectors),
                          foreignHeads: headsByBody.filter { foreignIDs.contains($0.key) }.flatMap { $0.value },
                          boundary: BoundaryObservation(exterior: outside, contour: rim, nearest: nearestBoundary,
                                                        sectors: boundarySectors, candidates: exteriorCandidates.map(\.bounds),
                                                        provisional: provisionalRuns, provisionalSectors: provisionalSectors),
                          uncertain: uncertain)
    }
}

func foodClusters(_ food: [FoodParticle], scale: Float) -> [FoodCluster] {
    guard food.count > 2 else { return [] }
    // Group each detection once. A cluster is a diagnostic summary of its particles.
    let cell = max(5, scale * 1.28)
    var grid: [SIMD2<Int32>: [Int]] = [:]
    func key(_ p: SIMD2<Float>) -> SIMD2<Int32> { SIMD2(Int32(p.x / cell), Int32(p.y / cell)) }
    for i in food.indices { grid[key(food[i].position), default: []].append(i) }
    var seen = Set<Int>()
    var clusters: [FoodCluster] = []
    for i in food.indices where seen.insert(i).inserted {
        var members = [i]
        var cursor = 0
        while cursor < members.count {
            let p = food[members[cursor]].position
            cursor += 1
            let k = key(p)
            for dy: Int32 in -1...1 {
                for dx: Int32 in -1...1 {
                    for j in grid[k &+ SIMD2(dx, dy)] ?? [] where !seen.contains(j) {
                        if simd_distance_squared(p, food[j].position) <= cell * cell {
                            seen.insert(j)
                            members.append(j)
                        }
                    }
                }
            }
        }
        guard members.count >= 3 else { continue }
        let total = members.reduce(Float(0)) { $0 + food[$1].relativeValue }
        let center = members.reduce(SIMD2<Float>.zero) { $0 + food[$1].position * food[$1].relativeValue } / total
        let radius = members.map { simd_distance(food[$0].position, center) }.max() ?? 0
        clusters.append(FoodCluster(position: center, count: members.count, totalValue: total, radius: radius + scale * 0.27))
    }
    return clusters.sorted { $0.totalValue > $1.totalValue }
}
