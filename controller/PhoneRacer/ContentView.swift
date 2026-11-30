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
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                PedalStrip(kind: .brake) { link.setBrake($0) }
                    .frame(width: geo.size.width * 0.27)
                centerPanel
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var centerPanel: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let game = link.gameState()
            VStack(spacing: 10) {
                topRow(game)
                if game.paused {
                    pausePanel(game)
                } else {
                    drivePanel(game)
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
        }
        .foregroundStyle(.white)
        .padding(.vertical, 6)
    }

    private func topRow(_ game: GameState) -> some View {
        let rewindOn = rewindHeld || game.rewinding
        return HStack(spacing: 12) {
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
                    }
                }
            }
            .buttonStyle(.plain)
            .frame(width: 120)
            Group {
                if game.paused {
                    Text("Paused")
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                } else {
                    TimelineView(.animation) { _ in
                        let angle = link.currentSteer()
                        VStack(spacing: 6) {
                            SteeringGauge(angle: angle)
                                .frame(width: 86, height: 86)
                                .padding(.top, 16)
                            Text(String(format: "Tilt %+.1f°", angle * 180 / .pi))
                                .font(.system(.subheadline, design: .monospaced).bold())
                        }
                    }
                }
            }
            .frame(width: 130)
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
                    Text("hold")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .opacity(rewindOn ? 0 : 1)
                }
            }
            .frame(width: 120)
            .overlay {
                HoldPad { setRewinding($0) }
            }
        }
        .frame(height: 124)
    }

    private func drivePanel(_ game: GameState) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    scanning = true
                } label: {
                    Image(systemName: "qrcode.viewfinder")
                }
                .buttonStyle(.bordered)
                Menu {
                    Button("Start race") { tuning.go(to: "race") }
                    Button("Free drive") { tuning.go(to: "track") }
                } label: {
                    Image(systemName: "flag.checkered")
                }
                .buttonStyle(.bordered)
                Button("Center") { link.recenter() }
                    .buttonStyle(.bordered)
                Button("Reset") { link.pressReset() }
                    .buttonStyle(.bordered)
                    .tint(.orange)
                Button {
                    showingTuning = true
                } label: {
                    Label("Tune", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.borderedProminent)
            }
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                let s = link.snapshot()
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(s.linked ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(s.state)
                            .lineLimit(1)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .onLongPressGesture { enteringHost = true }
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 3) {
                        stat("Send / echo", String(format: "%.0f / %.0f Hz", s.sendRate, s.echoRate))
                        stat("RTT p50 / p95", String(format: "%.1f / %.1f ms", s.rttP50Ms, s.rttP95Ms))
                        stat("RTT max", String(format: "%.1f ms", s.rttMaxMs))
                        stat("Haptics", haptics.status())
                        if !s.motionAvailable {
                            stat("Motion", "unavailable (steer fixed at 0)")
                        }
                    }
                    .font(.system(.footnote, design: .monospaced))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            if game.rewinding || game.frozenAfterRewind {
                rewindStatus(game)
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.8), in: Capsule())
            }
        }
    }

    private func pausePanel(_ game: GameState) -> some View {
        VStack(spacing: 12) {
            rewindStatus(game)
                .font(.headline)
            if let history = game.history {
                Text(String(format: "%.1f s of rewind available", history))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button {
                    tuning.go(to: "race")
                } label: {
                    Label(game.race ? "Restart race" : "Start race", systemImage: "flag.checkered")
                }
                Button {
                    tuning.go(to: "track")
                } label: {
                    Label("Free drive", systemImage: "car")
                }
                Button {
                    showingTuning = true
                } label: {
                    Label("Tune", systemImage: "slider.horizontal.3")
                }
            }
            .buttonStyle(.bordered)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private func setRewinding(_ held: Bool) {
        let started = held && !rewindHeld
        rewindHeld = held
        link.setRewind(held)
        if started { haptics.tap() }
    }

    private func stat(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(value)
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
