import AppKit
import ScreenCaptureKit
import CoreMedia
import CoreVideo

// A retained capture buffer is read-only after delivery.
struct CapturedFrame: @unchecked Sendable {
    let pixels: CVPixelBuffer
    let time: Double
    var id: Int = 0

    func previewImage() -> CGImage? {
        guard CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddress(pixels) else { return nil }
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let bytes = Data(bytes: address, count: stride * height)
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: stride, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

final class Capture: NSObject, SCStreamOutput, SCStreamDelegate {
    private let lock = NSLock()
    private var latest: CapturedFrame?
    private var count = 0
    private var stream: SCStream?
    private let delivery = DispatchQueue(label: "local.droslither.capture", qos: .userInteractive)
    private var generation = 0
    private var hudSource: (SCContentFilter, CGRect)?
    var onError: ((String) -> Void)?

    @MainActor
    func start(_ target: Target) async throws {
        stop()
        let requested = generation
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard generation == requested else { throw CancellationError() }
        guard let window = content.windows.first(where: { $0.windowID == target.id }),
              let display = content.displays.first(where: { $0.displayID == target.display })
        else { throw Failure("Окно или монитор больше недоступны.") }
        let filter = SCContentFilter(display: display, including: [window])
        let config = SCStreamConfiguration()
        config.sourceRect = target.crop.offsetBy(dx: -target.displayBounds.minX, dy: -target.displayBounds.minY)
        hudSource = (filter, config.sourceRect)
        // Keep the calibrated aspect ratio and never upscale beyond the display's source pixels.
        let pointScale = CGFloat(filter.pointPixelScale)
        let outputScale = min(pointScale, 800 / target.crop.width, 660 / target.crop.height)
        config.width = max(4, Int((target.crop.width * outputScale).rounded(.down)) / 2 * 2)
        config.height = max(4, Int((target.crop.height * outputScale).rounded(.down)) / 2 * 2)
        config.destinationRect = CGRect(x: 0, y: 0, width: config.width, height: config.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.queueDepth = 3
        config.showsCursor = false
        config.capturesAudio = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        let capture = SCStream(filter: filter, configuration: config, delegate: self)
        try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: delivery)
        lock.withLock { stream = capture }
        do {
            try await capture.startCapture()
            if generation != requested {
                try? await capture.stopCapture()
                throw CancellationError()
            }
        } catch {
            if generation == requested { stop() }
            throw error
        }
    }

    @MainActor
    func stop() {
        generation += 1
        hudSource = nil
        let old = lock.withLock {
            let current = stream
            stream = nil
            latest = nil
            return current
        }
        if let old { Task { try? await old.stopCapture() } }
    }

    func frame() -> CapturedFrame? { lock.withLock { latest } }
    func receivedCount() -> Int { lock.withLock { count } }

    @MainActor
    func hudImages(center: Bool, scoreRegion: CGRect) async -> (CGImage?, CGImage?) {
        guard let (filter, source) = hudSource else { return (nil, nil) }
        let current = generation
        func image(_ fraction: CGRect) async -> CGImage? {
            guard current == generation else { return nil }
            let config = SCStreamConfiguration()
            config.sourceRect = CGRect(x: source.minX + source.width * fraction.minX,
                y: source.minY + source.height * fraction.minY,
                width: source.width * fraction.width, height: source.height * fraction.height)
            let scale = CGFloat(filter.pointPixelScale)
            config.width = max(4, Int((config.sourceRect.width * scale).rounded()))
            config.height = max(4, Int((config.sourceRect.height * scale).rounded()))
            config.showsCursor = false
            return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }
        let score = await image(scoreRegion)
        let menu = center ? await image(HUDRecognition.menuRegion) : nil
        guard current == generation else { return (nil, nil) }
        return (score, menu)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of outputType: SCStreamOutputType) {
        guard outputType == .screen, let pixels = sampleBuffer.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                  as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              SCFrameStatus(rawValue: raw) == .complete else { return }
        let now = monotonic()
        let timestamp = sampleBuffer.presentationTimeStamp.seconds
        guard timestamp.isFinite, timestamp <= now + 0.025, now - timestamp < 0.25 else { return }
        lock.withLock {
            if self.stream === stream {
                count += 1
                latest = CapturedFrame(pixels: pixels, time: min(timestamp, now), id: count)
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let current = lock.withLock { () -> Bool in
            guard self.stream === stream else { return false }
            latest = nil
            return true
        }
        if current { DispatchQueue.main.async { [weak self] in guard let self, self.lock.withLock({ self.stream === stream }) else { return }
            self.onError?(error.localizedDescription) } }
    }
}
