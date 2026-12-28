import Foundation

// Repeatable simulated step responses at the LC10a/LPLC2 interface.
// The probe owns its model and never opens a capture stream or mouse helper.
func responseProbe() throws {
    let brain = try Brain(Bundle.main.resourceURL!, settings: Settings.load())
    // Exercise release across both a zero-drive batch and a paused clock.
    let pulse = Drive(food: SIMD2(90 / brain.settings.foodHz, 0))
    for pause in [false, true] {
        brain.reset()
        _ = brain.step(pulse, render: false, fixedSteps: 10)
        if pause { brain.pause() } else { _ = brain.step(Drive(), render: false, fixedSteps: 5) }
        guard let r = brain.step(pulse, render: false, fixedSteps: 2), r.sensoryRates[0].x == 0 else {
            throw Failure("Residual Metal stimulus phase.")
        }
    }
    var reference: [Float] = []
    for weak: Float in [0, 0.001, 5] {
        brain.reset()
        let drive = Drive(food: SIMD2(repeating: weak / brain.settings.foodHz),
            threat: SIMD2(weak, 60) / brain.settings.threatHz, flow: SIMD2(repeating: weak / brain.settings.flowHz))
        let trace = (0..<20).compactMap { _ in brain.step(drive, render: false, fixedSteps: 20)?.angle }
        if weak == 0 { reference = trace }
        guard trace.count == 20, trace == reference, trace.last! < -0.16 else {
            throw Failure("Weak background suppressed the right threat response.")
        }
    }
    print("Metal phase and mixed stimulus OK, yaw at 400 ms", reference.last!)
    let scenarios: [(String, Drive)] = [
        ("food symmetric", Drive(food: SIMD2(0.30, 0.30))),
        ("food symmetric limited", Drive(food: SIMD2(0.14, 0.14))),
        ("food left", Drive(food: SIMD2(0.72, 0.10))),
        ("food right", Drive(food: SIMD2(0.10, 0.72))),
        ("threat frontal", Drive(threat: SIMD2(0.65, 0.65))),
        ("threat left", Drive(threat: SIMD2(0.48, 0.06))),
        ("threat right", Drive(threat: SIMD2(0.06, 0.48))),
        ("approach right", Drive(threat: SIMD2(0.05, 0.85))),
        ("food left + threat right", Drive(food: SIMD2(0.72, 0.10), threat: SIMD2(0.10, 0.55)))
    ]
    print("Response probe · \(brain.backend) · normalized step inputs · times in simulated ms")
    var sawThreatBoost = false
    for (name, drive) in scenarios {
        brain.reset()
        for _ in 0..<4 { _ = brain.step(Drive(), render: false, fixedSteps: 20) }
        var onsetTurn: Int?, onsetBoost: Int?, onsetEscape: Int?
        var turnSide = ""
        var maxTurn: Float = 0, peakEscape: Float = 0
        var samples: [String] = []
        for step in 1...27 {
            guard let reading = brain.step(drive, render: false, fixedSteps: 20) else { throw Failure("Missing neural output.") }
            let ms = step * 20
            if onsetTurn == nil, abs(reading.angle) >= 0.16 {
                onsetTurn = ms
                turnSide = reading.angle < 0 ? " L" : " R"
            }
            if onsetBoost == nil, reading.boost { onsetBoost = ms }
            if onsetEscape == nil, reading.escapeRate.max() >= 8 { onsetEscape = ms }
            if abs(reading.angle) > abs(maxTurn) { maxTurn = reading.angle }
            peakEscape = max(peakEscape, reading.escapeRate.max())
            if [5, 13, 27].contains(step) {
                let s = reading.sensoryRates
                samples.append(String(format: "%dms LC %.1f/%.1f LPLC %.1f/%.1f DNa %.1f/%.1f DNp %.1f/%.1f yaw %+.2f",
                    ms, s[0].x,s[0].y,s[1].x,s[1].y,reading.turnRate.x,reading.turnRate.y,reading.escapeRate.x,reading.escapeRate.y,reading.angle))
            }
        }
        let first = onsetTurn.map(String.init).map { $0 + turnSide } ?? "—"
        let escape = onsetEscape.map(String.init) ?? "—"
        let boost = onsetBoost.map(String.init) ?? "—"
        print(String(format: "%@|turn %@ escape %@ boost %@ peak yaw %+.2f DNp %.1f|%@",
                     name,first,escape,boost,maxTurn,peakEscape,samples.joined(separator: "; ")))
        if drive.threat == .zero, onsetBoost != nil { throw Failure("Food-only drive triggered boost.") }
        if let boostAt = onsetBoost {
            sawThreatBoost = true
            guard let turnAt = onsetTurn, turnAt <= boostAt else { throw Failure("Boost preceded a substantial turn.") }
        }
    }
    guard sawThreatBoost else { throw Failure("No boost from a coordinated simulated escape.") }
}
