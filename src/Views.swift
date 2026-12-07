import AppKit
import simd

@MainActor
final class BrainView: NSView {
    private let pixels = CALayer()
    private let title = NSTextField(labelWithString: "")
    private let controls = NSTextField(labelWithString: "Вращение — мышь · Масштаб — прокрутка · Сброс — двойной щелчок")
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private var points: [SIMD3<Float>] = []
    private var energy: [Float] = []
    private var projected: [Int] = []
    private var anatomy: [UInt32] = []
    private var radius: Float = 1
    private var azimuth: Float = 0
    private var elevation: Float = 0
    private var zoom: Float = 1
    private var width = 0
    private var height = 0
    private var loading = true
    private var error: String?
    private var enabled = true
    private var phase = "Готовность"

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.03, green: 0.06, blue: 0.1, alpha: 1).cgColor
        layer?.masksToBounds = true
        pixels.contentsGravity = .resize
        layer?.addSublayer(pixels)
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        controls.font = .systemFont(ofSize: 11)
        for label in [title, controls] {
            label.textColor = NSColor(srgbRed: 0.72, green: 0.84, blue: 0.91, alpha: 1)
            label.maximumNumberOfLines = 1
            label.lineBreakMode = .byTruncatingTail
            addSubview(label)
        }
        refreshCaption()
        setAccessibilityLabel("Трёхмерная карта мозга дрозофилы")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func configure(_ cloud: PointCloud) {
        loading = false
        guard let first = cloud.positions.first,
              cloud.positions.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else {
            setError("Координаты нейронов недоступны.")
            return
        }
        let lower = cloud.positions.reduce(first, simd_min)
        let upper = cloud.positions.reduce(first, simd_max)
        let center = (lower + upper) * 0.5
        radius = max(0.1, simd_length(upper - center))
        points = cloud.positions.map { $0 - center }
        energy = Array(repeating: 0, count: points.count)
        fit()
        refreshCaption()
    }

    func setEnabled(_ value: Bool) {
        guard enabled != value else { return }
        enabled = value
        refreshCaption()
        drawCloud()
    }

    func setPhase(_ value: String) {
        phase = value
        refreshCaption()
    }

    func setError(_ message: String) {
        loading = false
        error = message
        refreshCaption()
        drawCloud()
    }

    func resetActivity() {
        energy = Array(repeating: 0, count: points.count)
        drawCloud()
    }

    func update(_ glow: [Float], elapsed: Double) {
        guard enabled, glow.count == points.count else { return }
        let decay = Float(exp(-max(0, elapsed) / 0.18))
        for index in glow.indices {
            let rate = glow[index]
            // Fixed monotonic compression maintains contrasts above 55 Hz and
            // does not make low-rate populations brighter when others fall silent.
            let target: Float = rate.isFinite ? log1p(max(0, rate) / 12) / log1p(500 / 12.0) : 0
            energy[index] = max(min(1, target), energy[index] * decay)
        }
        drawCloud()
    }

    func fit() {
        azimuth = 0
        elevation = 0
        zoom = 1
        reproject()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount == 2 { fit() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard enabled else { return }
        azimuth -= Float(event.deltaX) * 0.010
        elevation = min(1.45, max(-1.45, elevation + Float(event.deltaY) * 0.010))
        reproject()
    }

    override func scrollWheel(with event: NSEvent) {
        changeZoom(Float(event.scrollingDeltaY) * 0.022)
    }

    override func magnify(with event: NSEvent) {
        changeZoom(Float(event.magnification))
    }

    private func changeZoom(_ delta: Float) {
        guard enabled else { return }
        zoom = min(4, max(0.6, zoom * exp(delta)))
        reproject()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pixels.frame = layer?.bounds ?? bounds
        CATransaction.commit()
        title.frame = NSRect(x: 12, y: 9, width: max(0, bounds.width - 24), height: 20)
        controls.frame = NSRect(x: 12, y: max(0, bounds.height - 23), width: max(0, bounds.width - 24), height: 16)
        let scale = 760 / max(760, bounds.width, bounds.height)
        let size = (Int(bounds.width * scale), Int(bounds.height * scale))
        if size != (width, height) {
            (width, height) = size
            reproject()
        }
    }

    private func refreshCaption() {
        title.stringValue = !enabled ? "3D-визуализация выключена" : error
            ?? (loading ? "Загрузка пространственных данных…" : "Мозг · \(phase)")
        controls.isHidden = !enabled || loading || error != nil
    }

    // Project the real three-dimensional coordinates into a native Core Animation layer.
    // Depth shades the anatomy, and the same neuron rows index the live rate overlay.
    private func reproject() {
        guard width > 18, height > 18, !points.isEmpty else { return }
        let ax = cos(azimuth), az = sin(azimuth)
        let ey = cos(elevation), ez = sin(elevation)
        let scale = Float(min(width, height)) * 0.6 * zoom / radius
        anatomy = Array(repeating: 0x0008111D, count: width * height)
        projected = Array(repeating: -1, count: points.count)
        for (index, point) in points.enumerated() {
            let x = ax * point.x - az * point.z
            let z = az * point.x + ax * point.z
            let y = ey * point.y - ez * z
            let depth = ez * point.y + ey * z
            let px = width / 2 + Int(x * scale)
            let py = height / 2 - Int(y * scale)
            guard px > 0, px < width - 2, py > 0, py < height - 2 else { continue }
            let position = py * width + px
            projected[index] = position
            let light = UInt32(70 + 50 * max(0, min(1, 0.5 + depth / (2 * radius))))
            let body = (light << 16) | ((light + 55) << 8) | (light + 85)
            anatomy[position] = max(anatomy[position], body)
            anatomy[position + 1] = max(anatomy[position + 1], body)
            anatomy[position + width] = max(anatomy[position + width], body)
        }
        drawCloud()
    }

    private func drawCloud() {
        guard enabled, error == nil, !anatomy.isEmpty else {
            pixels.contents = nil
            return
        }
        var buffer = anatomy
        for (index, position) in projected.enumerated() where position >= 0 && energy[index] > 0.028 {
            let power = energy[index]
            let red = UInt32(90 + 165 * power)
            let green = UInt32(178 + 77 * power)
            let blue = UInt32(217 + 38 * power)
            let color = (red << 16) | (green << 8) | blue
            for p in [position - 1, position, position + 1, position - width, position + width, position + width + 1] {
                buffer[p] = max(buffer[p], color)
            }
        }
        let bytes = buffer.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: bytes as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: 4 * width, space: colorSpace,
                                  bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pixels.contents = image
        CATransaction.commit()
    }
}

@MainActor
final class VisualPane: NSView {
    private let brain: BrainView
    private let preview: NSView

    init(brain: BrainView, preview: NSView) {
        self.brain = brain
        self.preview = preview
        super.init(frame: .zero)
        preview.wantsLayer = true
        preview.clipsToBounds = true
        addSubview(brain)
        addSubview(preview)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layout() {
        super.layout()
        let previewWidth = preview.isHidden ? 0 : floor(bounds.width * 0.43)
        let brainWidth = max(0, bounds.width - (preview.isHidden ? 0 : previewWidth + 8))
        brain.frame = NSRect(x: 0, y: 0, width: brainWidth, height: bounds.height)
        preview.frame = NSRect(x: brainWidth + 8, y: 0, width: previewWidth, height: bounds.height)
    }
}

final class PreviewView: NSView {
    var showsOverlays = true
    var renderedFrame: CapturedFrame?
    var image: CGImage?
    var reading: VisionReading?
    var aim: CGPoint?
    var inset: CGPoint = .zero
    var selected: ((CGPoint, CapturedFrame) -> Void)?

    override var isFlipped: Bool { true }
    var imageRect: CGRect {
        guard let image else { return .zero }
        return AVFit(CGSize(width: image.width, height: image.height), bounds)
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let rect = imageRect
        if rect.contains(point), let renderedFrame {
            selected?(CGPoint(x: (point.x - rect.minX) / rect.width,
                              y: (point.y - rect.minY) / rect.height), renderedFrame)
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: self.bounds)
        context.setFillColor(NSColor.black.cgColor)
        context.fill(dirtyRect.intersection(self.bounds))
        guard let image else {
            ("Предпросмотр · ожидается захват" as NSString).draw(at: CGPoint(x: 12, y: 12), withAttributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor
            ])
            return
        }
        let rect = imageRect
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
        context.setStrokeColor(NSColor.systemCyan.cgColor)
        context.setLineWidth(1)
        context.stroke(rect.insetBy(dx: rect.width * inset.x, dy: rect.height * inset.y))
        guard showsOverlays, let reading else { return }
        func at(_ p: SIMD2<Float>) -> CGPoint {
            CGPoint(x: rect.minX + CGFloat(p.x) * rect.width / CGFloat(reading.width),
                    y: rect.minY + CGFloat(p.y) * rect.height / CGFloat(reading.height))
        }
        func circles(_ marks: [SIMD2<Float>], radius: CGFloat, color: NSColor) {
            context.setStrokeColor(color.cgColor)
            for mark in marks.prefix(350) {
                let p = at(mark)
                context.strokeEllipse(in: CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius))
            }
        }
        let world = reading.world
        let sx = rect.width / CGFloat(reading.width), sy = rect.height / CGFloat(reading.height)
        func bounds(_ area: CGRect) -> CGRect {
            CGRect(x: rect.minX + area.minX * sx, y: rect.minY + area.minY * sy,
                   width: area.width * sx, height: area.height * sy)
        }
        func runs(_ spans: [MaskRun], step: Int, color: NSColor) {
            context.setFillColor(color.cgColor)
            context.beginPath()
            for span in spans {
                context.addRect(bounds(CGRect(x: span.x, y: span.y, width: span.length, height: step)))
            }
            context.fillPath()
        }
        for hud in reading.hud {
            context.setFillColor(NSColor.systemGray.withAlphaComponent(0.26).cgColor)
            context.fill(bounds(hud))
            context.setStrokeColor(NSColor.systemGray.withAlphaComponent(0.78).cgColor)
            context.stroke(bounds(hud))
        }
        runs(world.boundary.exterior, step: 2, color: .systemRed.withAlphaComponent(0.24))
        runs(world.boundary.contour, step: 2, color: .systemRed)
        runs(world.boundary.provisional, step: 1, color: .systemYellow.withAlphaComponent(0.72))
        runs(world.player, step: 2, color: .systemBlue.withAlphaComponent(0.56))
        runs(world.foreign.runs, step: 2, color: .systemOrange.withAlphaComponent(0.56))
        if let near = world.boundary.nearest { circles([near], radius: 4, color: .systemRed) }
        if let near = world.foreign.nearest { circles([near], radius: 4, color: .systemOrange) }
        circles(world.foreignHeads, radius: 5, color: .systemOrange)
        context.setStrokeColor(NSColor.systemGray.withAlphaComponent(0.72).cgColor)
        context.setLineDash(phase: 0, lengths: [2, 3])
        for area in world.uncertain { context.stroke(bounds(area)) }
        for cluster in world.clusters.prefix(12) {
            let c = at(cluster.position)
            let r = max(6, CGFloat(cluster.radius) * sx)
            context.setStrokeColor(NSColor.systemMint.withAlphaComponent(CGFloat(min(0.85, 0.40 + cluster.density * 80))).cgColor)
            context.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        context.setLineDash(phase: 0, lengths: [])
        for particle in world.food.prefix(400) {
            circles([particle.position], radius: particle.valuable ? 4.5 : 2.6, color: particle.valuable ? .systemYellow : .systemGreen)
        }
        let legend = "Еда • крупная • скопления    Тело • соперник • граница • интерфейс"
        (legend as NSString).draw(at: CGPoint(x: 8, y: 8), withAttributes: [
            .font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.labelColor
        ])
        if let head = reading.head, let forward = reading.forward {
            let marker: NSColor = reading.tracked ? .systemYellow : .systemCyan
            circles([head], radius: 6, color: marker)
            context.setStrokeColor(marker.cgColor)
            context.move(to: at(head)); context.addLine(to: at(head + forward * 30)); context.strokePath()
            for side in [Float(-1), 1] {
                let normal = SIMD2(-forward.y, forward.x)
                let end = head + (forward * 0.62 + normal * side * 0.79) * 62
                context.move(to: at(head)); context.addLine(to: at(end)); context.strokePath()
            }
            if let aim {
                let p = CGPoint(x: rect.minX + aim.x * rect.width, y: rect.minY + aim.y * rect.height)
                context.setStrokeColor(NSColor.systemPink.cgColor)
                context.move(to: at(head)); context.addLine(to: p); context.strokePath()
            }
        }
    }
}

private func AVFit(_ size: CGSize, _ bounds: CGRect) -> CGRect {
    let scale = min(bounds.width / size.width, bounds.height / size.height)
    let w = size.width * scale, h = size.height * scale
    return CGRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h)
}

final class MouseTestView: NSView {
    var event: ((String) -> Void)?
    override func mouseDown(with input: NSEvent) {
        if input.cgEvent?.getIntegerValueField(.eventSourceUserData) == 0x44524F534C495448 { event?("down") }
    }
    override func mouseUp(with input: NSEvent) {
        if input.cgEvent?.getIntegerValueField(.eventSourceUserData) == 0x44524F534C495448 { event?("up") }
    }
    override func draw(_ rect: NSRect) {
        NSColor(srgbRed: 0.06, green: 0.11, blue: 0.18, alpha: 1).setFill()
        bounds.fill()
        let text = "Проверка мыши внутри этого окна"
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18),
                                                    .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: bounds.height * 0.66), withAttributes: attrs)
    }
}
