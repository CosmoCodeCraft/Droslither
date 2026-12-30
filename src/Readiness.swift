import AppKit
import CoreVideo

// A live authorization survives only while the helper holds the original
// generation. No click retry, even if acknowledgement is lost.
struct RoundContinuation {
    let token: UUID
    let proof: UInt32
    let endedPlayer: Int
    let deadline: Double
    var sent = false
    var acknowledged = false
    var missingSince: Double?
    mutating func clearButtonEvidence() { previous = nil }
    private var previous: (CGPoint, Int)?
    init(token: UUID, proof: UInt32, endedPlayer: Int, now: Double) {
        self.token = token
        self.proof = proof
        self.endedPlayer = endedPlayer
        deadline = now + 9
    }

    static func confirmsDeath(proof: UInt32?, expectedProof: UInt32?, endedPlayer: Int?, expectedPlayer: Int?) -> Bool {
        guard let expectedProof, let expectedPlayer else { return false }
        return proof == expectedProof && endedPlayer == expectedPlayer
    }

    func acceptsNewPlayer(_ world: SafariSnapshot) -> Bool {
        sent && acknowledged && world.valid && world.proof == proof && world.player != endedPlayer
    }

    mutating func confirm(_ rect: [Float]?, frame: CapturedFrame, target: Target,
                          now: Double, sentAt: Double) -> CGPoint? {
        guard !sent, now < deadline, now >= sentAt, now - sentAt < 0.105,
              now - frame.time < 0.10, abs(frame.time - sentAt) < 0.08,
              let r = rect, r.count == 4, r.allSatisfy({ $0.isFinite }),
              (0.31...0.69).contains(r[0]), (0.32...0.85).contains(r[1]),
              (0.03...0.6).contains(r[2]), (0.02...0.3).contains(r[3]) else {
            previous = nil
            return nil
        }
        let p = CGPoint(x: target.crop.minX + CGFloat(r[0])*target.crop.width,
                        y: target.crop.minY + CGFloat(r[1])*target.crop.height)
        let pixels = frame.pixels
        let w = CVPixelBufferGetWidth(pixels), h = CVPixelBufferGetHeight(pixels)
        guard target.permits(p), w >= 160, h >= 120,
              Float(w)*r[2] >= 18, Float(h)*r[3] >= 16,
              CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels) else { return nil }
        let raster = Raster(width: w, height: h, stride: CVPixelBufferGetBytesPerRow(pixels),
                            bytes: base.assumingMemoryBound(to: UInt8.self))
        guard raster.hasViewportProof(proof, extra: SIMD2(r[0],r[1])) else { previous = nil; return nil }
        defer { previous = (p,frame.id) }
        guard let previous, previous.0 == p, previous.1 != frame.id else { return nil }
        sent = true
        return p
    }
}

final class ReadinessStrip: NSView {
    enum State { case good, wait, blocked, off }
    private let names = ["Safari", "Захват", "Область", "Игрок", "Окно", "Модель", "Мышь", "Управление"]
    private var fields = [NSTextField]()
    override init(frame: NSRect) {
        super.init(frame: frame)
        for name in names {
            let field = NSTextField(labelWithString: name)
            field.lineBreakMode = .byTruncatingTail
            field.font = .systemFont(ofSize: 11, weight: .medium)
            fields.append(field)
            addSubview(field)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ values: [(String,State)]) {
        for (i, pair) in values.prefix(fields.count).enumerated() {
            let field = fields[i]
            let (message, state) = pair
            let symbol: String
            switch state {
            case .good: field.textColor = .systemGreen; symbol = "✓"
            case .wait: field.textColor = .systemOrange; symbol = "…"
            case .blocked: field.textColor = .systemRed; symbol = "!"
            case .off: field.textColor = .secondaryLabelColor; symbol = "–"
            }
            let value = symbol + " " + names[i] + " · " + message
            if value != field.stringValue { field.stringValue = value }
            field.toolTip = value
        }
        needsLayout = true
    }
    override func layout() {
        super.layout()
        let columns = bounds.width >= 1200 ? 8 : 4
        let width = floor(bounds.width / CGFloat(columns))
        for (i,field) in fields.enumerated() {
            field.frame = CGRect(x: CGFloat(i % columns)*width, y: columns == 8 ? 12 : i < 4 ? 24 : 2,
                                 width: width-2, height: 18)
        }
    }
}

struct ObservationRecovery {
    static let timeout = 0.8
    let began: Double
    let target: Target
    let proof: UInt32
    let player: Int
    let viewport: [Float]

    func permits(now: Double, target: Target, world: TimedWorld, frameTime: Double,
                 sequence: Int?, sourceTime: Double?, stableFrames: Int) -> Bool {
        guard let sourceTime else { return false }
        let value = world.value
        guard value.camera.count == 6 else { return false }
        return now < began + Self.timeout && self.target == target &&
            value.proof == proof && value.player == player &&
            Array(value.camera[3...4]) == viewport &&
            frameTime > began && sourceTime > began && sourceTime <= world.time &&
            sequence.map { $0 <= value.seq } == true && stableFrames >= 3 &&
            (0..<0.1).contains(now - frameTime) && (0..<0.105).contains(now - sourceTime)
    }
}
