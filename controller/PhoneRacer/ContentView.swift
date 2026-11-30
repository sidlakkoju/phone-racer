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
        VStack(spacing: 12) {
            TimelineView(.animation) { _ in
                let angle = link.currentSteer()
                VStack(spacing: 8) {
                    SteeringGauge(angle: angle)
                        .frame(width: 120, height: 120)
                    Text(String(format: "Tilt %+.1f°", angle * 180 / .pi))
                        .font(.system(.headline, design: .monospaced))
                }
            }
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
        .foregroundStyle(.white)
        .padding(.vertical, 12)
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
        ZStack {
            Circle().stroke(Color.white.opacity(0.35), lineWidth: 8)
            Rectangle()
                .fill(Color.white.opacity(0.35))
                .frame(height: 5)
            Capsule()
                .fill(Color.blue)
                .frame(width: 6, height: 58)
                .offset(y: -29)
            Circle().fill(Color.blue).frame(width: 14, height: 14)
        }
        .rotationEffect(.radians(angle))
    }
}
