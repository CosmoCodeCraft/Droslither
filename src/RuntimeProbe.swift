import AppKit

// Same captured pixels, 30 Hz arrival and 60 Hz polling for both loops.
// Measures output ready on the main thread. No browser or cursor is controlled.
@MainActor
func runtimeProbe(_ arguments: ArraySlice<String>) throws {
    _ = NSApplication.shared
    let (pixels, sample, _) = try readVisionFixture(arguments)
    let fixture = CapturedFrame(pixels: pixels, time: 0)
    let visionQueue = DispatchQueue(label: "probe.vision", qos: .userInteractive)
    let modelQueue = DispatchQueue(label: "probe.model", qos: .userInitiated)
    let settings = try Settings.load()
    let brain = try Brain(Bundle.main.resourceURL!, settings: settings)
    let view = BrainView()
    view.frame = CGRect(x: 0, y: 0, width: 570, height: 490)
    view.layout()
    view.configure(brain.cloud)
    print("Runtime replay · \(brain.backend) · 30 Hz input · no mouse")

    for split in [false, true] {
        for visuals in [false, true] {
            modelQueue.sync { brain.reset() }
            let vision = Vision(radius: settings.headSearchRadius)
            vision.calibrate(image: pixels, at: sample)
            let runner = NeuralRunner(queue: modelQueue)
            let generation = UUID()
            let start = monotonic()
            let warm = start + 0.35
            let end = warm + 1.65
            var previousID = 0, lastOutputID = 0
            var busy = false
            var accepting = true
            var lastRender = start, lastPreview = start
            var simMs = 0, perceived = 0, batches = 0
            var visionMs: [Double] = [], metalMs: [Double] = [], eligibleAges: [Double] = []
            func observe(_ observation: ObservedFrame, _ reading: BrainReading, at completed: Double) {
                guard accepting else { return }
                let frame = observation.frame
                if completed >= warm, completed <= end {
                    simMs += reading.simulatedMilliseconds
                    batches += 1
                    metalMs.append(reading.metalMilliseconds)
                    if frame.id != lastOutputID { eligibleAges.append((completed - frame.time) * 1000) }
                }
                lastOutputID = frame.id
                if !reading.glow.isEmpty { view.update(reading.glow, elapsed: 1 / 16) }
            }
            if split {
                runner.start(brain, generation: generation) { output in
                    observe(output.observation, output.reading, at: monotonic())
                }
            }
            let poll = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { _ in
                MainActor.assumeIsolated {
                    let now = monotonic()
                    guard !busy, now <= end else { return }
                    let id = 1 + Int((now - start) * 30)
                    guard id > previousID else { return }
                    previousID = id
                    let frame = CapturedFrame(pixels: fixture.pixels, time: start + Double(id - 1) / 30, id: id)
                    let render = visuals && now - lastRender >= 1 / 16
                    let preview = visuals && now - lastPreview >= 1 / 15
                    if render { lastRender = now }
                    if preview { lastPreview = now }
                    busy = true
                    (split ? visionQueue : modelQueue).async {
                        let t0 = monotonic()
                        let scene = vision.analyze(frame.pixels, time: frame.time)
                        let t1 = monotonic()
                        let reading = !split && scene?.head != nil
                            ? scene.flatMap { brain.step($0.drive, render: render) } : nil
                        DispatchQueue.main.async {
                            busy = false
                            guard accepting, let scene else { return }
                            if t1 >= warm, t1 <= end { perceived += 1; visionMs.append((t1 - t0) * 1000) }
                            let observation = ObservedFrame(frame: frame, scene: scene, generation: generation)
                            if split { runner.publish(observation, render: visuals) }
                            else if let reading { observe(observation, reading, at: monotonic()) }
                            if preview { visionQueue.async { _ = frame.previewImage() } }
                        }
                    }
                }
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: max(0, end - monotonic())))
            accepting = false
            poll.invalidate()
            if split { runner.stop(brain) }
            visionQueue.sync {}
            modelQueue.sync {}
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.015))
            guard !eligibleAges.isEmpty else { throw Failure("Replay could not resolve the player head.") }
            func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
            print(String(format: "%@ displays=%@  model %.3fx  vision %.1f Hz / %.2f ms  batches %.1f Hz / %.2f ms GPU  first output age %.1f ms",
                split ? "split " : "serial", visuals ? "on " : "off", Double(simMs) / 1650,
                Double(perceived) / 1.65, median(visionMs), Double(batches) / 1.65,
                median(metalMs), median(eligibleAges)))
        }
    }
    var clock = SimulationClock()
    guard let initial = clock.next(now: 10, frameTime: 10), (20...22).contains(initial),
          clock.next(now: 10.2, frameTime: 10) == nil,
          let fresh = clock.next(now: 10.205, frameTime: 10.2), (20...22).contains(fresh)
    else { throw Failure("Simulation clock failed bounded restart after stale input.") }
}
