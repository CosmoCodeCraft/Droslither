import AppKit

struct ResearchSample {
    let time: Double
    let values: [Double?]
    let engaged: Bool
    let worldFresh: Bool?
}

struct WorkspaceEvent {
    let date = Date()
    let time: Double
    let session: UUID
    let subsystem: String
    let severity: String
    let message: String
}

@MainActor
final class ResearchPlot: NSView {
    var trackLabel = "Управление / Safari"
    var series: [(title: String, unit: String, range: ClosedRange<Double>, color: NSColor)] = [
        ("Длина", "ед.", 0...1, .systemGreen),
        ("Ближайшее препятствие", "шир. тела", 0...12, .systemOrange),
        ("DNa12 · правый − левый", "Гц", -250...250, .systemTeal),
        ("Нейронный поворот", "±1", -1...1, .systemIndigo),
        ("Курсор · подтверждение", "мс", 0...160, .systemBlue),
        ("Возраст данных Safari", "мс", 0...160, .systemOrange)
    ]
    var samples: [ResearchSample] = [] { didSet { needsDisplay = true } }
    var events: [WorkspaceEvent] = [] { didSet { needsDisplay = true } }
    var duration = 30.0 { didSet { selection = nil; needsDisplay = true } }
    var held = false { didSet { if !held { selection = nil }; needsDisplay = true } }
    private var selection: Double?
    private var latestTime: Double { samples.last?.time ?? 0 }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        mouseDragged(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let fraction = max(0, min(1, (point.x - 168) / max(1, bounds.width - 192)))
        selection = latestTime - duration + Double(fraction) * duration
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 123 || event.keyCode == 124 {
            let step = event.keyCode == 123 ? -0.125 : 0.125
            selection = max(latestTime - duration, min(latestTime, (selection ?? latestTime) + step))
            needsDisplay = true
        } else { super.keyDown(with: event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let inset: CGFloat = 168
        let right = bounds.width - 24
        guard right > inset, bounds.height >= 220 else { return }
        let end = latestTime
        let start = end - duration
        let visible = samples.filter { $0.time >= start }
        let row = (bounds.height - 50) / CGFloat(series.count)
        let guide = selection ?? end
        let selected = visible.min { abs($0.time - guide) < abs($1.time - guide) }
        func x(_ t: Double) -> CGFloat { inset + (right - inset) * CGFloat((t - start) / duration) }
        func label(_ text: String, _ p: CGPoint, numeric: Bool = false) {
            (text as NSString).draw(at: p, withAttributes: [
                .font: numeric ? NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular) : NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.labelColor])
        }
        func line(_ a: CGPoint, _ b: CGPoint, _ color: NSColor) {
            color.setStroke()
            let path = NSBezierPath()
            path.move(to: a)
            path.line(to: b)
            path.stroke()
        }
        for (i, channel) in series.enumerated() {
            let top = CGFloat(i) * row + 10
            let height = row - 13
            let observed = visible.compactMap { $0.values[i] }
            let lo = min(channel.range.lowerBound, observed.min() ?? channel.range.lowerBound)
            let hi = max(channel.range.upperBound, observed.max() ?? channel.range.upperBound)
            func y(_ value: Double) -> CGFloat { top + height * CGFloat((hi - value) / max(0.001, hi - lo)) }
            label(channel.title, CGPoint(x: 7, y: top))
            let value = selected?.values[i].map { String(format: "%.1f %@", $0, channel.unit) } ?? "—"
            label(value, CGPoint(x: 7, y: top + 15), numeric: true)
            line(CGPoint(x: inset, y: y(0)), CGPoint(x: right, y: y(0)), .separatorColor)
            label(String(format: "%.0f", hi), CGPoint(x: inset, y: top - 3), numeric: true)
            if lo < 0 { label(String(format: "%.0f", lo), CGPoint(x: inset, y: top + height - 12), numeric: true) }
            let path = NSBezierPath()
            path.lineWidth = 1.5
            var last: Double?
            for sample in visible {
                guard let value = sample.values[i], value.isFinite else { last = nil; continue }
                let p = CGPoint(x: x(sample.time), y: y(value))
                if let last, sample.time - last < 0.35 { path.line(to: p) }
                else { path.move(to: p) }
                last = sample.time
            }
            channel.color.setStroke()
            path.stroke()
        }
        for pair in zip(visible, visible.dropFirst()) where pair.1.time - pair.0.time < 0.35 {
            if pair.0.engaged {
                line(CGPoint(x: x(pair.0.time), y: bounds.height - 37),
                     CGPoint(x: x(pair.1.time), y: bounds.height - 37), .systemTeal)
            }
            if pair.0.worldFresh == true {
                line(CGPoint(x: x(pair.0.time), y: bounds.height - 31),
                     CGPoint(x: x(pair.1.time), y: bounds.height - 31), .systemBlue)
            }
        }
        label(trackLabel, CGPoint(x: 7, y: bounds.height - 40))
        for event in events where event.time >= start && event.time <= end {
            line(CGPoint(x: x(event.time), y: 10), CGPoint(x: x(event.time), y: bounds.height - 29),
                 event.severity == "Ошибка" ? .systemRed.withAlphaComponent(0.45) : .systemOrange.withAlphaComponent(0.36))
        }
        if let selected {
            line(CGPoint(x: x(selected.time), y: 8), CGPoint(x: x(selected.time), y: bounds.height - 23), .labelColor)
        }
        for mark in 0...3 {
            let seconds = -duration + Double(mark) * duration / 3
            label(String(format: "%+.0f с", seconds), CGPoint(x: x(end+seconds) - 10, y: bounds.height - 18), numeric: true)
        }
    }
}
