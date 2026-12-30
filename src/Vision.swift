import CoreGraphics
import CoreImage
import CoreVideo
import ImageIO
import simd

struct VisionReading {
    let head: SIMD2<Float>?
    let forward: SIMD2<Float>?
    let tracked: Bool
    let poseTime: Double
    let world: WorldFrame
    let hud: [CGRect]
    let scale: Float
    let foodBySide, foreignBySide, boundaryBySide, loomingBySide: SIMD2<Float>
    let drive: Drive
    let foodSectors: [Float]
    let obstacleStimuli: [ObstacleStimulus]
    let menu: Bool
    let width, height: Int
    var rejection: String? = nil
    var worldTime: Double? = nil
    var worldSequence: Int? = nil
    var browserHeading: Float? = nil
    var browserAim: Float? = nil
    var inputTime: Double { min(poseTime, worldTime ?? poseTime) }

    func cursorOrigin(head: SIMD2<Float>, target: Target) -> CGPoint {
        // The game interprets the pointer relative to the viewport centre.
        // A direct Safari feed requires a near-full-viewport calibration.
        if worldTime != nil { return CGPoint(x: target.crop.midX, y: target.crop.midY) }
        return CGPoint(x: target.crop.minX + Double(head.x) / Double(width) * target.crop.width,
                       y: target.crop.minY + Double(head.y) / Double(height) * target.crop.height)
    }

    func cursor(_ angle: Float, target: Target, escapeFraction: Float = 0) -> CGPoint? {
        guard let head, let forward else { return nil }
        let yaw = angle * (0.74 + 0.66 * escapeFraction)
        let dir = SIMD2(forward.x * cos(yaw) - forward.y * sin(yaw),
                        forward.x * sin(yaw) + forward.y * cos(yaw))
        let start = cursorOrigin(head: head, target: target)
        let safe = target.safe.insetBy(dx: 3, dy: 3)
        guard safe.contains(start) else { return nil }
        // Shorten along the neural bearing near the margin, preserving direction.
        let x = Double(dir.x) * target.crop.width / Double(width)
        let y = Double(dir.y) * target.crop.height / Double(height)
        let rayX = x > 0 ? (safe.maxX - start.x) / x : x < 0 ? (safe.minX - start.x) / x : .infinity
        let rayY = y > 0 ? (safe.maxY - start.y) / y : y < 0 ? (safe.minY - start.y) / y : .infinity
        let distance = min(72, rayX * 0.96, rayY * 0.96)
        guard distance >= 7 else { return nil }
        return CGPoint(x: start.x + x * distance, y: start.y + y * distance)
    }
}

// Image analysis and calibration run on the same serial processing queue.
final class Vision: @unchecked Sendable {
    private var previousHead: SIMD2<Float>?
    private var previousDirection: SIMD2<Float>?
    private var lastEyeTime: Double?
    private var lastEyeSpacing: Float?
    private var bodyWidth: Float?
    private struct Observation {
        let time: Double
        let size: CGSize
        let head: SIMD2<Float>
        let world: WorldFrame
        let playerXY: SIMD2<Float>?
        let sequence,player: Int?
        let proof: UInt32?
        let zoom: [Float]?
        let response: Drive
    }

    private var prior: Observation?
    private var lastBodyEvidence: (time: Double, points: [SIMD2<Float>])?
    private var lastSize: CGSize?
    private var hudCache: (CGSize, [CGRect], [UInt8])?
    private var playerColor: SIMD3<Int32>?
    private var expectedCenter = SIMD2<Float>(0.5, 0.5)
    private let radius: Double
    private var settings: PerceptionSettings
    func setHUD(_ hud: [[Float]]) {
        settings.hud = hud
        hudCache = nil
        prior = nil
    }

    init(radius: Double, settings: PerceptionSettings = PerceptionSettings()) {
        self.radius = radius
        self.settings = settings
    }

    func reset(keepCalibration: Bool = true) {
        lastBodyEvidence = nil
        previousHead = nil
        previousDirection = nil
        lastEyeTime = nil
        lastEyeSpacing = nil
        bodyWidth = nil
        prior = nil
        lastSize = nil
        if !keepCalibration { playerColor = nil; expectedCenter = SIMD2(0.5, 0.5) }
    }

    func calibrate(image: CVPixelBuffer, at point: CGPoint) {
        let width = CVPixelBufferGetWidth(image), height = CVPixelBufferGetHeight(image)
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let raw = CVPixelBufferGetBaseAddress(image) else { return }
        let x = min(width - 1, max(0, Int(point.x * Double(width))))
        let y = min(height - 1, max(0, Int(point.y * Double(height))))
        let raster = Raster(width: width, height: height, stride: CVPixelBufferGetBytesPerRow(image),
                            bytes: raw.assumingMemoryBound(to: UInt8.self))
        let pixels = (-2...2).flatMap { dy in
            (-2...2).compactMap { dx in raster.index(SIMD2(Float(x + dx), Float(y + dy))).map(raster.color) }
        }
        let colorful = pixels.filter { $0.max() > 65 && $0.max() - $0.min() > 18 }
        let samples = colorful.isEmpty ? pixels : colorful
        guard !samples.isEmpty else { return }
        let channels: [Int32] = (0..<3).map { channel in
            Int32(samples.map { $0[channel] }.sorted()[samples.count / 2])
        }
        let rgb = SIMD3(channels[0], channels[1], channels[2])
        guard rgb.max() > 65 else { return }
        playerColor = rgb
        expectedCenter = SIMD2(Float(point.x), Float(point.y))
        reset()
    }

    var calibrated: Bool { playerColor != nil }

    func analyze(_ image: CVPixelBuffer, time: Double = monotonic(), menu: Bool = false, direct: TimedWorld? = nil) -> VisionReading? {
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let raw = CVPixelBufferGetBaseAddress(image) else { return nil }
        let width = CVPixelBufferGetWidth(image), height = CVPixelBufferGetHeight(image)
        guard width >= 16, height >= 16 else { return nil }
        let size = CGSize(width: width, height: height)
        if let lastSize, lastSize != size { reset() }
        lastSize = size
        let (hudRects, hud) = exclusions(for: size)
        let raster = Raster(width: width, height: height, stride: CVPixelBufferGetBytesPerRow(image),
                            bytes: raw.assumingMemoryBound(to: UInt8.self))
        func withoutGameplay(menu: Bool, _ rejection: String? = nil) -> VisionReading {
            prior = nil
            return VisionReading(head: nil, forward: nil, tracked: false, poseTime: time, world: .empty, hud: hudRects,
                scale: 1, foodBySide: .zero, foreignBySide: .zero, boundaryBySide: .zero, loomingBySide: .zero,
                drive: Drive(), foodSectors: [], obstacleStimuli: [], menu: menu, width: width, height: height, rejection: rejection, worldTime: direct?.time, worldSequence: direct?.value.seq)
        }
        if let direct, let proof = direct.value.proof {
            guard abs(direct.time - time) < 0.08 else {
                return withoutGameplay(menu: false, "Кадр и данные Safari не совпадают по времени. [skew=\(direct.time-time)]")
            }
            guard raster.hasViewportProof(proof) else {
                return withoutGameplay(menu: false, "Не видны обе метки Safari. Проверьте вкладку и углы поля. [marks]")
            }
            guard direct.value.valid else {
                return withoutGameplay(menu: false, "Ошибочные координаты Safari. [geometry]")
            }
            let camera = direct.value.camera
            let dimensions = SIMD2(Float(width), Float(height))
            let source = SIMD2(camera[3], camera[4])
            let factors = dimensions / source
            let heading = direct.value.pose[2]
            let forward = SIMD2(cos(heading), sin(heading))
            let head = (SIMD2(direct.value.pose[0]-camera[0], direct.value.pose[1]-camera[1]) * camera[2]
                       + source * 0.5) * factors
            let scale = max(3.8, direct.value.playerWidth! * camera[2] * factors.min())
            guard head.x >= 0, head.y >= 0, head.x < dimensions.x, head.y < dimensions.y,
                  let world = direct.value.project(head: head, forward: forward, scale: scale,
                                                   width: width, height: height, setting: settings) else {
                return withoutGameplay(menu: false, "Проекция Safari вне поля. Проверьте границы. [head=\(head) scale=\(factors)]")
            }
            return observe(head: head, direction: forward, tracked: false, world: world, hudRects: hudRects,
                           scale: scale, time: time, width: width, height: height, direct: direct)
        }
        if menu || raster.hasMenuButtons() { reset(); return withoutGameplay(menu: true) }
        let mid = expectedCenter * SIMD2(Float(width), Float(height))
        let side = Float(min(width, height))
        let headRadius = max(side * 0.07, Float(radius) * side)
        var eyeMask = hud.map { _ in UInt8(0) }
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                guard hud[i] == 0 else { continue }
                let c = raster.color(i)
                if c.min() > 137 && c.max() - c.min() < 75 { eyeMask[i] = 1 }
            }
        }
        let (white, _) = raster.components(eyeMask)
        let eyeMin = max(2.0, side * 0.004)
        let eyeMax = min(58, side * 0.14)
        var pupilMask = [UInt8](repeating: 0, count: eyeMask.count)
        let range = Int(headRadius.rounded(.up)) + 4
        let lx = max(3, Int(mid.x) - range), rx = min(width - 3, Int(mid.x) + range)
        let ly = max(3, Int(mid.y) - range), ry = min(height - 3, Int(mid.y) + range)
        // Eyewhites blend into pale skins. Small dark pupils and a bright rim
        // preserve the two-eye cue when the white components have merged.
        if lx < rx, ly < ry {
            for y in ly..<ry {
                for x in lx..<rx {
                    let i = y * width + x
                    guard hud[i] == 0, raster.color(i).max() < 96 else { continue }
                    let around = [i - 2, i + 2, i - width * 2, i + width * 2,
                                  i - width - 1, i - width + 1, i + width - 1, i + width + 1]
                    var bright = 0
                    for sample in around where eyeMask[sample] != 0 { bright += 1 }
                    if bright >= 2 { pupilMask[i] = 1 }
                }
            }
        }
        let (pupils, _) = raster.components(pupilMask)
        let eyeCandidates = (white.map { (region: $0, dark: false) } + pupils.map { (region: $0, dark: true) })
            .filter {
                $0.region.area >= ($0.dark ? 1 : 2) && $0.region.longSide <= eyeMax * ($0.dark ? 0.5 : 0.9)
                    && $0.region.fill >= 0.30 && simd_distance(mid, $0.region.center) < headRadius
            }.sorted {
                simd_distance_squared(previousHead ?? mid, $0.region.center) <
                    simd_distance_squared(previousHead ?? mid, $1.region.center)
            }.prefix(80)
        func color(_ x: Int, _ y: Int) -> SIMD3<Int32> { SIMD3<Int32>(raster.color(y * width + x)) }
        func matchesPlayer(_ c: SIMD3<Int32>) -> Bool {
            guard c.max() > 72 else { return false }
            guard let playerColor else { return c.max() >= 110 && c.max() - c.min() > 29 }
            let a = SIMD3<Float>(c), b = SIMD3<Float>(playerColor)
            return simd_distance(a / max(1, a.max()), b / max(1, b.max())) < 0.36
                && simd_distance(a, b) < 185
        }
        var selected: (head: SIMD2<Float>, facing: SIMD2<Float>, spacing: Float, score: Float)?
        do {
            for (i, first) in eyeCandidates.enumerated() {
                for second in eyeCandidates.dropFirst(i + 1) where first.dark == second.dark {
                    let a = first.region, b = second.region
                    let d = simd_distance(a.center, b.center)
                    guard d >= eyeMin, d <= eyeMax, max(a.longSide, b.longSide) <= d * 1.18,
                          Float(min(a.area, b.area)) / Float(max(a.area, b.area)) > 0.22 else { continue }
                    let middle = (a.center + b.center) / 2
                    let side = (b.center - a.center) / d
                    let axis = SIMD2(-side.y, side.x)
                    func sampleBody(_ direction: Float) -> Int {
                        var support = 0
                        for scale: Float in [0.25, 0.54, 0.86, 1.15] {
                            for lateral: Float in [-0.28, 0, 0.28] {
                                let p = middle + (axis * direction * scale + side * lateral) * d
                                let x = min(width - 1, max(0, Int(p.x))), y = min(height - 1, max(0, Int(p.y)))
                                if hud[y * width + x] == 0 && matchesPlayer(color(x, y)) { support += 1 }
                            }
                        }
                        return support
                    }
                    let plus = sampleBody(1), minus = sampleBody(-1)
                    let difference = abs(plus - minus)
                    guard max(plus, minus) >= 4, difference > 0 || previousDirection != nil else { continue }
                    var facing = plus >= minus ? -axis : axis
                    if let previousDirection, difference <= 3, simd_dot(facing, previousDirection) < 0 {
                        facing = -facing
                    }
                    let head = middle - facing * d * 0.26
                    let proximity = simd_distance(head, previousHead ?? mid)
                    let angular = previousDirection.map { simd_dot(facing, $0) * 4 } ?? 0
                    let spacing = lastEyeSpacing.map { abs(d - $0) * 0.43 } ?? 0
                    let score = Float(max(plus, minus)) * 1.45 + Float(difference) * 0.7
                        - proximity / max(3, d) * 2.8 + angular - spacing + (first.dark ? 1.8 : 0)
                    if score > (selected?.score ?? -.infinity) { selected = (head, facing, d, score) }
                }
            }
        }
        var head: SIMD2<Float>?
        var direction: SIMD2<Float>?
        var tracked = false
        if let match = selected {
            let continuous = lastEyeTime.map { time - $0 < 0.22 } ?? false
            if continuous, let previousHead, let previousDirection {
                head = previousHead + (match.head - previousHead) * 0.62
                let cross = previousDirection.x * match.facing.y - previousDirection.y * match.facing.x
                let difference = atan2(cross, simd_dot(previousDirection, match.facing))
                let angle = min(0.35, max(-0.35, difference * 0.68))
                direction = SIMD2(previousDirection.x * cos(angle) - previousDirection.y * sin(angle),
                                  previousDirection.x * sin(angle) + previousDirection.y * cos(angle))
                lastEyeSpacing = (lastEyeSpacing ?? match.spacing) * 0.72 + match.spacing * 0.28
            } else {
                head = match.head
                direction = match.facing
                lastEyeSpacing = match.spacing
            }
            lastEyeTime = time
        } else if let previousHead, let previousDirection, let lastEyeTime, let lastEyeSpacing,
                  time - lastEyeTime < 0.22 {
            // Briefly keep tracking when an eye merges with another bright component.
            // Continue only if the current frame still shows both eye-like and body-color evidence.
            let reach = max(4, lastEyeSpacing * 1.65)
            let nearEye = eyeCandidates.contains {
                simd_distance($0.region.center, previousHead) < reach && $0.region.longSide <= lastEyeSpacing * 1.3
            }
            var colored = 0
            for offset: Float in [0.20, 0.48, 0.75, 1.03] {
                let rear = previousHead - previousDirection * lastEyeSpacing * offset
                let transverse = SIMD2(-previousDirection.y, previousDirection.x)
                for side: Float in [-0.33, 0, 0.33] {
                    let sample = rear + transverse * lastEyeSpacing * side
                    let x = min(width - 1, max(0, Int(sample.x))), y = min(height - 1, max(0, Int(sample.y)))
                    if matchesPlayer(color(x, y)) { colored += 1 }
                }
            }
            if nearEye && colored >= 4 {
                head = previousHead
                direction = previousDirection
                tracked = true
            }
        }
        if let head, let direction {
            previousHead = head
            previousDirection = direction
        } else if let lastEyeTime, time - lastEyeTime >= 0.22 {
            previousHead = nil
            previousDirection = nil
            lastEyeSpacing = nil
        }
        if let head, let direction, let spacing = lastEyeSpacing, !tracked {
            let normal = SIMD2(-direction.y, direction.x)
            let limit = max(3, Int(spacing * 1.55))
            var widths: [Float] = []
            for amount: Float in [0.45, 0.75, 1.03] {
                let center = head - direction * spacing * amount
                guard let i = raster.index(center), hud[i] == 0,
                      matchesPlayer(SIMD3<Int32>(raster.color(i))) else { continue }
                let reference = raster.color(i)
                var crossSection = 1
                for sign: Float in [-1, 1] {
                    for step in 1...limit {
                        guard let p = raster.index(center + normal * (Float(step) * sign)), hud[p] == 0 else { break }
                        let pixel = raster.color(p)
                        let similar = simd_distance(pixel / max(1, pixel.max()), reference / max(1, reference.max())) < 0.21
                        guard similar, pixel.max() >= max(66, reference.max() * 0.46) else { break }
                        crossSection += 1
                    }
                }
                if crossSection > 3 { widths.append(Float(crossSection)) }
            }
            if !widths.isEmpty {
                let width = widths.sorted()[widths.count / 2]
                bodyWidth = bodyWidth.map { 0.68 * $0 + 0.32 * width } ?? width
            }
        }
        let scale = max(3.8, bodyWidth ?? (lastEyeSpacing ?? max(4, side * 0.016)) * 1.45)
        guard head != nil, direction != nil else { return withoutGameplay(menu: false) }
        let observationTime = direct?.time ?? time
        let old = prior.flatMap { observationTime > $0.time && observationTime - $0.time < 0.17 && $0.size == size ? $0 : nil }
        if let old, !old.world.foreign.sectors.isEmpty {
            lastBodyEvidence = (old.time, old.world.foreign.sectors)
        }
        if old == nil || time - (lastBodyEvidence?.time ?? 0) > 0.14 { lastBodyEvidence = nil }
        let world: WorldFrame
        if let direct {
            guard let head, let direction, abs(direct.time - time) < 0.080,
                  let projected = direct.value.project(head: head, forward: direction, scale: scale,
                        width: width, height: height, setting: settings) else { return withoutGameplay(menu: false) }
            world = projected
        } else {
            world = raster.world(hud: hud, scale: scale, head: head, direction: direction, eyes: white,
                previousBoundary: old?.world.boundary.candidates ?? [],
                previousForeign: lastBodyEvidence?.points ?? [], settings: settings)
        }
        return observe(head: head, direction: direction, tracked: tracked, world: world, hudRects: hudRects,
                       scale: scale, time: time, width: width, height: height, direct: direct)
    }

    private func observe(head: SIMD2<Float>?, direction: SIMD2<Float>?, tracked: Bool, world: WorldFrame,
                         hudRects: [CGRect], scale: Float, time: Double, width: Int, height: Int,
                         direct: TimedWorld?) -> VisionReading {
        let observationTime = direct?.time ?? time
        let size = CGSize(width: width, height: height)
        let temporal = prior.flatMap {
            observationTime > $0.time && observationTime - $0.time < 0.17 && $0.size == size &&
            $0.proof == direct?.value.proof && $0.player == direct?.value.player ? $0 : nil
        }
        let old = temporal.flatMap {
            $0.zoom == direct.map { Array($0.value.camera[2...4]) } ? $0 : nil
        }
        var drive = Drive()
        var food = FoodStimulus()
        var foreign = ThreatStimulus(), boundary = ThreatStimulus(), uncertain = ThreatStimulus(), provisional = ThreatStimulus()
        var looming = SIMD2<Float>.zero
        if let head, let direction {
            let playerXY = direct.map { SIMD2($0.value.pose[0], $0.value.pose[1]) }
            let motion: SIMD2<Float>?
            if let direct, let playerXY, let old, let before = old.playerXY {
                let camera = direct.value.camera
                let factor = camera[2] * min(Float(width) / camera[3], Float(height) / camera[4])
                motion = (head - old.head) - (playerXY - before) * factor
            } else {
                motion = old.flatMap { cameraShift(before: $0.world.food, now: world.food, scale: scale) }
            }

            let pose = SensoryPose(head: head, forward: direction, scale: scale, fieldSide: Float(min(width, height)))
            food = encodeFood(world.food, pose: pose, sensitivity: settings.foodSensitivity)
            drive.food = food.input
            let interval = old.map { Float(observationTime - $0.time) }
            foreign = encodeThreat(world.foreign.sectors, prior: old?.world.foreign.sectors ?? [],
                pose: pose, previousHead: old?.head, elapsed: interval, cameraShift: motion, kind: "body", confidence: 0.90,owners:world.foreign.owners,priorOwners:old?.world.foreign.owners ?? [])
            boundary = encodeThreat(world.boundary.sectors, prior: old?.world.boundary.sectors ?? [],
                pose: pose, previousHead: old?.head, elapsed: interval, cameraShift: motion, kind: "boundary", confidence: 0.97)
            uncertain = encodeThreat(world.foreign.uncertainSectors, prior: old?.world.foreign.uncertainSectors ?? [],
                pose: pose, previousHead: old?.head, elapsed: interval, cameraShift: motion, kind: "uncertain", confidence: 0.48)
            provisional = encodeThreat(world.boundary.provisionalSectors, prior: old?.world.boundary.provisionalSectors ?? [],
                pose: pose, previousHead: old?.head, elapsed: interval, cameraShift: motion, kind: "exteriorCandidate", confidence: 0.72)
            let one = SIMD2<Float>(repeating: 1)
            let boundaryPresence = simd_max(boundary.staticInput, provisional.staticInput)
            let proximity = one - (one - foreign.staticInput) * (one - boundaryPresence) * (one - uncertain.staticInput)
            looming = one - (one - foreign.dynamicInput) * (one - simd_max(boundary.dynamicInput, provisional.dynamicInput)) * (one - uncertain.dynamicInput)
            drive.threat = combineThreat(staticInput: proximity, looming: looming)
            if let direct, let playerXY, let temporal, let before = temporal.playerXY,
               temporal.zoom.map({ Array($0.dropFirst()) }) == Array(direct.value.camera[3...4]) {
                // Approximate translation against a stationary world. Camera
                // panning and zoom are not motion of the body.
                let worldDelta = before-playerXY
                let diameter = direct.value.playerWidth ?? 0
                let dt = Float(observationTime-temporal.time)
                if diameter > 0, simd_length(worldDelta) < 3*diameter {
                    drive.flow = motionDrive(worldDelta * (scale/diameter),direction,scale,dt)
                }
            } else if direct == nil, let motion, let interval {
                drive.flow = motionDrive(motion,direction,scale,interval)
            }
            if let direct, let prior, prior.sequence == direct.value.seq, prior.proof == direct.value.proof,
               prior.player == direct.value.player, prior.time == direct.time {
                drive = prior.response
            } else {
                prior = Observation(time:observationTime,size:size,head:head,world:world,playerXY:playerXY,
                    sequence:direct?.value.seq,player:direct?.value.player,proof:direct?.value.proof,
                    zoom:direct.map { Array($0.value.camera[2...4]) },response:drive)
            }
        } else {
            prior = nil
        }
        return VisionReading(head: head, forward: direction, tracked: tracked, poseTime: direct?.value.proof != nil ? time : lastEyeTime ?? time, world: world, hud: hudRects,
                             scale: scale, foodBySide: food.sides, foreignBySide: foreign.staticInput,
                             boundaryBySide: boundary.staticInput, loomingBySide: looming, drive: drive,
                             foodSectors: food.sectors,
                             obstacleStimuli: foreign.obstacles + boundary.obstacles + uncertain.obstacles + provisional.obstacles,
                             menu: false, width: width, height: height, worldTime: direct?.time, worldSequence: direct?.value.seq,
                             browserHeading: direct?.value.pose[2], browserAim: direct?.value.aim)
    }

    private func exclusions(for size: CGSize) -> ([CGRect], [UInt8]) {
        if let (cachedSize, rects, mask) = hudCache, cachedSize == size { return (rects, mask) }
        let w = Int(size.width), h = Int(size.height)
        let rects = settings.hud.map { b in
            CGRect(x: CGFloat(b[0]) * size.width, y: CGFloat(b[1]) * size.height,
                   width: CGFloat(b[2]) * size.width, height: CGFloat(b[3]) * size.height)
                .integral.intersection(CGRect(origin: .zero, size: size))
        }.filter { !$0.isNull && !$0.isEmpty }
        var mask = [UInt8](repeating: 0, count: w * h)
        for b in rects {
            for y in Int(b.minY)..<Int(b.maxY) {
                for x in Int(b.minX)..<Int(b.maxX) { mask[y * w + x] = 1 }
            }
        }
        hudCache = (size, rects, mask)
        return (rects, mask)
    }

    private func cameraShift(before: [FoodParticle], now: [FoodParticle], scale: Float) -> SIMD2<Float>? {
        guard before.count >= 4, now.count >= 4 else { return nil }
        let radius = max(4, scale * 1.1)
        let bucket = max(1.2, scale * 0.18)
        var votes: [SIMD2<Int32>: (Int, SIMD2<Float>)] = [:]
        for a in now.prefix(140) {
            for b in before.prefix(150) {
                let movement = a.position - b.position
                guard simd_length_squared(movement) < radius * radius,
                      abs(a.diameter - b.diameter) < max(2, a.diameter * 0.55) else { continue }
                let key = SIMD2(Int32((movement.x / bucket).rounded()), Int32((movement.y / bucket).rounded()))
                let old = votes[key] ?? (0, .zero)
                votes[key] = (old.0 + 1, old.1 + movement)
            }
        }
        guard let best = votes.values.max(by: { $0.0 < $1.0 }),
              best.0 >= max(4, min(now.count, before.count, 140) / 7) else { return nil }
        return best.1 / Float(best.0)
    }
}

func visionProbe() throws {
    let width = 640, height = 360
    var stored: CVPixelBuffer?
    guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &stored) == kCVReturnSuccess,
          let image = stored else { throw Failure("Не удалось выделить тестовый кадр.") }
    CVPixelBufferLockBaseAddress(image, [])
    guard let raw = CVPixelBufferGetBaseAddress(image) else {
        CVPixelBufferUnlockBaseAddress(image, [])
        throw Failure("Нет адреса тестового кадра.")
    }
    let pixels = raw.assumingMemoryBound(to: UInt8.self)
    let row = CVPixelBufferGetBytesPerRow(image)
    memset(pixels, 0, row * height)
    func paint(_ x: Int, _ y: Int, _ r: Int, _ bgr: SIMD3<UInt8>) {
        for dy in -r...r {
            for dx in -r...r where dx * dx + dy * dy <= r * r {
                let index = (y + dy) * row + (x + dx) * 4
                pixels[index] = bgr.x
                pixels[index + 1] = bgr.y
                pixels[index + 2] = bgr.z
                pixels[index + 3] = 255
            }
        }
    }
    paint(306, 180, 18, SIMD3(220, 36, 150))
    paint(287, 180, 15, SIMD3(220, 36, 150))
    paint(315, 173, 4, SIMD3(repeating: 243))
    paint(315, 187, 4, SIMD3(repeating: 243))
    paint(363, 146, 3, SIMD3(68, 221, 68))
    paint(378, 151, 10, SIMD3(68, 221, 68))
    paint(387, 129, 4, SIMD3(68, 221, 68))
    for y in stride(from: 221, through: 270, by: 9) {
        paint(386, y, 10, y < 249 ? SIMD3(31, 218, 215) : SIMD3(216, 31, 170))
    }
    // A dark stripe splits the colored core. A separate pellet sits beside it.
    for y in 242...246 {
        for x in 376...396 { pixels[(y * row + x * 4) + 1] = 0; pixels[(y * row + x * 4) + 2] = 0 }
    }
    paint(405, 244, 3, SIMD3(68, 221, 68))
    // A red snake reaches the left edge. Its visible sides must stay in the body mask.
    for x in stride(from: 14, through: 134, by: 8) {
        paint(x, 93, 13, SIMD3(22, 24, 174))
    }
    // A thinner opponent with alternating colors, independent of the player's scale.
    for x in stride(from: 85, through: 134, by: 5) {
        paint(x, 241, 4, x % 2 == 0 ? SIMD3(140, 130, 65) : SIMD3(23, 105, 119))
    }
    // A saturated leaderboard heading and intentionally dark-red exterior.
    paint(528, 10, 4, SIMD3(repeating: 248))
    for y in 1..<height {
        let edge = 538 + y / 8
        for x in edge..<width {
            let i = y * row + x * 4
            pixels[i] = 9
            pixels[i + 1] = 4
            pixels[i + 2] = UInt8(x - edge < 4 ? 197 : 82)
            pixels[i + 3] = 255
        }
    }
    CVPixelBufferUnlockBaseAddress(image, [])
    let vision = Vision(radius: 0.2)
    vision.calibrate(image: image, at: CGPoint(x: 305.0 / 640, y: 0.5))
    guard let first = vision.analyze(image, time: 0.967), first.world.boundary.contour.isEmpty,
          !first.world.boundary.candidates.isEmpty else { throw Failure("Boundary confirmation requires two observations.") }
    guard let scene = vision.analyze(image, time: 1) else {
        throw Failure("Vision did not return observations for the fixture.")
    }
    guard let head = scene.head, let forward = scene.forward,
          simd_distance(head, SIMD2(310, 180)) < 10, forward.x > 0.8,
          scene.world.food.count == 4, scene.world.food.filter(\.valuable).count == 1,
          scene.world.clusters.count == 1, scene.world.foreign.count >= 3, !scene.world.player.isEmpty,
          !scene.world.boundary.contour.isEmpty, scene.world.foreign.runs.count > 15,
          scene.world.foreign.runs.contains(where: { $0.x < 15 && $0.y > 83 && $0.y < 101 }),
          scene.world.boundary.exterior.allSatisfy({ $0.x > 490 }),
          scene.drive.food.x > scene.drive.food.y, scene.drive.threat.y > scene.drive.threat.x,
          scene.foreignBySide.y > 0, !scene.menu
    else {
        throw Failure("Vision fixture failed (scale \(scene.scale), food \(scene.world.food.map { [ $0.position.x, $0.position.y, $0.diameter, $0.confidence ] }), clusters \(scene.world.clusters.count), foreign regions \(scene.world.foreign.count), boundary spans \(scene.world.boundary.contour.count), drive \(scene.drive)).")
    }
    let rect = CGRect(x: -640, y: -390, width: width, height: height)
    let target = Target(id: 1, pid: 1, window: rect, crop: rect, displayBounds: rect, display: 1,
                        displayPixels: rect.size, inset: 16, title: "")
    guard let left = scene.cursor(-0.5, target: target), let right = scene.cursor(0.5, target: target),
          target.permits(left), target.permits(right), left.y < right.y else {
        throw Failure("Не пройдена проверка геометрии моторного выхода.")
    }
    CVPixelBufferLockBaseAddress(image, [])
    paint(315, 173, 4, SIMD3(220, 36, 150))
    CVPixelBufferUnlockBaseAddress(image, [])
    guard let partial = vision.analyze(image, time: 1.10), partial.tracked, partial.head != nil,
          let expired = vision.analyze(image, time: 1.30), expired.head == nil else {
        throw Failure("Не пройдена проверка краткого сопровождения головы.")
    }
    vision.reset()
    CVPixelBufferLockBaseAddress(image, [])
    paint(315, 173, 4, SIMD3(repeating: 243))
    CVPixelBufferUnlockBaseAddress(image, [])
    guard let next = vision.analyze(image, time: 1.34), next.head != nil, !next.tracked else {
        throw Failure("Сброс игровой сессии потерял цвет калибровки.")
    }
    CVPixelBufferLockBaseAddress(image, [])
    memset(pixels, 0, row * height)
    for x in 290...350 {
        paint(x, 173, 6, SIMD3(27, 99, 181))
        paint(x, 210, 6, SIMD3(68, 171, 115))
    }
    CVPixelBufferUnlockBaseAddress(image, [])
    guard let menu = vision.analyze(image, time: 1.37), menu.menu, menu.world.food.isEmpty,
          menu.world.foreign.runs.isEmpty, menu.head == nil, menu.drive.food == .zero,
          menu.drive.threat == .zero else { throw Failure("Game-over form reached the perception or stimulation path.") }
    try occupancyProbe()
    try sensoryProbe()
    let directVision = Vision(radius: 0.2)
    let proof: UInt32 = 0xDC3BA8
    let snapshot = SafariSnapshot(seq: 1, player: 1, pose: [960, 1000, 0.3],
        camera: [960, 1000, 1, Float(width), Float(height), 1000], food: [[1000,1000,5]],
        prey: [], snakes: [], proof: proof,ids:[],widths:[],playerWidth:29,radius:1000)
    let decoder = JSONDecoder()
    let base = """
        {"seq":1,"player":1,"pose":[0,0,0],"camera":[0,0,1,640,480,1000],
         "food":[],"prey":[],"snakes":[],"ids":[],"widths":[],"playerWidth":29,"radius":980}
        """
    let legacy = try decoder.decode(Float.self,from:Data("3.141592653589793".utf8))
    guard legacy > Float.pi else { throw Failure("Expected legacy JSON pi rejection.") }
    for value in [Double.pi, -Double.pi, Double.pi.nextDown, Double.pi.nextUp,
                  -Double.pi.nextDown, -Double.pi.nextUp, Double(legacy), -Double(legacy), 3 * Double.pi] {
        let json = String(base.dropLast()) + ",\"aim\":\(value)}"
        let decoded = try decoder.decode(SafariSnapshot.self,from:Data(json.utf8))
        guard decoded.valid, let angle = decoded.aim, abs(cos(angle)+1)<0.00001 else {
            throw Failure("Circular diagnostic aim rejected legitimate coordinates.")
        }
    }
    let malformed = String(base.dropLast()) + ",\"aim\":\"bad\"}"
    for json in [base,malformed] {
        let decoded = try decoder.decode(SafariSnapshot.self,from:Data(json.utf8))
        guard decoded.valid, decoded.aim == nil else { throw Failure("Optional diagnostic aim blocked geometry.") }
    }
    let received = TimedWorld(value: snapshot, time: 2)
    guard directVision.analyze(image, time: 2, direct: received)?.head == nil else {
        throw Failure("Unverified browser tab supplied a motor pose.")
    }
    CVPixelBufferLockBaseAddress(image, [])
    paint(Int(Float(width)*0.06), Int(Float(height)*0.54), 4, SIMD3(168,59,220))
    paint(Int(Float(width)*0.94), Int(Float(height)*0.44), 4, SIMD3(168,59,220))
    CVPixelBufferUnlockBaseAddress(image, [])
    guard !directVision.calibrated,
          let verified = directVision.analyze(image, time: 2, direct: received),
          verified.head == SIMD2(Float(width)/2, Float(height)/2),
          verified.browserHeading == 0.3, verified.world.food.count == 1,
          directVision.analyze(image, time: 2.09, direct: received)?.head == nil else {
        throw Failure("Browser proof, pixel-independent pose or stale-input rejection failed.")
    }
    let recovering = ObservationRecovery(began: 2, target: target, proof: proof, player: 1,
        viewport: [Float(width), Float(height)])
    func resumes(_ world: SafariSnapshot = snapshot, now: Double = 2.08, frame: Double = 2.06,
                 frames: Int = 3, sequence: Int? = 1, source: Double? = 2.06) -> Bool {
        recovering.permits(now:now,target:target,world:TimedWorld(value:world,time:2.06),
            frameTime:frame,sequence:sequence,sourceTime:source,stableFrames:frames)
    }
    var wrongTab = snapshot
    wrongTab.proof = proof + 1
    let wrongPlayer = SafariSnapshot(seq: 2, player: 2, pose: snapshot.pose, camera: snapshot.camera,
        food: [], prey: [], snakes: [], proof: proof, ids: [], widths: [], playerWidth: 29, radius: 1000)
    guard resumes(), !resumes(wrongTab), !resumes(wrongPlayer), !resumes(now:2.81), !resumes(frame:1.999),
          !resumes(frames:2), !resumes(sequence:2), !resumes(source:nil) else {
        throw Failure("Same-session observation recovery accepted stale or mismatched evidence.")
    }
    print("Observation recovery: fresh same-session frames pass. Stale and mismatched frames fail.")
    var round = RoundContinuation(token: UUID(), proof: proof, endedPlayer:1, now: 2)
    func verifiedPoint(_ id: Int, _ at: Double = 2.01) -> CGPoint? {
        round.confirm([0.5,0.5,0.20,0.1], frame: CapturedFrame(pixels:image,time:2,id:id),
                      target:target,now:at,sentAt:2)
    }
    guard verifiedPoint(1) == nil, verifiedPoint(2) == nil else { throw Failure("Missing button was accepted.") }
    CVPixelBufferLockBaseAddress(image, [])
    paint(width/2,height/2,4,SIMD3(168,59,220))
    CVPixelBufferUnlockBaseAddress(image, [])
    guard verifiedPoint(3,2.3) == nil, verifiedPoint(4) == nil, verifiedPoint(4) == nil,
          verifiedPoint(5) == CGPoint(x:rect.midX,y:rect.midY), verifiedPoint(6) == nil else {
        throw Failure("Restart evidence must use two fresh distinct frames, one click and signed coordinates.")
    }
    guard RoundContinuation.confirmsDeath(proof:proof,expectedProof:proof,endedPlayer:1,expectedPlayer:1),
          !RoundContinuation.confirmsDeath(proof:proof+1,expectedProof:proof,endedPlayer:1,expectedPlayer:1),
          !RoundContinuation.confirmsDeath(proof:proof,expectedProof:proof,endedPlayer:nil,expectedPlayer:1),
          !round.acceptsNewPlayer(wrongPlayer) else { throw Failure("Death or click acknowledgement gate failed.") }
    round.acknowledged = true
    guard !round.acceptsNewPlayer(snapshot), !round.acceptsNewPlayer(wrongTab),
          round.acceptsNewPlayer(wrongPlayer) else { throw Failure("New round identity gate failed.") }
    directVision.setHUD([[0.25,0.25,0.5,0.5]])
    guard directVision.analyze(image,time:2,direct:received)?.hud.count == 1 else { throw Failure("HUD cache did not update.") }
    print("Restart proof: missing, stale, duplicate and replay rejected. HUD updated.")
    print("Safari viewport proof: a matching current tab passes without pixel-head calibration; missing and stale proof fail.")
    print("Vision OK: scale, tracking expiry, calibration, HUD exclusion, food value and clusters, body occupancy, red boundary, sensory direction, and cursor geometry")
}

// An explicit local fixture path keeps captured pixels out of the runtime telemetry.
func readVisionFixture(_ args: ArraySlice<String>) throws -> (CVPixelBuffer, CGPoint, Int) {
    let fields = Array(args)
    guard fields.count == 9,
          let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: fields[0]) as CFURL, nil),
          let input = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let x = Int(fields[1]), let y = Int(fields[2]), let w = Int(fields[3]), let h = Int(fields[4]),
          let sampleX = Double(fields[5]), let sampleY = Double(fields[6]),
          let width = Int(fields[7]), let repetitions = Int(fields[8]),
          w > 0, h > 0, width >= 120, width <= w, (1...20).contains(repetitions),
          let image = input.cropping(to: CGRect(x: x, y: y, width: w, height: h)) else {
        throw Failure("Usage: --frame-probe path cropX cropY cropW cropH sampleX sampleY outputWidth repeats")
    }
    let height = Int(Double(width) / Double(w) * Double(h))
    var buffer: CVPixelBuffer?
    guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess,
          let buffer else { throw Failure("Could not allocate the local frame fixture.") }
    CVPixelBufferLockBaseAddress(buffer, [])
    let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info) else {
        CVPixelBufferUnlockBaseAddress(buffer, [])
        throw Failure("Could not draw the local frame fixture.")
    }
    context.interpolationQuality = .medium
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    CVPixelBufferUnlockBaseAddress(buffer, [])
    return (buffer, CGPoint(x: sampleX, y: sampleY), repetitions)
}

func visionFileProbe(_ args: ArraySlice<String>) throws {
    let (buffer, sample, repetitions) = try readVisionFixture(args)
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    let vision = Vision(radius: 0.20)
    vision.calibrate(image: buffer, at: sample)
    let start = monotonic()
    var scene: VisionReading?
    for index in 0..<repetitions { scene = vision.analyze(buffer, time: 1 + Double(index) / 30) }
    guard let scene else { throw Failure("Could not analyse the local frame fixture.") }
    let world = scene.world
    print(String(format: "%dx%d  head=%@  scale=%.1f  %d food (%d valuable); %d clusters; %d foreign regions, %d spans; %d boundary spans; %.1f ms/frame",
                 width, height, scene.head.map { String(describing: $0) } ?? "unresolved", scene.scale,
                 world.food.count, world.food.filter(\.valuable).count, world.clusters.count,
                 world.foreign.count, world.foreign.runs.count, world.boundary.contour.count,
                 (monotonic() - start) * 1000 / Double(repetitions)))
    print("Applied normalized input food \(scene.drive.food), threat \(scene.drive.threat)")
    for cluster in world.clusters.prefix(4) {
        print("Cluster at \(cluster.position): \(cluster.count) particles, estimated value \(cluster.totalValue)")
    }
    if let head = scene.head, let forward = scene.forward {
        print("Head at \(head / SIMD2(Float(width), Float(height))); direction \(forward)")
    }
    if ProcessInfo.processInfo.environment["DROSLITHER_DIAGNOSTIC_POINTS"] == "1" {
        for food in world.food {
            print(String(format: "food %.3f,%.3f diameter=%.1f relativeValue=%.2f",
                         food.position.x / Float(width), food.position.y / Float(height), food.diameter, food.relativeValue))
        }
    }
}


extension Raster {
    func hasViewportProof(_ proof: UInt32, extra: SIMD2<Float>? = nil) -> Bool {
        let color = SIMD3<Float>(Float((proof >> 16) & 255), Float((proof >> 8) & 255), Float(proof & 255))
        let anchors: [SIMD2<Float>] = [SIMD2(0.06, 0.54), SIMD2(0.94, 0.44)]
        for anchor in anchors + (extra.map { [$0] } ?? []) {
            let cx = Int(anchor.x * Float(width)), cy = Int(anchor.y * Float(height))
            let dx = anchor == extra ? 2 : max(2, width / 35), dy = anchor == extra ? 2 : max(2, height / 35)
            var found = false
            for y in max(1, cy-dy)...min(height-2, cy+dy) {
                for x in max(1, cx-dx)...min(width-2, cx+dx) {
                    let i = y * width + x
                    if simd_distance(self.color(i), color) <= 16,
                       simd_distance(self.color(i+1), color) <= 16,
                       simd_distance(self.color(i+width), color) <= 16 { found = true; break }
                }
                if found { break }
            }
            if !found { return false }
        }
        return true
    }
}
