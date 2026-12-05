import SwiftUI

struct ContentView: View {
    let link: ControllerLink
    let tuning: TuningStore
    let haptics: HapticsPlayer
    let menu: MenuStore
    @State private var showingSettings = false
    @AppStorage("macHosts") private var savedHosts = ""
    @State private var game = GameState()
    @State private var lookingBack = false
    private let stateTimer = Timer.publish(every: 0.1, on: .main, in: .common).autoconnect()
    @AppStorage("macPort") private var savedPort = Int(ControllerLink.defaultPort)
    @State private var scanning = false
    @State private var enteringHost = false
    @State private var manualHost = ""
    @State private var rewindHeld = false
    @State private var lookArea: CGRect = .zero
    @State private var look = LookUI()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if menu.visible {
                MenuView(store: menu, haptics: haptics) { showingSettings = true }
                    .transition(.opacity)
            } else {
                controller
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: menu.visible)
        .background(Color(red: 0.06, green: 0.07, blue: 0.09))
        .onReceive(stateTimer) { _ in
            var next = link.gameState()
            if !next.paused {
                next.history = nil
            }
            if next != game {
                game = next
            }
            menu.observe(gameMenu: next.menu)
        }
        .onChange(of: menu.visible) { _, visible in
            if visible { releaseInputs() }
        }
        .onChange(of: game.garage) { _, inGarage in
            if inGarage {
                releaseInputs()
                showingSettings = true
            }
        }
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
        .sheet(isPresented: $showingSettings, onDismiss: { if game.garage { tuning.leaveGarage() } }) {
            SettingsSheet(
                tuning: tuning,
                menuAvailable: game.menu != nil && !menu.visible,
                onPair: {
                    showingSettings = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { scanning = true }
                },
                onMainMenu: { menu.open() }
            )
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

    private var controller: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 400 || geo.size.width * 0.46 < 380
            let pad = lookPadFrame(geo.size)
            let target = lockTargetFrame(pad)
            HStack(spacing: 0) {
                PedalStrip(kind: .brake) { link.setBrake($0) }
                    .frame(width: geo.size.width * 0.27)
                centerPanel(compact: compact)
                    .frame(width: geo.size.width * 0.46)
                    .frame(maxHeight: .infinity)
                PedalStrip(kind: .throttle) { link.setThrottle($0) }
                    .frame(width: geo.size.width * 0.27)
            }
            .overlay(alignment: .topLeading) {
                lookOverlay(pad: pad, target: target, compact: compact)
                    .allowsHitTesting(false)
            }
            .overlay {
                OrbitSurface(pad: pad, lockTarget: target, viewArea: lookArea) { setOrbit($0) }
            }
            .overlay(alignment: .topLeading) {
                let back = lookBackFrame(geo.size, pad: pad)
                lookBackButton(compact: compact)
                    .frame(width: back.width, height: back.height)
                    .offset(x: back.minX, y: back.minY)
            }
            .coordinateSpace(name: "screen")
            .onPreferenceChange(LookAreaFrameKey.self) { lookArea = $0 }
        }
        .ignoresSafeArea()
    }

    private func releaseInputs() {
        link.setThrottle(0)
        link.setBrake(0)
        setRewinding(false)
        lookingBack = false
        link.setLookBack(false)
        look = LookUI()
        link.setOrbit(held: false, glance: false, yaw: 0, pitch: 0, zoom: 1)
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
        Group {
            VStack(spacing: compact ? 8 : 10) {
                topRow(game, compact: compact)
                Group {
                    if game.paused {
                        pausePanel(game, compact: compact)
                    } else {
                        drivePanel(game, compact: compact)
                    }
                }
                .background {
                    GeometryReader { g in
                        Color.clear.preference(key: LookAreaFrameKey.self, value: g.frame(in: .named("screen")))
                    }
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
                    centerButton
                    resetButton
                    tuneButton
                }
                HStack(spacing: 6) {
                    pairButton
                    raceMenu
                    lineButton(game, compact: true)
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
                        tuneButton
                    }
                    HStack(spacing: 6) {
                        centerButton
                        resetButton
                    }
                }
                .controlSize(.small)
            }
            cameraRow(game, compact: compact)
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
                    pauseMenuButton(game)
                    pauseRaceButton(game)
                    pauseDriveButton
                    lineButton(game, compact: false)
                    pauseTuneButton
                }
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        pauseMenuButton(game)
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
                        pauseMenuButton(game)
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
            cameraRow(game, compact: compact)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cameraRow(_ game: GameState, compact: Bool) -> some View {
        HStack(spacing: compact ? 6 : 8) {
            cameraButton(title: "View", symbol: "camera.rotate", compact: compact) {
                link.pressNextView()
            }
            watchMenu(game, compact: compact)
            cameraButton(title: "Reset view", symbol: "arrow.counterclockwise", compact: compact) {
                link.pressCameraReset()
            }
        }
        .frame(height: compact ? 44 : 52)
    }

    private func cameraTile(title: String, symbol: String, tint: Color? = nil) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.headline)
            Text(title)
                .font(.subheadline.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(tint ?? .white)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background((tint ?? .white).opacity(tint == nil ? 0.1 : 0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func cameraButton(title: String, symbol: String, compact: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            haptics.tap()
        } label: {
            cameraTile(title: title, symbol: symbol)
        }
        .buttonStyle(.plain)
    }

    private func lookPadFrame(_ size: CGSize) -> CGRect {
        let x = size.width * 0.73 + 14
        let height = min(64, max(48, size.height * (1 - PedalStripView.fullTravel) - 30))
        return CGRect(x: x, y: 14, width: max(size.width - 30 - x, 120), height: height)
    }

    private func lookBackFrame(_ size: CGSize, pad: CGRect) -> CGRect {
        CGRect(x: size.width - pad.maxX, y: pad.minY, width: pad.width, height: pad.height)
    }

    private func lookBackButton(compact: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(lookingBack ? Color.orange.opacity(0.85) : Color.white.opacity(0.1))
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.orange.opacity(lookingBack ? 1 : 0.7), lineWidth: 2)
            HStack(spacing: 8) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.title3.bold())
                VStack(alignment: .leading, spacing: 1) {
                    Text(lookingBack ? "Looking back" : "Look back")
                        .font(.subheadline.bold())
                    Text(lookingBack ? "release to look ahead" : "hold")
                        .font(.caption2)
                        .foregroundStyle(lookingBack ? .white : .secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 8)
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !lookingBack {
                        lookingBack = true
                        link.setLookBack(true)
                        haptics.tap()
                    }
                }
                .onEnded { _ in
                    lookingBack = false
                    link.setLookBack(false)
                }
        )
    }

    private func lockTargetFrame(_ pad: CGRect) -> CGRect {
        let size: CGFloat = 58
        return CGRect(x: pad.midX - size / 2, y: pad.maxY + 50, width: size, height: size)
    }

    private func lookOverlay(pad: CGRect, target: CGRect, compact: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            if look.locked && lookArea != .zero {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.cyan, lineWidth: 3)
                    .frame(width: lookArea.width + 10, height: lookArea.height + 10)
                    .offset(x: lookArea.minX - 5, y: lookArea.minY - 5)
                Label("Drag to look · pinch to zoom", systemImage: "lock.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.cyan, in: Capsule())
                    .fixedSize()
                    .frame(width: lookArea.width, alignment: .center)
                    .offset(x: lookArea.minX, y: lookArea.maxY - 6)
            }
            if look.holding && !look.locked {
                lockTrack(pad: pad, target: target)
            }
            lookPad(compact: compact)
                .frame(width: pad.width, height: pad.height)
                .offset(x: pad.minX, y: pad.minY)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.easeOut(duration: 0.15), value: look.locked)
        .animation(.easeOut(duration: 0.15), value: look.holding)
    }

    private func lockTrack(pad: CGRect, target: CGRect) -> some View {
        let top = pad.maxY + 4
        let bottom = target.midY
        let puck: CGFloat = 30
        let travel = bottom - pad.midY
        let active = look.lockSliding
        return ZStack(alignment: .topLeading) {
            Capsule()
                .fill(Color.white.opacity(active ? 0.35 : 0.18))
                .frame(width: 6, height: max(bottom - top, 0))
                .offset(x: pad.midX - 3, y: top)
            Circle()
                .fill(active ? Color.cyan.opacity(0.35 + 0.5 * look.lockProgress) : Color.black.opacity(0.75))
                .overlay { Circle().strokeBorder(Color.cyan, lineWidth: 2) }
                .overlay {
                    Image(systemName: look.lockProgress > 0.85 ? "lock.fill" : "lock.open.fill")
                        .font(.title3.bold())
                        .foregroundStyle(active ? Color.black : Color.cyan)
                }
                .frame(width: target.width, height: target.height)
                .offset(x: target.minX, y: target.minY)
            if active {
                Circle()
                    .fill(Color.cyan)
                    .overlay {
                        Image(systemName: "rotate.3d")
                            .font(.footnote.bold())
                            .foregroundStyle(.black)
                    }
                    .frame(width: puck, height: puck)
                    .offset(x: pad.midX - puck / 2, y: pad.midY + travel * look.lockProgress - puck / 2)
            }
            Text("Slide to lock")
                .font(.caption2.bold())
                .foregroundStyle(.cyan)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.black.opacity(0.6), in: Capsule())
                .fixedSize()
                .frame(width: 120)
                .offset(x: target.midX - 60, y: target.maxY + 4)
        }
    }

    private func lookPad(compact: Bool) -> some View {
        let locked = look.locked
        let title: String
        let subtitle: String
        if locked {
            title = "Locked"
            subtitle = "tap to unlock"
        } else if look.lockSliding {
            title = "Slide to lock"
            subtitle = "lift to cancel"
        } else if look.glancing {
            title = "Glancing"
            subtitle = "lift to spring back"
        } else if look.holding {
            title = "Drag to look"
            subtitle = "2nd finger · slide ↓ to lock"
        } else {
            title = "Look around"
            subtitle = "hold · slide ↓ to lock"
        }
        return ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(locked ? Color.cyan : (look.holding ? Color.cyan.opacity(0.35) : Color.white.opacity(0.1)))
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.cyan.opacity(locked ? 1 : 0.7), lineWidth: 2)
            HStack(spacing: 8) {
                Image(systemName: locked ? "lock.fill" : "rotate.3d")
                    .font(.title3.bold())
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.bold())
                    Text(subtitle)
                        .font(.caption2)
                        .opacity(0.75)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .foregroundStyle(locked ? Color.black : Color.white)
            .padding(.horizontal, 8)
        }
    }

    private func setOrbit(_ g: OrbitGesture) {
        if g.ui.holding && !look.holding { haptics.tap() }
        if g.ui.locked && !look.locked { haptics.lockClick() }
        if !g.ui.locked && look.locked { haptics.tap() }
        if look != g.ui { look = g.ui }
        link.setOrbit(held: g.held, glance: g.glance, yaw: g.yaw, pitch: g.pitch, zoom: g.zoom)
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

    private func watchMenu(_ game: GameState, compact: Bool) -> some View {
        Menu {
            Button("Next car", systemImage: "chevron.right") { link.sendCommand(["op": "watch", "dir": 1]) }
            Button("Previous car", systemImage: "chevron.left") { link.sendCommand(["op": "watch", "dir": -1]) }
            Button("My car", systemImage: "person.fill") { link.sendCommand(["op": "watch", "dir": 0]) }
            Divider()
            Button(game.overlay ? "Hide planner" : "Show planner", systemImage: "point.3.connected.trianglepath.dotted") {
                link.sendCommand(["op": "overlay"])
            }
        } label: {
            cameraTile(title: "Watch", symbol: "binoculars", tint: game.watching.isEmpty && !game.overlay ? nil : .cyan)
        } primaryAction: {
            link.sendCommand(["op": "watch", "dir": 1])
            haptics.tap()
        }
        .buttonStyle(.plain)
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
            showingSettings = true
        } label: {
            Label("Settings", systemImage: "gearshape")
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
            showingSettings = true
        } label: {
            Label("Settings", systemImage: "gearshape")
                .fixedSize()
        }
    }

    @ViewBuilder
    private func pauseMenuButton(_ game: GameState) -> some View {
        if game.menu != nil {
            Button {
                menu.open()
                haptics.tap()
            } label: {
                Label("Main menu", systemImage: "house.fill")
                    .fixedSize()
            }
            .tint(MenuStyle.accent)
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
