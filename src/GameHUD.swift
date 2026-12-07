import AppKit
import Vision
import ImageIO
import CoreText

enum GameScreen: String, Encodable {
    case unknown = "Неизвестно"
    case active = "В игре"
    case menu = "Меню"
    case ended = "Игра окончена"
    case tracking = "Потеря трекинга"
    case interrupted = "Ручной перехват"
}

struct HUDReading: Equatable {
    let screen: GameScreen
    var length: Int?
    var rank: Int?
}

struct ScoreSample: Encodable {
    let time: Double
    let screen: GameScreen
    let length, gain, finalLength, rank, best: Int?
    let durationSeconds: Double?
}

struct ScoreTracker {
    private(set) var screen = GameScreen.unknown
    private var current: Int?
    private var initial: Int?
    private var final: Int?
    private var rank: Int?
    private var candidate: HUDReading?
    private var start: Double?
    private var end: Double?
    private(set) var lastRead: Double = 0
    var best: Int?

    mutating func clear() { self = ScoreTracker(best: best) }

    mutating func ingest(_ reading: HUDReading, at now: Double) -> Bool {
        if reading.screen == .unknown {
            candidate = nil
            if now - lastRead > 2, screen == .active { screen = .unknown }
            return false
        }
        if reading.screen == .menu && screen == .ended { return false }
        let needsAgreement = screen != reading.screen || (reading.length.map {
            guard let current else { return true }
            return abs($0 - current) > max(120, current / 3)
        } ?? false)
        let agrees = candidate.map { previous in
            previous.screen == reading.screen && (reading.length.map { length in
                previous.length.map { abs($0 - length) <= max(25, length / 9) } ?? false
            } ?? true)
        } ?? false
        candidate = reading
        guard !needsAgreement || agrees else { return false }
        let changed = screen != reading.screen
        if reading.screen == .active {
            if end != nil {
                initial = nil; current = nil; final = nil; rank = nil; start = nil; end = nil
            }
            start = start ?? now
            current = reading.length
            initial = initial ?? current
            rank = reading.rank
        } else if reading.screen == .ended {
            final = reading.length
            end = end ?? now
    } else if reading.screen == .menu, start != nil {
        end = end ?? now
        }
        if let value = reading.length, reading.screen == .active || reading.screen == .ended {
            best = max(best ?? value, value)
        }
        screen = reading.screen
        lastRead = now
        return changed
    }

    func snapshot(at now: Double, screen state: GameScreen, fallbackStart: Double? = nil) -> ScoreSample {
        let fresh = now - lastRead < 2.2
        let length = state == .ended ? final : fresh && state != .menu ? current : nil
        let gain = length.flatMap { length in initial.map { length - $0 } }
        return ScoreSample(time: lastRead, screen: state,
            length: length, gain: gain, finalLength: final, rank: fresh && state == .active ? rank : nil,
            best: best, durationSeconds: (start ?? fallbackStart).map { max(0, (end ?? now) - $0) })
    }
}

enum HUDRecognition {
    static let scoreRegion = CGRect(x: 0, y: 0.87, width: 0.28, height: 0.13)
    static let menuRegion = CGRect(x: 0.28, y: 0.15, width: 0.44, height: 0.54)
    private static let length = try! NSRegularExpression(pattern: #"your\s+length\s*[:\-]?\s*(\d{1,6})\b"#, options: .caseInsensitive)
    private static let final = try! NSRegularExpression(pattern: #"your\s+final\s+length\s*(?:was|is|[:\-])?\s*(\d{1,6})\b"#, options: .caseInsensitive)
    private static let rank = try! NSRegularExpression(pattern: #"your\s+rank\s*[:\-]?\s*(\d{1,5})\s+(?:of|/)\s*(\d{1,5})\b"#, options: .caseInsensitive)

    static func readText(_ image: CGImage?) -> String {
        guard let image else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.024
        do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { return "" }
        return (request.results ?? []).compactMap { row in
            guard let result = row.topCandidates(1).first, result.confidence >= 0.45 else { return nil }
            return result.string
        }.joined(separator: " ")
    }

    static func interpret(score: String, center: String) -> HUDReading {
        func captures(_ regex: NSRegularExpression, _ text: String) -> [Int] {
            guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return [] }
            return (1..<match.numberOfRanges).compactMap { i in
                Range(match.range(at: i), in: text).flatMap { Int(text[$0]) }
            }
        }
        if let n = captures(final, center).first, n > 0 { return HUDReading(screen: .ended, length: n) }
        let menu = center.lowercased()
        if menu.contains("play again") || (menu.contains("nickname") && menu.contains("play")) {
            return HUDReading(screen: .menu)
        }
        if let n = captures(length, score).first, n > 0 {
            let r = captures(rank, score)
            return HUDReading(screen: .active, length: n, rank: r.count == 2 && r[0] > 0 && r[0] <= r[1] ? r[0] : nil)
        }
        return HUDReading(screen: .unknown)
    }

    static func crop(_ image: CGImage, _ fraction: CGRect) -> CGImage? {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        return image.cropping(to: CGRect(x: width * fraction.minX, y: height * fraction.minY,
                                        width: width * fraction.width, height: height * fraction.height).integral)
    }
}

func hudProbe(_ arguments: ArraySlice<String>) throws {
    if let source = arguments.first {
        guard let file = CGImageSourceCreateWithURL(URL(fileURLWithPath: source) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(file, 0, nil) else { throw Failure("Could not open OCR fixture.") }
        let geometry = arguments.dropFirst().compactMap { Int($0) }
        let game = geometry.count == 4 ? image.cropping(to: CGRect(x: geometry[0], y: geometry[1],
            width: geometry[2], height: geometry[3])) : image
        guard let game else { throw Failure("Empty OCR fixture.") }
        let score = HUDRecognition.readText(HUDRecognition.crop(game, HUDRecognition.scoreRegion))
        let center = HUDRecognition.readText(HUDRecognition.crop(game, HUDRecognition.menuRegion))
        let reading = HUDRecognition.interpret(score: score, center: center)
        print("OCR: \(reading.screen.rawValue), length \(String(describing: reading.length)), rank \(String(describing: reading.rank))")
        return
    }
    let live = HUDRecognition.interpret(score: "Your length: 134 Your rank: 8 of 197", center: "")
    let end = HUDRecognition.interpret(score: "Your length: 134", center: "Your final length was 229 Play Again")
    var tracker = ScoreTracker()
    _ = tracker.ingest(live, at: 1); _ = tracker.ingest(live, at: 2)
    _ = tracker.ingest(end, at: 3)
    guard tracker.screen == .active, tracker.ingest(end, at: 4),
          tracker.snapshot(at: 4, screen: .ended).gain == 95, tracker.best == 229,
          HUDRecognition.interpret(score: "", center: "Play Again").length == nil
    else { throw Failure("HUD parsing, final confirmation or best score failed.") }
    print("HUD OK: labelled length/rank, unknown, final confirmation, gain and best.")
    if CommandLine.arguments.contains("--ocr-check") {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let bitmap = CGContext(data: nil, width: 420, height: 80, bitsPerComponent: 8,
            bytesPerRow: 1680, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Failure("Could not create the OCR test image.") }
        bitmap.setFillColor(CGColor(red: 0.07, green: 0.10, blue: 0.15, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: 420, height: 80))
        let font = CTFontCreateWithName("Helvetica" as CFString, 22, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.95, alpha: 1)
        ]
        for (offset, line) in ["Your length: 134", "Your rank: 8 of 197"].enumerated() {
            bitmap.textPosition = CGPoint(x: 11, y: 52 - 27 * offset)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: attributes)), bitmap)
        }
        let read = HUDRecognition.interpret(score: HUDRecognition.readText(bitmap.makeImage()), center: "")
        guard read == live else { throw Failure("Apple Vision did not recognize the rendered length/rank labels.") }
        print("Apple Vision OK: read length 134 and rank 8 from rendered HUD pixels.")
    }
}
