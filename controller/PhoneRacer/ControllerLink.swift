import CoreMotion
import Foundation
import Network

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

struct PairingPayload {
    let hosts: [String]
    let port: UInt16
    /// Set when pairing with the web build: the game is in a browser, reached
    /// over WebRTC after meeting in this room on the pairing server.
    let room: String?
    let signal: URL?

    var isWeb: Bool { room != nil && signal != nil }

    init(hosts: [String], port: UInt16) {
        self.hosts = hosts
        self.port = port
        self.room = nil
        self.signal = nil
    }

    init(room: String, signal: URL) {
        self.hosts = []
        self.port = ControllerLink.defaultPort
        self.room = room
        self.signal = signal
    }

    /// phoneracer://pair?hosts=<a,b>&port=<n> from the desktop game, or
    /// phoneracer://pair?room=<code>&signal=<wss URL> from the web build.
    init?(string: String) {
        guard let c = URLComponents(string: string), c.scheme == "phoneracer", c.host == "pair" else { return nil }
        let items = c.queryItems ?? []
        if let room = items.first(where: { $0.name == "room" })?.value, !room.isEmpty,
           let signal = items.first(where: { $0.name == "signal" })?.value.flatMap(URL.init(string:)),
           ["ws", "wss"].contains(signal.scheme ?? "") {
            self.init(room: room, signal: signal)
            return
        }
        let hosts = (items.first { $0.name == "hosts" }?.value ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !hosts.isEmpty else { return nil }
        self.init(hosts: hosts, port: items.first { $0.name == "port" }?.value.flatMap(UInt16.init) ?? ControllerLink.defaultPort)
    }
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
        static let inputSize = 44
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

    private var connection: NWConnection?
    private var web: WebRTCLink?
    private var fallbackTimer: DispatchSourceTimer?
    private var watchdog: DispatchSourceTimer?
    private var started = false
    private var hosts: [String] = []
    private var hostIndex = 0
    private var port = ControllerLink.defaultPort
    private var attemptStarted: UInt64 = 0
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
        let dog = DispatchSource.makeTimerSource(queue: netQueue)
        dog.schedule(deadline: .now() + 0.5, repeating: 0.5)
        dog.setEventHandler { [weak self] in self?.checkLink() }
        dog.resume()
        watchdog = dog
    }

    func pair(_ payload: PairingPayload) {
        lock.lock()
        hosts = payload.hosts
        hostIndex = 0
        port = payload.port
        lastEcho = 0
        busy = false
        gameAt = 0
        rttFilled = 0
        let oldWeb = web
        web = nil
        let oldConnection = payload.isWeb ? connection : nil
        if payload.isWeb { connection = nil }
        lock.unlock()
        oldWeb?.close()
        oldConnection?.cancel()
        if let room = payload.room, let signal = payload.signal {
            openWeb(room: room, signal: signal)
        } else {
            openCurrentHost()
        }
    }

    private func openWeb(room: String, signal: URL) {
        let link = WebRTCLink(signal: signal, room: room)
        link.onPacket = { [weak self] data in self?.handleIncoming(data) }
        link.onState = { [weak self] text in self?.setState(text) }
        lock.lock()
        web = link
        attemptStarted = Self.nowMicros()
        state = "Looking for the game in room \(room)…"
        lock.unlock()
        link.start()
    }

    func setThrottle(_ value: Float) {
        lock.lock()
        throttle = value
        lock.unlock()
    }

    func setBrake(_ value: Float) {
        lock.lock()
        brake = value
        lock.unlock()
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
    }

    func setBoost(_ held: Bool) {
        lock.lock()
        boost = held
        lock.unlock()
    }

    func setFly(_ held: Bool) {
        lock.lock()
        if held && !fly && game.pilot == 0 {
            takeoffSteer = steer
            flyPressedAt = Self.nowMicros()
        }
        fly = held
        lock.unlock()
    }

    func setAbsoluteRoll(_ absolute: Bool) {
        lock.lock()
        absoluteRoll = absolute
        lock.unlock()
    }

    // nil selects full IMU. A centered stick still overrides pitch and yaw.
    func setFlightStick(_ value: SIMD2<Float>?) {
        lock.lock()
        flightStick = value
        lock.unlock()
    }

    func pressPause() {
        lock.lock()
        let now = Self.nowMicros()
        if now >= pauseUntil + 50_000 {
            pauseUntil = now + 200_000
        }
        lock.unlock()
    }

    func pressCameraReset() {
        lock.lock()
        cameraResetUntil = Self.pulse(cameraResetUntil)
        lock.unlock()
    }

    func pressNextView() {
        lock.lock()
        nextViewUntil = Self.pulse(nextViewUntil)
        lock.unlock()
    }

    func setLookBack(_ on: Bool) {
        lock.lock()
        lookBack = on
        lock.unlock()
    }

    func setOrbit(held: Bool, glance: Bool, yaw: Float, pitch: Float, zoom: Float) {
        lock.lock()
        orbitHeld = held
        orbitGlance = held && glance
        orbitYaw = held ? yaw : 0
        orbitPitch = held ? pitch : 0
        orbitZoom = held && zoom.isFinite && zoom > 0 ? zoom : 1
        lock.unlock()
    }

    func setRewind(_ on: Bool) {
        lock.lock()
        rewind = on
        lock.unlock()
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
        let paired = web != nil || !hosts.isEmpty
        return LinkSnapshot(
            steerRad: steer,
            throttle: Double(throttle),
            brake: Double(brake),
            sendRate: lastSendRate,
            echoRate: lastEchoRate,
            rttP50Ms: pct(0.5),
            rttP95Ms: pct(0.95),
            rttMaxMs: sorted.last ?? 0,
            state: heard && busy ? "Another controller is playing" : linked ? "Connected to \(host)" : (paired ? state : "Not paired"),
            linked: linked,
            motionAvailable: fallbackTimer == nil
        )
    }

    private func openCurrentHost() {
        lock.lock()
        guard !hosts.isEmpty, let nwPort = NWEndpoint.Port(rawValue: port) else {
            lock.unlock()
            return
        }
        let host = hosts[hostIndex]
        attemptStarted = Self.nowMicros()
        state = "Looking for Mac at \(host)…"
        lock.unlock()

        let params = NWParameters.udp
        params.serviceClass = .interactiveVoice
        let next = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        next.stateUpdateHandler = { [weak self] newState in
            if let text = Self.describe(newState) { self?.setState(text) }
        }
        lock.lock()
        let previous = connection
        connection = next
        lock.unlock()
        previous?.cancel()
        next.start(queue: netQueue)
        receive(on: next)
    }

    private func checkLink() {
        lock.lock()
        let now = Self.nowMicros()
        let lastHeard = max(lastEcho, attemptStarted)
        let shouldAdvance = web == nil && !hosts.isEmpty && attemptStarted > 0 && now - lastHeard > 1_500_000
        if shouldAdvance {
            hostIndex = (hostIndex + 1) % hosts.count
        }
        lock.unlock()
        if shouldAdvance { openCurrentHost() }
    }

    private func tick(angle: Double?, motion: CMDeviceMotion? = nil) {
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
        seq &+= 1
        let s = seq
        let rocket = game.rocket >= 0 && now - gameAt < Self.stateTimeout
        var inclination: Float = 0
        if let motion {
            let g = motion.gravity
            let r = motion.rotationRate
            let dt = min(0.05, motion.timestamp - (lastMotion ?? motion.timestamp))
            lastMotion = motion.timestamp
            heading = Self.wrap(heading - (g.x * r.x + g.y * r.y + g.z * r.z) * dt)
            inclination = Float(asin(max(-1, min(1, -g.z))))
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
        let conn = connection
        let web = self.web
        if conn != nil || web?.isOpen == true { sentCount += 1 }
        lock.unlock()
        guard conn != nil || web != nil else { return }
        // Preserve the two IMU angles in both modes for live switching.
        var packet = Data(count: Wire.inputSize + (rocket ? 8 : 0) + (stick == nil ? 0 : 8))
        packet.withUnsafeMutableBytes { p in
            p.storeBytes(of: Wire.magic.littleEndian, toByteOffset: 0, as: UInt16.self)
            p.storeBytes(of: Wire.version, toByteOffset: 2, as: UInt8.self)
            p.storeBytes(of: Wire.typeInput, toByteOffset: 3, as: UInt8.self)
            p.storeBytes(of: s.littleEndian, toByteOffset: 4, as: UInt32.self)
            p.storeBytes(of: now.littleEndian, toByteOffset: 8, as: UInt64.self)
            p.storeBytes(of: steerValue.bitPattern.littleEndian, toByteOffset: 16, as: UInt32.self)
            p.storeBytes(of: t.bitPattern.littleEndian, toByteOffset: 20, as: UInt32.self)
            p.storeBytes(of: b.bitPattern.littleEndian, toByteOffset: 24, as: UInt32.self)
            p.storeBytes(of: buttons.littleEndian, toByteOffset: 28, as: UInt32.self)
            p.storeBytes(of: yaw.bitPattern.littleEndian, toByteOffset: 32, as: UInt32.self)
            p.storeBytes(of: pitch.bitPattern.littleEndian, toByteOffset: 36, as: UInt32.self)
            p.storeBytes(of: zoom.bitPattern.littleEndian, toByteOffset: 40, as: UInt32.self)
            if rocket {
                p.storeBytes(of: inclination.bitPattern.littleEndian, toByteOffset: 44, as: UInt32.self)
                p.storeBytes(of: bearing.bitPattern.littleEndian, toByteOffset: 48, as: UInt32.self)
            }
            if let stick {
                p.storeBytes(of: stick.x.bitPattern.littleEndian, toByteOffset: 52, as: UInt32.self)
                p.storeBytes(of: stick.y.bitPattern.littleEndian, toByteOffset: 56, as: UInt32.self)
            }
        }
        if let web {
            web.send(packet)
        } else {
            conn?.send(content: packet, completion: .idempotent)
        }
    }

    private func receive(on conn: NWConnection) {
        conn.receiveMessage { [weak self, weak conn] data, _, _, error in
            guard let self, let conn else { return }
            if let data { self.handleIncoming(data) }
            if error == nil, conn.state != .cancelled { self.receive(on: conn) }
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
        let conn = connection
        let web = self.web
        lock.unlock()
        if let web {
            web.send(packet)
        } else {
            conn?.send(content: packet, completion: .idempotent)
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

    private static func describe(_ state: NWConnection.State) -> String? {
        switch state {
        case .waiting(let error): return "Waiting: \(error.localizedDescription)"
        case .failed(let error): return "Failed: \(error.localizedDescription)"
        default: return nil
        }
    }
}
