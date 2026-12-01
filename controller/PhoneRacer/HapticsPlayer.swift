import CoreHaptics
import Foundation

struct HapticFrame {
    var seq: UInt32 = 0
    var load: Float = 0
    var understeer: Float = 0
    var frontSlip: Float = 0
    var rearSlip: Float = 0
    var wheelspin: Float = 0
    var lock: Float = 0
    var curb: Float = 0
    var curbHz: Float = 0
    var grass: Float = 0
    var road: Float = 0
    var rpm: Float = 0
    var engine: Float = 0
    var bumpCount: UInt32 = 0
    var bump: Float = 0
    var landingCount: UInt32 = 0
    var landing: Float = 0
    var shiftCount: UInt32 = 0
    var flags: UInt32 = 0
    var master: Float = 1
    var curbHits: UInt32 = 0
    var offtrackCount: UInt32 = 0
    var rejoinCount: UInt32 = 0

    var limiter: Bool { flags & 1 != 0 }
    var abs: Bool { flags & 2 != 0 }
    var shiftUp: Bool { flags & 16 != 0 }

    init() {}

    init?(payload: Data) {
        guard payload.count >= 80 else { return nil }
        func f(_ o: Int) -> Float {
            payload.withUnsafeBytes { Float(bitPattern: UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: o, as: UInt32.self))) }
        }
        func u(_ o: Int) -> UInt32 {
            payload.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: o, as: UInt32.self)) }
        }
        seq = u(0)
        load = f(4)
        understeer = f(8)
        frontSlip = f(12)
        rearSlip = f(16)
        wheelspin = f(20)
        lock = f(24)
        curb = f(28)
        curbHz = f(32)
        grass = f(36)
        road = f(40)
        rpm = f(44)
        engine = f(48)
        bumpCount = u(52)
        bump = f(56)
        landingCount = u(60)
        landing = f(64)
        shiftCount = u(68)
        flags = u(72)
        master = f(76)
        if payload.count >= 92 {
            curbHits = u(80)
            offtrackCount = u(84)
            rejoinCount = u(88)
        }
    }
}

final class HapticsPlayer: @unchecked Sendable {
    static let tickHz = 120.0
    static let continuousDuration = 30.0

    private let queue = DispatchQueue(label: "haptics", qos: .userInteractive)
    private var engine: CHHapticEngine?
    private var body: CHHapticAdvancedPatternPlayer?
    private var texture: CHHapticAdvancedPatternPlayer?
    private var timer: DispatchSourceTimer?
    private var frame = HapticFrame()
    private var previous: HapticFrame?
    private var lastFrameAt = DispatchTime(uptimeNanoseconds: 0)
    private var curbPhase = 0.0
    private var chatterPhase = 0.0
    private var limiterPhase = 0.0
    private var slipSlow: Float = 0
    private var slipBroken = false
    private var grassTimer = 0.0
    private var nextGrass = 0.1
    private var running = false
    private var engineReady = false
    private var lastAttempt = DispatchTime(uptimeNanoseconds: 0)
    private var state = "starting"
    private var framesInWindow = 0
    private var windowStart = DispatchTime.now()
    private var frameRate = 0
    private(set) var supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    func start() {
        queue.async { [self] in
            guard !running else { return }
            running = true
            if !supported {
                state = "not supported"
                return
            }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: 1.0 / Self.tickHz, leeway: .milliseconds(1))
            t.setEventHandler { [weak self] in self?.tick() }
            t.resume()
            timer = t
        }
    }

    func status() -> String {
        queue.sync {
            let now = DispatchTime.now()
            let window = Double(now.uptimeNanoseconds &- windowStart.uptimeNanoseconds) / 1e9
            if window >= 1 {
                frameRate = Int(Double(framesInWindow) / window)
                framesInWindow = 0
                windowStart = now
            }
            return "\(state) · \(frameRate) Hz from Mac"
        }
    }

    func tap() {
        queue.async { [self] in
            guard engineReady else { return }
            transient(0.45, 0.8)
        }
    }

    func lockClick() {
        queue.async { [self] in
            guard engineReady else { return }
            transient(0.85, 0.9)
            transient(0.55, 0.6, delay: 0.07)
        }
    }

    func receive(payload: Data) {
        guard let next = HapticFrame(payload: payload) else { return }
        queue.async { [self] in
            let age = Double(DispatchTime.now().uptimeNanoseconds &- lastFrameAt.uptimeNanoseconds) / 1e9
            if next.seq < frame.seq && frame.seq - next.seq < 1000 && age < 0.5 { return }
            if next.seq < frame.seq { previous = nil }
            frame = next
            lastFrameAt = .now()
            framesInWindow += 1
        }
    }

    private func ensureEngine() {
        if engineReady { return }
        let now = DispatchTime.now()
        if now.uptimeNanoseconds &- lastAttempt.uptimeNanoseconds < 1_000_000_000 { return }
        lastAttempt = now
        do {
            if engine == nil {
                let e = try CHHapticEngine()
                e.playsHapticsOnly = true
                e.isAutoShutdownEnabled = false
                e.resetHandler = { [weak self] in
                    self?.queue.async {
                        self?.engineReady = false
                        self?.state = "restarting"
                    }
                }
                e.stoppedHandler = { [weak self] reason in
                    self?.queue.async {
                        self?.engineReady = false
                        self?.state = "stopped (\(reason.rawValue))"
                    }
                }
                engine = e
            }
            try engine?.start()
            makeContinuousPlayers()
            engineReady = body != nil && texture != nil
            state = engineReady ? "on" : "player error"
        } catch {
            state = "error: \(error.localizedDescription)"
        }
    }

    private func makeContinuousPlayers() {
        body = makeContinuous(sharpness: 0.15)
        texture = makeContinuous(sharpness: 0.5)
    }

    private func makeContinuous(sharpness: Float) -> CHHapticAdvancedPatternPlayer? {
        guard let engine else { return nil }
        let event = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: 0,
            duration: Self.continuousDuration
        )
        guard let pattern = try? CHHapticPattern(events: [event], parameters: []),
              let player = try? engine.makeAdvancedPlayer(with: pattern) else { return nil }
        player.loopEnabled = true
        try? player.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: 0, relativeTime: 0)], atTime: CHHapticTimeImmediate)
        try? player.start(atTime: CHHapticTimeImmediate)
        return player
    }

    private func set(_ player: CHHapticAdvancedPatternPlayer?, intensity: Float, sharpnessOffset: Float) {
        try? player?.sendParameters([
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: max(0, min(1, intensity)), relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: max(-1, min(1, sharpnessOffset)), relativeTime: 0),
        ], atTime: CHHapticTimeImmediate)
    }

    private func transient(_ intensity: Float, _ sharpness: Float, delay: Double = 0) {
        guard let engine, intensity > 0.02 else { return }
        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: max(0, min(1, intensity))),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: max(0, min(1, sharpness))),
            ],
            relativeTime: delay
        )
        guard let pattern = try? CHHapticPattern(events: [event], parameters: []),
              let player = try? engine.makePlayer(with: pattern) else { return }
        try? player.start(atTime: CHHapticTimeImmediate)
    }

    private func thud(_ intensity: Float, duration: Double) {
        guard let engine, intensity > 0.02 else { return }
        let events = [
            CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: min(1, intensity)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.35),
            ], relativeTime: 0),
            CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: min(1, intensity * 0.7)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.1),
            ], relativeTime: 0, duration: duration),
        ]
        let curve = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 1),
            .init(relativeTime: duration, value: 0),
        ], relativeTime: 0)
        guard let pattern = try? CHHapticPattern(events: events, parameterCurves: [curve]),
              let player = try? engine.makePlayer(with: pattern) else { return }
        try? player.start(atTime: CHHapticTimeImmediate)
    }

    private func tick() {
        ensureEngine()
        guard engineReady else { return }
        let dt = 1.0 / Self.tickHz
        let age = Double(DispatchTime.now().uptimeNanoseconds &- lastFrameAt.uptimeNanoseconds) / 1e9
        let fade: Float = age < 0.25 ? 1 : max(0, 1 - Float(age - 0.25) / 0.25)
        let f = frame
        let m = f.master

        let loadHum = min(0.22, f.load * 0.3) * (1 - 0.7 * min(1, f.understeer))
        let engineHum = f.engine * 0.15 * (0.3 + 0.7 * f.rpm)
        set(body, intensity: (loadHum + engineHum) * fade, sharpnessOffset: -0.1)

        let slip = max(f.rearSlip, f.wheelspin, f.frontSlip * 0.7)
        if slip > slipSlow {
            slipSlow += (slip - slipSlow) * Float(dt / 0.5)
        } else {
            slipSlow = slip
        }
        let onset = max(0, slip - slipSlow)
        let rearShare = max(f.rearSlip, f.wheelspin) >= f.frontSlip * 0.7
        set(texture, intensity: (0.1 * slip + 0.85 * onset) * fade, sharpnessOffset: rearShare ? -0.05 : -0.2)

        guard fade > 0 else {
            previous = f
            return
        }

        if !slipBroken && slip > 0.25 {
            slipBroken = true
            transient(0.55 * m, 0.55)
            transient(0.4 * m, 0.45, delay: 0.045)
        } else if slipBroken && slip < 0.1 {
            slipBroken = false
            transient(0.3 * m, 0.3)
        }

        if f.curb > 0.02 {
            let rate = Double(min(max(f.curbHz / 4, 5), 16))
            curbPhase += rate * dt
            if curbPhase >= 1 {
                curbPhase -= floor(curbPhase)
                transient(0.6 + 0.4 * min(1, f.curb * 2), 0.9)
            }
        } else {
            curbPhase = 0
        }

        if f.grass > 0.02 {
            grassTimer += dt
            if grassTimer >= nextGrass {
                grassTimer = 0
                nextGrass = Double.random(in: 0.07...0.15)
                transient((0.3 + 0.4 * min(1, f.grass * 2)) * Float.random(in: 0.7...1), Float.random(in: 0.2...0.35))
            }
        } else {
            grassTimer = 0
        }

        if f.lock > 0.15 || f.abs {
            chatterPhase += 14.0 * dt
            if chatterPhase >= 1 {
                chatterPhase -= floor(chatterPhase)
                transient(f.abs ? 0.4 * m : 0.3 + 0.3 * f.lock, 0.65)
            }
        } else {
            chatterPhase = 0
        }

        if f.limiter {
            limiterPhase += 12.0 * dt
            if limiterPhase >= 1 {
                limiterPhase -= floor(limiterPhase)
                transient(0.3 * m, 0.95)
            }
        } else {
            limiterPhase = 0
        }

        if let prev = previous {
            if f.curbHits != prev.curbHits {
                transient(1.0 * m, 0.95)
                transient(0.7 * m, 0.9, delay: 0.03)
            }
            if f.offtrackCount != prev.offtrackCount {
                transient(1.0 * m, 0.8)
                transient(0.85 * m, 0.6, delay: 0.06)
            }
            if f.rejoinCount != prev.rejoinCount {
                transient(0.7 * m, 0.85)
            }
            if f.bumpCount != prev.bumpCount {
                transient(0.25 + 0.75 * f.bump, 0.45)
            }
            if f.landingCount != prev.landingCount {
                thud(0.4 + 0.6 * f.landing, duration: 0.12 + Double(f.landing) * 0.1)
            }
            if f.shiftCount != prev.shiftCount {
                if f.shiftUp {
                    transient(0.7 * m, 1.0)
                } else {
                    transient(0.5 * m, 0.6)
                    transient(0.4 * m, 0.5, delay: 0.07)
                }
            }
        }
        previous = f
    }
}
