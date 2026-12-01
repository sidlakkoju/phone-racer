import SwiftUI

struct ContentView: View {
    let link: ControllerLink
    let tuning: TuningStore
    let haptics: HapticsPlayer
    @State private var showingTuning = false
    @AppStorage("macHosts") private var savedHosts = ""
    @AppStorage("macPort") private var savedPort = Int(ControllerLink.defaultPort)
    @State private var scanning = false
    @State private var enteringHost = false
    @State private var manualHost = ""
    @State private var rewindHeld = false
    @State private var orbitPad: CGRect = .zero
    @State private var orbitHeld = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 400 || geo.size.width * 0.46 < 380
            HStack(spacing: 0) {
                PedalStrip(kind: .brake) { link.setBrake($0) }
                    .frame(width: geo.size.width * 0.27)
                centerPanel(compact: compact)
                    .frame(width: geo.size.width * 0.46)
                    .frame(maxHeight: .infinity)
                PedalStrip(kind: .throttle) { link.setThrottle($0) }
                    .frame(width: geo.size.width * 0.27)
            }
        }
        .ignoresSafeArea()
        .background(Color(red: 0.06, green: 0.07, blue: 0.09))
        .onAppear {
            link.start()
            if let saved = savedPayload {
                link.pair(saved)
            } else {
                scanning = true
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { setRewinding(false) }
        }
        .onOpenURL { url in
            if let payload = PairingPayload(string: url.absoluteString) {
                apply(payload)
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            PairingScannerSheet(
                onPaired: { payload in
                    apply(payload)
                    scanning = false
                },
                onCancel: { scanning = false }
            )
        }
        .sheet(isPresented: $showingTuning) {
            TuningSheet(store: tuning)
        }
        .alert("Mac IP address", isPresented: $enteringHost) {
            TextField("192.168.1.20", text: $manualHost)
                .keyboardType(.decimalPad)
            Button("Connect") {
                let host = manualHost.trimmingCharacters(in: .whitespaces)
                if !host.isEmpty {
                    apply(PairingPayload(hosts: [host], port: ControllerLink.defaultPort))
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var savedPayload: PairingPayload? {
        let hosts = savedHosts.split(separator: ",").map(String.init).filter { !$0.isEmpty }
        guard !hosts.isEmpty, let port = UInt16(exactly: savedPort) else { return nil }
        return PairingPayload(hosts: hosts, port: port)
    }

    private func apply(_ payload: PairingPayload) {
        savedHosts = payload.hosts.joined(separator: ",")
        savedPort = Int(payload.port)
        scanning = false
        link.pair(payload)
    }

    private func centerPanel(compact: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let game = link.gameState()
            VStack(spacing: compact ? 8 : 10) {
                topRow(game, compact: compact)
                if game.paused {
                    pausePanel(game, compact: compact)
                } else {
                    drivePanel(game, compact: compact)
                }
            }
            .padding(10)
            .background {
                if game.paused {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .overlay {
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
                        }
                }
            }
            .overlay {
                OrbitSurface(pad: orbitPad) { setOrbit($0) }
            }
            .coordinateSpace(name: "center")
        }
        .onPreferenceChange(OrbitPadFrameKey.self) { orbitPad = $0 }
        .foregroundStyle(.white)
        .padding(.vertical, 6)
    }

    private func topRow(_ game: GameState, compact: Bool) -> some View {
        let rewindOn = rewindHeld || game.rewinding
        let gauge: CGFloat = compact ? 68 : 86
        return HStack(spacing: compact ? 8 : 12) {
            Button {
                link.pressPause()
                haptics.tap()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(game.paused ? Color.green.opacity(0.85) : Color.white.opacity(0.1))
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(game.paused ? 0 : 0.35), lineWidth: 2)
                    VStack(spacing: 6) {
                        Image(systemName: game.paused ? "play.fill" : "pause.fill")
                            .font(.title2.bold())
                        Text(game.paused ? "Resume" : "Pause")
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 6)
                }
            }
            .buttonStyle(.plain)
            .frame(minWidth: 76, maxWidth: 120)
            Group {
                if game.paused {
                    Text("Paused")
                        .font(.system(size: compact ? 26 : 30, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                } else {
                    TimelineView(.animation) { _ in
                        let angle = link.currentSteer()
                        VStack(spacing: compact ? 4 : 6) {
                            SteeringGauge(angle: angle)
                                .frame(width: gauge, height: gauge)
                                .padding(.top, 16)
                            Text(String(format: "Tilt %+.1f°", angle * 180 / .pi))
                                .font(.system(.subheadline, design: .monospaced).bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                }
            }
            .frame(minWidth: 100, maxWidth: 130)
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(rewindOn ? Color.orange.opacity(0.85) : Color.white.opacity(0.1))
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.7), lineWidth: 2)
                VStack(spacing: 4) {
                    Image(systemName: "backward.fill")
                        .font(.title2.bold())
                    Text(rewindOn ? "Rewinding" : "Rewind")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("hold")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .opacity(rewindOn ? 0 : 1)
                }
                .padding(.horizontal, 6)
            }
            .frame(minWidth: 76, maxWidth: 120)
            .overlay {
                HoldPad { setRewinding($0) }
            }
        }
        .frame(height: compact ? 104 : 124)
    }

    private func drivePanel(_ game: GameState, compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    pairButton
                    raceMenu
                    lineButton(game, compact: true)
                    watchMenu(game)
                    centerButton
                    resetButton
                    tuneButton
                }
                HStack(spacing: 6) {
                    pairButton
                    raceMenu
                    lineButton(game, compact: true)
                    watchMenu(game)
                    centerButton
                    resetButton
                    tuneButton
                }
                .controlSize(.small)
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        pairButton
                        raceMenu
                        lineButton(game, compact: true)
                        watchMenu(game)
                        tuneButton
                    }
                    HStack(spacing: 6) {
                        centerButton
                        resetButton
                    }
                }
                .controlSize(.small)
            }
            cameraRow(compact: compact)
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                let s = link.snapshot()
                VStack(spacing: compact ? 5 : 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(s.linked ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(s.state)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(compact ? .caption : .footnote)
                    .foregroundStyle(.secondary)
                    .onLongPressGesture { enteringHost = true }
                    Grid(alignment: .leading, horizontalSpacing: compact ? 10 : 14, verticalSpacing: compact ? 2 : 3) {
                        stat("Send / echo", String(format: "%.0f / %.0f Hz", s.sendRate, s.echoRate))
                        stat("RTT p50 / p95", String(format: "%.1f / %.1f ms", s.rttP50Ms, s.rttP95Ms))
                        stat("RTT max", String(format: "%.1f ms", s.rttMaxMs))
                        stat("Haptics", haptics.status())
                        if !game.watching.isEmpty {
                            stat("Watching", game.watching)
                        }
                        if !game.aiText.isEmpty {
                            stat("AI", game.aiText, lines: 2)
                        }
                        if !s.motionAvailable {
                            stat("Motion", "unavailable (steer fixed at 0)")
                        }
                    }
                    .font(.system(compact ? .caption : .footnote, design: .monospaced))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            if game.rewinding || game.frozenAfterRewind {
                rewindStatus(game)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.8), in: Capsule())
            }
        }
    }

    private func pausePanel(_ game: GameState, compact: Bool) -> some View {
        VStack(spacing: compact ? 8 : 12) {
            rewindStatus(game)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !game.aiText.isEmpty {
                Text(game.aiText)
                    .font(compact ? .footnote : .subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 6)
            }
            if let history = game.history {
                Text(String(format: "%.1f s of rewind available", history))
                    .font((compact ? Font.footnote : Font.subheadline).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    pauseRaceButton(game)
                    pauseDriveButton
                    lineButton(game, compact: false)
                    pauseTuneButton
                }
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        pauseRaceButton(game)
                        pauseDriveButton
                    }
                    HStack(spacing: 8) {
                        lineButton(game, compact: false)
                        pauseTuneButton
                    }
                }
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        pauseRaceButton(game)
                        pauseDriveButton
                    }
                    HStack(spacing: 6) {
                        lineButton(game, compact: false)
                        pauseTuneButton
                    }
                }
                .controlSize(.small)
            }
            .buttonStyle(.bordered)
            .lineLimit(1)
            cameraRow(compact: compact)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cameraRow(compact: Bool) -> some View {
        HStack(spacing: compact ? 6 : 8) {
            cameraButton(title: "View", symbol: "camera.rotate", compact: compact) {
                link.pressNextView()
            }
            orbitPadView(compact: compact)
            cameraButton(title: "Reset view", symbol: "arrow.counterclockwise", compact: compact) {
                link.pressCameraReset()
            }
        }
        .frame(height: compact ? 48 : 56)
    }

    private func cameraButton(title: String, symbol: String, compact: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            haptics.tap()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.headline)
                Text(title)
                    .font(.caption.bold())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(width: compact ? 64 : 76)
    }

    private func orbitPadView(compact: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(orbitHeld ? Color.cyan.opacity(0.35) : Color.white.opacity(0.1))
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.cyan.opacity(0.7), lineWidth: 2)
            HStack(spacing: 8) {
                Image(systemName: "rotate.3d")
                    .font(.title3.bold())
                VStack(alignment: .leading, spacing: 1) {
                    Text(orbitHeld ? "Drag to orbit" : "Look around")
                        .font(.subheadline.bold())
                    Text(orbitHeld ? "2nd finger keeps the view · slide this one to glance" : "hold, then drag with another finger")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 8)
        }
        .background {
            GeometryReader { g in
                Color.clear.preference(key: OrbitPadFrameKey.self, value: g.frame(in: .named("center")))
            }
        }
    }

    private func setOrbit(_ g: OrbitGesture) {
        if g.held && !orbitHeld { haptics.tap() }
        if orbitHeld != g.held { orbitHeld = g.held }
        link.setOrbit(held: g.held, glance: g.glance, yaw: g.yaw, pitch: g.pitch)
    }

    private var pairButton: some View {
        Button {
            scanning = true
        } label: {
            Image(systemName: "qrcode.viewfinder")
        }
        .buttonStyle(.bordered)
    }

    private var raceMenu: some View {
        Menu {
            Button("Start race") { tuning.go(to: "race") }
            Button("AI hot lap (Alien)") { tuning.go(to: "hotlap") }
            Button("AI hot lap (race level)") { tuning.go(to: "hotlap_level") }
            Button("Free drive") { tuning.go(to: "track") }
        } label: {
            Image(systemName: "flag.checkered")
        }
        .buttonStyle(.bordered)
    }

    private func watchMenu(_ game: GameState) -> some View {
        Menu {
            Button("Next car", systemImage: "chevron.right") { link.sendCommand(["op": "watch", "dir": 1]) }
            Button("Previous car", systemImage: "chevron.left") { link.sendCommand(["op": "watch", "dir": -1]) }
            Button("My car", systemImage: "person.fill") { link.sendCommand(["op": "watch", "dir": 0]) }
            Divider()
            Button(game.overlay ? "Hide planner" : "Show planner", systemImage: "point.3.connected.trianglepath.dotted") {
                link.sendCommand(["op": "overlay"])
            }
        } label: {
            Image(systemName: "binoculars")
        } primaryAction: {
            link.sendCommand(["op": "watch", "dir": 1])
            haptics.tap()
        }
        .buttonStyle(.bordered)
        .tint(game.watching.isEmpty && !game.overlay ? nil : .cyan)
    }

    private var centerButton: some View {
        Button {
            link.recenter()
        } label: {
            Text("Center")
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.bordered)
    }

    private var resetButton: some View {
        Button {
            link.pressReset()
        } label: {
            Text("Reset")
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.bordered)
        .tint(.orange)
    }

    private var tuneButton: some View {
        Button {
            showingTuning = true
        } label: {
            Label("Tune", systemImage: "slider.horizontal.3")
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(.borderedProminent)
    }

    private func pauseRaceButton(_ game: GameState) -> some View {
        Button {
            tuning.go(to: "race")
        } label: {
            Label(game.race ? "Restart race" : "Start race", systemImage: "flag.checkered")
                .fixedSize()
        }
    }

    private var pauseDriveButton: some View {
        Button {
            tuning.go(to: "track")
        } label: {
            Label("Free drive", systemImage: "car")
                .fixedSize()
        }
    }

    private var pauseTuneButton: some View {
        Button {
            showingTuning = true
        } label: {
            Label("Tune", systemImage: "slider.horizontal.3")
                .fixedSize()
        }
    }

    @ViewBuilder
    private func rewindStatus(_ game: GameState) -> some View {
        if game.rewinding {
            Label("Rewinding", systemImage: "backward.fill")
                .foregroundStyle(.orange)
                .symbolEffect(.pulse)
        } else if game.frozenAfterRewind {
            Label("Press throttle to resume", systemImage: "pedal.accelerator")
                .foregroundStyle(.green)
        }
    }

    private func lineButton(_ game: GameState, compact: Bool) -> some View {
        Button {
            link.sendCommand(["op": "racing_line"])
            haptics.tap()
        } label: {
            if compact {
                Image(systemName: "road.lanes.curved.right")
            } else {
                Label("Line", systemImage: "road.lanes.curved.right")
                    .fixedSize()
            }
        }
        .buttonStyle(.bordered)
        .tint(game.line ? .green : nil)
    }

    private func setRewinding(_ held: Bool) {
        let started = held && !rewindHeld
        rewindHeld = held
        link.setRewind(held)
        if started { haptics.tap() }
    }

    private func stat(_ name: String, _ value: String, lines: Int = 1) -> some View {
        GridRow {
            Text(name)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            Text(value)
                .lineLimit(lines)
                .minimumScaleFactor(0.7)
        }
    }
}

struct SteeringGauge: View {
    let angle: Double

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            ZStack {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.35), lineWidth: 8)
                    Rectangle()
                        .fill(Color.white.opacity(0.35))
                        .frame(height: 5)
                    Capsule()
                        .fill(Color.blue)
                        .frame(width: 6, height: r * 1.07)
                        .offset(y: -r * 0.54)
                    Circle().fill(Color.blue).frame(width: 14, height: 14)
                }
                .rotationEffect(.radians(-angle))
                Triangle()
                    .fill(Color.orange)
                    .frame(width: 14, height: 11)
                    .offset(y: -r - 9)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
