import Foundation
import os

let runtimeSignposts = OSSignposter(subsystem: "local.droslither.app", category: "runtime")

struct RuntimeRates: Encodable {
    let captureHz, perceptionHz, neuralBatchHz: Double
    let simulationRealtime: Double?
}

struct RuntimeMeter {
    var perceptionFrames = 0
    var neuralBatches = 0
    var simMs = 0
    private var last: (Double, Int, Int, Int, Int)?
    private(set) var rates: RuntimeRates?

    mutating func sample(now: Double, captured: Int, running: Bool) {
        let current = (now, captured, perceptionFrames, neuralBatches, simMs)
        guard let last else { self.last = current; return }
        let elapsed = now - last.0
        guard elapsed >= 0.75 else { return }
        rates = RuntimeRates(captureHz: Double(captured - last.1) / elapsed,
                             perceptionHz: Double(perceptionFrames - last.2) / elapsed,
                             neuralBatchHz: Double(neuralBatches - last.3) / elapsed,
                             simulationRealtime: running ? Double(simMs - last.4) / (elapsed * 1000) : nil)
        self.last = current
    }

    mutating func restart(now: Double, captured: Int) {
        last = (now, captured, perceptionFrames, neuralBatches, simMs)
        rates = nil
    }
}

// Frame capture, perception, and the neural clock each own their mutable state.
// Only immutable snapshots cross queue boundaries.
struct ObservedFrame {
    let frame: CapturedFrame
    let scene: VisionReading
    let generation: UUID
}

struct NeuralOutput {
    let observation: ObservedFrame
    let reading: BrainReading
    let started, finished: Double
    let totalBatches, totalSimMs: Int
}

struct SimulationClock {
    static let stimulusLifetime = 0.115
    private var cursor: Double?

    mutating func reset() { cursor = nil }

    mutating func next(now: Double, frameTime: Double) -> Int32? {
        guard now >= frameTime, now - frameTime < Self.stimulusLifetime else { reset(); return nil }
        let previous = max(cursor ?? (now - 0.021), now - 0.050)
        cursor = previous
        let due = Int((now - previous) * 1000)
        guard due >= 20 else { return nil }
        let steps = min(42, due)
        cursor = previous + Double(steps) * 0.001
        return Int32(steps)
    }
}

final class NeuralRunner: @unchecked Sendable {
    private struct Input {
        let observation: ObservedFrame?
        let showBrain: Bool
    }

    var incidents: IncidentBuffer?
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var input = Input(observation: nil, showBrain: false)
    private var pending: NeuralOutput?
    private var deliveryScheduled = false
    private var timer: DispatchSourceTimer?
    private var generation: UUID?
    private var clock = SimulationClock()
    private var lastGlow = 0.0
    private var batches = 0
    private var simMs = 0
    private var stimulated = false
    var onFailure: (@MainActor (UUID) -> Void)?

    init(queue: DispatchQueue) { self.queue = queue }

    func publish(_ observation: ObservedFrame?, render: Bool) {
        lock.withLock { input = Input(observation: observation, showBrain: render) }
    }

    func start(_ brain: Brain, generation: UUID, receive: @escaping @MainActor (NeuralOutput) -> Void) {
        queue.async {
            self.timer?.cancel()
            self.generation = generation
            self.clock.reset()
            self.lastGlow = 0
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(4), leeway: .milliseconds(1))
            timer.setEventHandler { [weak self] in
                self?.pulse(brain, generation: generation, receive: receive)
            }
            self.timer = timer
            timer.resume()
        }
    }

    func stop(_ brain: Brain) {
        publish(nil, render: false)
        queue.async {
            self.timer?.cancel()
            self.timer = nil
            self.generation = nil
            self.clock.reset()
            self.stimulated = false
            self.incidents?.append(IncidentEvent(time:monotonic(),kind:"pause"))
            brain.pause()
        }
    }

    private func pulse(_ brain: Brain, generation: UUID, receive: @escaping @MainActor (NeuralOutput) -> Void) {
        guard self.generation == generation else { return }
        let snapshot = lock.withLock { input }
        let now = monotonic()
        guard let observation = snapshot.observation, observation.generation == generation,
              observation.scene.head != nil, observation.scene.forward != nil,
              now - observation.scene.inputTime < SimulationClock.stimulusLifetime,
              now - observation.frame.time < SimulationClock.stimulusLifetime else {
            clock.reset()
            if stimulated {
                incidents?.append(IncidentEvent(time:now,kind:"pause",message:"stale or missing observation"))
                brain.pause(); stimulated = false
            }
            return
        }
        guard let steps = clock.next(now: now, frameTime: observation.frame.time) else { return }
        let render = snapshot.showBrain && now - lastGlow >= 1.0 / 16
        if render { lastGlow = now }
        guard let reading = brain.step(observation.scene.drive, render: render, fixedSteps: steps) else {
            timer?.cancel()
            timer = nil
            brain.pause()
            DispatchQueue.main.async { [weak self] in self?.onFailure?(generation) }
            return
        }
        stimulated = true
        batches += 1
        simMs += reading.simulatedMilliseconds
        let output = NeuralOutput(observation: observation, reading: reading, started: now, finished: monotonic(),
                                  totalBatches: batches, totalSimMs: simMs)
        incidents?.batch(output)
        let needsDelivery = lock.withLock {
            pending = output
            if deliveryScheduled { return false }
            deliveryScheduled = true
            return true
        }
        if needsDelivery {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let newest = self.lock.withLock {
                    let newest = self.pending
                    self.pending = nil
                    self.deliveryScheduled = false
                    return newest
                }
                if let newest { receive(newest) }
            }
        }
    }
}
