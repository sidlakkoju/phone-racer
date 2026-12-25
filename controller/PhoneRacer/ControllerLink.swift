import CoreMotion
import Foundation

struct LinkSnapshot {
    var steerRad: Double = 0
    var throttle: Double = 0
    var brake: Double = 0
    var sendRate: Double = 0
    var echoRate: Double = 0
    var rttP50Ms: Double = 0
    var rttP95Ms: Double = 0
    var rttMaxMs: Double = 0
    var state = "Not paired"
    var linked = false
    var disconnected = false
    var address = ""
    var motionAvailable = false
}

struct GameState: Equatable {
    var paused = false
    var rewinding = false
    var history: Double?
    var race = false
    var frozenAfterRewind = false
    var line = false
    var aiText = ""
    var watching = ""
    var overlay = false
    var hotLap = false
    var menu: String?
    var navigation: String?
    var garage = false
    var camera = ""
    var rocket = -1
    var pilot = 0
    var supportsStick = false
    var supportsAbsoluteRoll = false
}

final class ControllerLink: @unchecked Sendable {
    static let defaultPort: UInt16 = 47800
    static let rateHz = 100.0
    static let buttonReset: UInt32 = 1
    static let buttonPause: UInt32 = 2
    static let buttonRewind: UInt32 = 4
    static let buttonCameraReset: UInt32 = 16
    static let buttonOrbit: UInt32 = 32
    static let buttonGlance: UInt32 = 64
    static let buttonNextView: UInt32 = 128
    static let buttonLookBack: UInt32 = 256
    static let buttonBoost: UInt32 = 512
    static let buttonFly: UInt32 = 1024
    static let buttonStick: UInt32 = 2048
    static let buttonAbsoluteRoll: UInt32 = 4096
    static let stateTimeout: UInt64 = 1_500_000
    static let panelTimeout: UInt64 = 6_000_000

    private enum Wire {
        static let magic: UInt16 = 0x5052
        static let version: UInt8 = 1
        static let typeInput: UInt8 = 1
        static let typeEcho: UInt8 = 2
        static let typeTuning: UInt8 = 3
        static let typeCommand: UInt8 = 4
        static let typeHaptics: UInt8 = 5
        static let typeState: UInt8 = 6
        static let typeMenu: UInt8 = 7
        static let typeTracks: UInt8 = 8
        static let typeBusy: UInt8 = 9
        static let typeBye: UInt8 = 10
        static let echoSize = 24
    }

    var onTuning: ((Data) -> Void)?
    var onHaptics: ((Data) -> Void)?
    var onMenu: ((Data) -> Void)?
    var onTracks: ((Data) -> Void)?

    private let lock = NSLock()
    private let motion = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInteractive
        return q
    }()
    private let netQueue = DispatchQueue(label: "controller.net", qos: .userInteractive)

    private let hub: LinkHub
    private var pacer = SendPacer()
    private var web: WebRTCLink?
    private var webSession = UInt64.random(in: 1 ... .max)
    private var pairedAt: UInt64 = 0
    private var disconnected = false
    private var fallbackTimer: DispatchSourceTimer?
    private var started = false
    private var hosts: [String] = []
    private var hostIndex = 0
    private var port = ControllerLink.defaultPort
    private var lastEcho: UInt64 = 0
    private var seq: UInt32 = 0
    private var throttle: Float = 0
    private var brake: Float = 0
    private var resetUntil: UInt64 = 0
    private var pauseUntil: UInt64 = 0
    private var rewind = false
    private var cameraResetUntil: UInt64 = 0
    private var nextViewUntil: UInt64 = 0
    private var orbitHeld = false
    private var lookBack = false
    private var orbitGlance = false
    private var orbitYaw: Float = 0
    private var orbitPitch: Float = 0
    private var orbitZoom: Float = 1
    private var game = GameState()
    private var gameAt: UInt64 = 0
    private var rawAngle = 0.0
    private var landscape = Double.pi / 2
    private var trim = 0.0
    private var steer = 0.0
    private var boost = false
    private var fly = false
    private var flightStick: SIMD2<Float>?
    private var absoluteRoll = false
    private var lastInclination: Float = 0
    private var takeoffSteer = 0.0
    private var flyPressedAt: UInt64 = 0
    private var heading = 0.0
    private var lastMotion: TimeInterval?
    private var busy = false
    private var state = "Not paired"
    private var sentCount = 0
    private var echoCount = 0
    private var rtts = [Double](repeating: 0, count: 256)
    private var rttIndex = 0
    private var rttFilled = 0
    private var lastSnapshotTime = ControllerLink.nowMicros()
    private var lastSnapshotSent = 0
    private var lastSnapshotEcho = 0
    private var lastSendRate = 0.0
    private var lastEchoRate = 0.0

    init() {
        hub = LinkHub(queue: netQueue)
        hub.onPacket = { [weak self] data in self?.handleIncoming(data) }
        hub.onNote = { [weak self] text in self?.setState(text) }
        hub.onHost = { [weak self] index in
            guard let self else { return }
            self.lock.lock()
            if self.hosts.indices.contains(index) { self.hostIndex = index }
            self.lock.unlock()
        }
    }

    func start() {
        lock.lock()
        defer { lock.unlock() }
        guard !started else { return }
        started = true
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / Self.rateHz
            motion.startDeviceMotionUpdates(to: motionQueue) { [weak self] data, _ in
                guard let self, let g = data?.gravity else { return }
                self.tick(angle: atan2(g.x, -g.y), motion: data)
            }
        } else {
            let timer = DispatchSource.makeTimerSource(queue: netQueue)
            timer.schedule(deadline: .now(), repeating: 1.0 / Self.rateHz, leeway: .microseconds(500))
            timer.setEventHandler { [weak self] in self?.tick(angle: nil) }
            timer.resume()
            fallbackTimer = timer
        }
    }

    func pair(_ payload: PairingPayload) {
        lock.lock()
        let now = Self.nowMicros()
        // The game keeps a phone it disconnected out by its session.
        let renew = disconnected || lastEcho == 0 || now - lastEcho > 1_000_000
        if renew { webSession = UInt64.random(in: 1 ... .max) }
        disconnected = false
        pairedAt = now
        hosts = payload.hosts
        hostIndex = 0
        port = payload.port
        lastEcho = 0
        busy = false
        gameAt = 0
        rttFilled = 0
        let oldWeb = web
        web = nil
        if !payload.isWeb { state = "Looking for your computer…" }
        lock.unlock()
        oldWeb?.close()
        if let room = payload.room, let signal = payload.signal {
            hub.close()
            openWeb(room: room, signal: signal)
        } else {
            hub.pair(payload, renew: renew)
        }
    }

    func disconnect() {
        lock.lock()
        disconnected = true
        lastEcho = 0
        busy = false
        game = GameState()
        gameAt = 0
        let oldWeb = web
        web = nil
        lock.unlock()
        oldWeb?.close()
        hub.close()
    }

    private func handleBye(_ data: Data) {
        guard data.count >= Wire.echoSize else { return }
        let sentAt = data.withUnsafeBytes { UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self)) }
        netQueue.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let current = !self.disconnected && sentAt >= self.pairedAt
            self.lock.unlock()
            if current { self.disconnect() }
        }
    }

    private func openWeb(room: String, signal: URL) {
        let link = WebRTCLink(signal: signal, room: room)
        link.onPacket = { [weak self] data in self?.handleIncoming(data) }
        link.onState = { [weak self] text in self?.setState(text) }
        lock.lock()
        web = link
        state = "Looking for the game in room \(room)…"
        lock.unlock()
        link.start()
    }

    func setThrottle(_ value: Float) {
        lock.lock()
        let old = throttle
        throttle = value
        lock.unlock()
        if old != value { sendChange(edge: old == 0 || value == 0) }
    }

    func setBrake(_ value: Float) {
        lock.lock()
        let old = brake
        brake = value
        lock.unlock()
        if old != value { sendChange(edge: old == 0 || value == 0) }
    }

    func recenter() {
        lock.lock()
        trim = Self.wrap(rawAngle - landscape)
        lock.unlock()
    }

    func pressReset() {
        lock.lock()
        resetUntil = Self.nowMicros() + 300_000
        lock.unlock()
        sendChange(edge: true)
    }

    func setBoost(_ held: Bool) {
        lock.lock()
        let changed = boost != held
        boost = held
        lock.unlock()
        if changed { sendChange(edge: true) }
    }

    func setFly(_ held: Bool) {
        lock.lock()
        if held && !fly && game.pilot == 0 {
            takeoffSteer = steer
            flyPressedAt = Self.nowMicros()
        }
        let changed = fly != held
        fly = held
        lock.unlock()
        if changed { sendChange(edge: true) }
    }

    func setAbsoluteRoll(_ absolute: Bool) {
        lock.lock()
        absoluteRoll = absolute
        lock.unlock()
    }

    // nil selects full IMU. A centered stick still overrides pitch and yaw.
    func setFlightStick(_ value: SIMD2<Float>?) {
        lock.lock()
        let old = flightStick
        flightStick = value
        lock.unlock()
        if old != value { sendChange(edge: old == nil || value == nil || old == .zero || value == .zero) }
    }

    func pressPause() {
        lock.lock()
        let now = Self.nowMicros()
        if now >= pauseUntil + 50_000 {
            pauseUntil = now + 200_000
        }
        lock.unlock()
        sendChange(edge: true)
    }

    func pressCameraReset() {
        lock.lock()
        cameraResetUntil = Self.pulse(cameraResetUntil)
        lock.unlock()
        sendChange(edge: true)
    }

    func pressNextView() {
        lock.lock()
        nextViewUntil = Self.pulse(nextViewUntil)
        lock.unlock()
        sendChange(edge: true)
    }

    func setLookBack(_ on: Bool) {
        lock.lock()
        let changed = lookBack != on
        lookBack = on
        lock.unlock()
        if changed { sendChange(edge: true) }
    }

    func setOrbit(held: Bool, glance: Bool, yaw: Float, pitch: Float, zoom: Float) {
        lock.lock()
        let old = (orbitHeld, orbitGlance, orbitYaw, orbitPitch, orbitZoom)
        orbitHeld = held
        orbitGlance = held && glance
        orbitYaw = held ? yaw : 0
        orbitPitch = held ? pitch : 0
        orbitZoom = held && zoom.isFinite && zoom > 0 ? zoom : 1
        let changed = old != (orbitHeld, orbitGlance, orbitYaw, orbitPitch, orbitZoom)
        let edge = old.0 != orbitHeld || old.1 != orbitGlance
        lock.unlock()
        if changed { sendChange(edge: edge) }
    }

    func setRewind(_ on: Bool) {
        lock.lock()
        let changed = rewind != on
        rewind = on
        lock.unlock()
        if changed { sendChange(edge: true) }
    }

    func gameState() -> GameState {
        lock.lock()
        defer { lock.unlock() }
        let now = Self.nowMicros()
        if busy && now - lastEcho < 1_000_000 {
            // Keep stale menu broadcasts from hiding the busy message.
            return GameState(navigation: "")
        }
        guard gameAt > 0 else { return GameState() }
        if now - gameAt < Self.stateTimeout { return game }
        // Hold the pad through a short dropout, then show the pedals and link status.
        // Only older games, which never send a panel, fall back to the old menu.
        guard let panel = game.navigation else { return GameState() }
        return GameState(navigation: now - gameAt < Self.panelTimeout ? panel : "")
    }

    func currentSteer() -> Double {
        lock.lock()
        defer { lock.unlock() }
        return steer
    }

    func snapshot() -> LinkSnapshot {
        lock.lock()
        defer { lock.unlock() }
        let now = Self.nowMicros()
        let elapsed = Double(now - lastSnapshotTime) / 1e6
        if elapsed >= 0.5 {
            lastSendRate = Double(sentCount - lastSnapshotSent) / elapsed
            lastEchoRate = Double(echoCount - lastSnapshotEcho) / elapsed
            lastSnapshotTime = now
            lastSnapshotSent = sentCount
            lastSnapshotEcho = echoCount
        }
        let sorted = rtts.prefix(rttFilled).sorted()
        func pct(_ p: Double) -> Double {
            guard !sorted.isEmpty else { return 0 }
            return sorted[min(sorted.count - 1, Int((p * Double(sorted.count - 1)).rounded()))]
        }
        let heard = lastEcho > 0 && now - lastEcho < 1_000_000
        let linked = heard && !busy
        let host = web != nil ? "the browser" : (hosts.isEmpty ? "" : hosts[hostIndex])
        let paired = web != nil || hub.isOpen
        return LinkSnapshot(
            steerRad: steer,
            throttle: Double(throttle),
            brake: Double(brake),
            sendRate: lastSendRate,
            echoRate: lastEchoRate,
            rttP50Ms: pct(0.5),
            rttP95Ms: pct(0.95),
            rttMaxMs: sorted.last ?? 0,
            state: heard && busy ? "Another controller is playing" : linked ? (host.isEmpty ? "Connected" : "Connected to \(host)") : (disconnected ? "Disconnected" : paired ? state : "Not paired"),
            linked: linked,
            disconnected: disconnected,
            address: host,
            motionAvailable: fallbackTimer == nil
        )
    }

    var linkName: String? {
        hub.activeKind?.title
    }

    func linkLatencies() -> [LatencySummary] {
        hub.latencies()
    }

    private func sendChange(edge: Bool) {
        lock.lock()
        let now = Self.nowMicros()
        if edge { pacer.spend(now: now) }
        let go = edge || pacer.allowMove(now: now)
        lock.unlock()
        if go { tick(angle: nil, sampledAt: TouchTime.current, change: true) }
    }

    private func sendAgain(_ input: InputPacket) {
        lock.lock()
        let now = Self.nowMicros()
        let go = seq == input.seq && pacer.allowRepeat(now: now)
        let web = self.web
        let webSession = self.webSession
        lock.unlock()
        guard go else { return }
        var copy = input
        copy.sentAt = now
        if let web {
            web.send(copy.encoded(session: webSession, link: 0, standby: false, clockOffset: nil))
        } else {
            hub.sendAgain(copy)
        }
    }

    private func tick(angle: Double?, motion: CMDeviceMotion? = nil, sampledAt: TimeInterval? = nil, change: Bool = false) {
        lock.lock()
        let now = Self.nowMicros()
        if let angle {
            rawAngle = angle
            if abs(Self.wrap(angle - .pi / 2)) < .pi / 4 {
                landscape = .pi / 2
            } else if abs(Self.wrap(angle + .pi / 2)) < .pi / 4 {
                landscape = -.pi / 2
            }
            steer = Self.wrap(angle - landscape - trim)
        }
        if !change { pacer.spend(now: now) }
        seq &+= 1
        let s = seq
        let rocket = game.rocket >= 0 && now - gameAt < Self.stateTimeout
        var inclination = lastInclination
        if let motion {
            let g = motion.gravity
            let r = motion.rotationRate
            let dt = min(0.05, motion.timestamp - (lastMotion ?? motion.timestamp))
            lastMotion = motion.timestamp
            heading = Self.wrap(heading - (g.x * r.x + g.y * r.y + g.z * r.z) * dt)
            inclination = Float(asin(max(-1, min(1, -g.z))))
            lastInclination = inclination
        }
        let bearing = Float(heading)
        var steerValue = Float(steer)
        let t = throttle
        let b = brake
        var buttons: UInt32 = 0
        #if targetEnvironment(simulator)
        buttons |= 8192 // Let a physical phone take over from an unattended Simulator.
        #endif
        if now < resetUntil { buttons |= Self.buttonReset }
        if now < pauseUntil { buttons |= Self.buttonPause }
        if rewind { buttons |= Self.buttonRewind }
        if now < cameraResetUntil { buttons |= Self.buttonCameraReset }
        if now < nextViewUntil { buttons |= Self.buttonNextView }
        if orbitHeld { buttons |= Self.buttonOrbit }
        if lookBack { buttons |= Self.buttonLookBack }
        if orbitGlance { buttons |= Self.buttonGlance }
        if rocket && boost { buttons |= Self.buttonBoost }
        if rocket && fly { buttons |= Self.buttonFly }
        let stick = rocket && game.supportsStick ? flightStick : nil
        if stick != nil {
            buttons |= Self.buttonStick
            if absoluteRoll {
                if game.supportsAbsoluteRoll {
                    buttons |= Self.buttonAbsoluteRoll
                } else if game.pilot != 0 && !game.paused && !game.rewinding {
                    // Earlier Stick hosts subtract the takeoff angle unconditionally.
                    steerValue = Float(Self.wrap(steer + takeoffSteer))
                }
            }
        }
        let yaw = orbitYaw
        let pitch = orbitPitch
        let zoom = orbitZoom
        let web = self.web
        let webSession = self.webSession
        if web?.isOpen == true || web == nil && hub.isOpen { sentCount += 1 }
        lock.unlock()
        let input = InputPacket(
            seq: s, sentAt: now, steer: steerValue, throttle: t, brake: b, buttons: buttons,
            orbitYaw: yaw, orbitPitch: pitch, orbitZoom: zoom,
            inclination: rocket ? inclination : 0, heading: rocket ? bearing : 0,
            stickX: stick?.x ?? 0, stickY: stick?.y ?? 0,
            eventAt: SampleTime.micros(motion?.timestamp ?? sampledAt, now: now),
            fromTouch: sampledAt != nil
        )
        if let web {
            web.send(input.encoded(session: webSession, link: 0, standby: false, clockOffset: nil))
        } else {
            hub.send(input)
        }
        if change {
            netQueue.asyncAfter(deadline: .now() + .milliseconds(3)) { [weak self] in self?.sendAgain(input) }
        }
    }

    func sendCommand(_ message: [String: Any]) {
        guard let body = try? JSONSerialization.data(withJSONObject: message) else { return }
        var packet = Data(count: 4)
        packet.withUnsafeMutableBytes { p in
            p.storeBytes(of: Wire.magic.littleEndian, toByteOffset: 0, as: UInt16.self)
            p.storeBytes(of: Wire.version, toByteOffset: 2, as: UInt8.self)
            p.storeBytes(of: Wire.typeCommand, toByteOffset: 3, as: UInt8.self)
        }
        packet.append(body)
        lock.lock()
        let web = self.web
        lock.unlock()
        if let web {
            web.send(packet)
        } else {
            hub.send(command: packet)
        }
    }

    private func handleIncoming(_ data: Data) {
        guard data.count > 4 else { return }
        let header = data.withUnsafeBytes { p in
            (UInt16(littleEndian: p.loadUnaligned(fromByteOffset: 0, as: UInt16.self)), p.load(fromByteOffset: 3, as: UInt8.self))
        }
        guard header.0 == Wire.magic else { return }
        if header.1 == Wire.typeHaptics {
            onHaptics?(data.subdata(in: data.startIndex + 4 ..< data.endIndex))
        } else if header.1 == Wire.typeTuning {
            onTuning?(data.subdata(in: data.startIndex + 4 ..< data.endIndex))
        } else if header.1 == Wire.typeState {
            handleState(data.subdata(in: data.startIndex + 4 ..< data.endIndex))
        } else if header.1 == Wire.typeMenu {
            onMenu?(data.subdata(in: data.startIndex + 4 ..< data.endIndex))
        } else if header.1 == Wire.typeTracks {
            onTracks?(data.subdata(in: data.startIndex + 4 ..< data.endIndex))
        } else if header.1 == Wire.typeBye {
            handleBye(data)
        } else {
            handleEcho(data)
        }
    }

    private func handleState(_ data: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let next = GameState(
            paused: message["paused"] as? Bool ?? false,
            rewinding: message["rewinding"] as? Bool ?? false,
            history: (message["history"] as? NSNumber)?.doubleValue,
            race: message["race"] as? Bool ?? false,
            frozenAfterRewind: message["frozen_after_rewind"] as? Bool ?? false,
            line: message["line"] as? Bool ?? false,
            aiText: message["ai_text"] as? String ?? "",
            watching: message["watching"] as? String ?? "",
            overlay: message["overlay"] as? Bool ?? false,
            hotLap: message["hot_lap"] as? Bool ?? false,
            menu: message["menu"] as? String,
            navigation: message["nav"] as? String,
            garage: message["garage"] as? Bool ?? false,
            camera: message["camera"] as? String ?? "",
            rocket: message["rocket"] as? Int ?? -1,
            pilot: message["pilot"] as? Int ?? 0,
            supportsStick: message["flight_stick"] as? Bool ?? false,
            supportsAbsoluteRoll: message["absolute_roll"] as? Bool ?? false
        )
        lock.lock()
        let now = Self.nowMicros()
        if next.pilot != 0 && (game.pilot == 0 || now - gameAt >= Self.stateTimeout) {
            // Jumps and delayed launches have no matching recent Fly press.
            if now - flyPressedAt > 150_000 { takeoffSteer = steer }
            flyPressedAt = 0
        }
        game = next
        gameAt = now
        lock.unlock()
    }

    private func handleEcho(_ data: Data) {
        guard data.count >= Wire.echoSize else { return }
        let now = Self.nowMicros()
        let (magic, type, sentAt) = data.withUnsafeBytes { p in
            (
                UInt16(littleEndian: p.loadUnaligned(fromByteOffset: 0, as: UInt16.self)),
                p.load(fromByteOffset: 3, as: UInt8.self),
                UInt64(littleEndian: p.loadUnaligned(fromByteOffset: 8, as: UInt64.self))
            )
        }
        guard magic == Wire.magic, (type == Wire.typeEcho || type == Wire.typeBusy), now >= sentAt else { return }
        lock.lock()
        busy = type == Wire.typeBusy
        if busy { gameAt = 0 }
        lastEcho = now
        rtts[rttIndex] = Double(now - sentAt) / 1000
        rttIndex = (rttIndex + 1) % rtts.count
        rttFilled = min(rttFilled + 1, rtts.count)
        echoCount += 1
        lock.unlock()
    }

    private func setState(_ value: String) {
        lock.lock()
        state = value
        lock.unlock()
    }

    private static func pulse(_ until: UInt64) -> UInt64 {
        let now = nowMicros()
        return now >= until + 50_000 ? now + 200_000 : until
    }

    private static func nowMicros() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds / 1000
    }

    private static func wrap(_ angle: Double) -> Double {
        var a = angle.truncatingRemainder(dividingBy: 2 * .pi)
        if a > .pi { a -= 2 * .pi }
        if a < -.pi { a += 2 * .pi }
        return a
    }
}
