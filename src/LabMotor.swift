import Foundation
import simd

enum LabBody: String, Codable { case snake, walk }
enum LabDecoder: String, Codable { case bearing, velocity, transient }
enum LabBrake: String, Codable { case none, dnp09 }

struct LabAct: Codable {
    let bearing: Vec
    let yawRate: Float?
    let speedFraction: Float
}

// Only receives simulated neural data. No access to geometry, scene names,
// contact distances, rewards, evaluator state or the native mouse.
struct LabMotor {
    private var latched = false
    private var pulse: Float = 0
    private var remaining = 0
    private var speed: Float = 1

    mutating func decode(bearing: Vec, turn: Float, common: Float, body: LabBody,
                         decoder: LabDecoder, brake: LabBrake, limit: Float) -> LabAct {
        var rate: Float?
        switch decoder {
        case .bearing: rate = nil
        case .velocity: rate = turn*limit
        case .transient:
            // A response burst on a measured threshold crossing, with hysteresis.
            if abs(turn) < 0.08 { latched = false }
            if !latched && abs(turn) >= 0.16 {
                pulse = turn.sign == .minus ? -limit : limit
                latched = true
                remaining = 4
            }
            rate = remaining > 0 ? pulse : 0
            remaining = max(0,remaining-1)
        }
        if body == .walk && brake == .dnp09 {
            // Engineered common-mode brake, not a claim that p9 codes speed.
            // One spike in each cell contributes 20 Hz to the filtered mean.
            let requested = max(0, 1-common/20)
            speed += min(0.10,max(-0.25,requested-speed))
        }
        return LabAct(bearing:bearing,yawRate:rate,speedFraction:speed)
    }
}

// The evaluator receives commands only after the production decoder has run.
// These plants never return observations to a controller.
struct LabCounterfactual {
    var noDelay: LabPlant
    var fastTurn: LabPlant
    init(_ c: LabConfig) {
        var altered = c
        altered.delayMs = 0
        noDelay = LabPlant(altered)
        altered = c
        altered.maxTurn *= 2
        fastTurn = LabPlant(altered)
    }
    mutating func replay(_ act: LabAct) {
        if !noDelay.done { noDelay.advance(act) }
        if !fastTurn.done { fastTurn.advance(act) }
    }
}

struct CollisionReport: Encodable {
    let contact: String
    let replayHorizonMs: Int
    let zeroDelayHit, doubleTurnLimitHit: Bool
    let recent: [LabTrace]
}
