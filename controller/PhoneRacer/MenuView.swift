import SwiftUI

enum MenuStyle {
    static let accent = Color(red: 1, green: 59 / 255, blue: 48 / 255)
    static let panel = Color.black.opacity(0.5)
    static let line = Color.white.opacity(0.09)
    static let dim = Color.white.opacity(0.55)
}

struct MenuView: View {
    let store: MenuStore
    let haptics: HapticsPlayer
    let onSettings: () -> Void

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let side = max(safe.leading, safe.trailing, 16)
            let panelWidth = min(330, geo.size.width * 0.34)
            let rightWidth = min(310, geo.size.width * 0.32)
            ZStack {
                MenuSceneView(
                    backdrop: backdrop,
                    focusShift: store.state.screen == "mode" ? -0.05 : 0.42,
                    fallbackCar: store.car?.model ?? store.catalog.cars.first?.model
                )
                .ignoresSafeArea()
                LinearGradient(
                    colors: [.black.opacity(0.55), .black.opacity(0.1), .clear],
                    startPoint: .leading,
                    endPoint: UnitPoint(x: 0.55, y: 0.5)
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
                VStack(spacing: 10) {
                    topBar
                    HStack(alignment: .bottom, spacing: 14) {
                        leftPanel
                            .frame(width: panelWidth)
                        Spacer(minLength: 0)
                        rightColumn
                            .frame(width: rightWidth)
                    }
                    .frame(maxHeight: .infinity)
                }
                .padding(.leading, side)
                .padding(.trailing, side)
                .padding(.top, max(safe.top, 10))
                .padding(.bottom, max(safe.bottom, 12))
                .ignoresSafeArea()
            }
            .foregroundStyle(.white)
        }
        .background(Color.black)
        .animation(.easeOut(duration: 0.2), value: store.state.screen)
    }

    private var backdrop: MenuBackdrop {
        let s = store.state
        let carFile = store.car?.model ?? "car_\(s.car).usdz"
        switch s.screen {
        case "mode" where store.track?.grid != nil:
            let file = store.track?.model ?? "track_\(s.track).usdz"
            return .grid(track: file, lighting: s.lighting, car: carFile, paints: store.gridPaints, layout: store.track!.grid!)
        case "mode" where !(store.track?.modes.contains("race") ?? true):
            return .car(file: carFile, paint: store.paintRGB)
        case "track", "mode":
            let file = store.track?.model ?? "track_\(s.track).usdz"
            return .track(file: file, lighting: s.lighting, start: store.track?.start, dimmed: s.screen == "mode")
        default:
            return .car(file: carFile, paint: store.paintRGB)
        }
    }

    private var topBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(MenuStyle.accent)
                    .frame(width: 5, height: 22)
                    .rotationEffect(.degrees(14))
                Text("PHONE RACER")
                    .font(.system(size: 17, weight: .black))
                    .italic()
                    .tracking(1.2)
            }
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                ForEach(Array(MenuStore.steps.enumerated()), id: \.offset) { i, step in
                    stepTab(index: i, step: step)
                }
            }
            Spacer(minLength: 8)
            Button {
                haptics.tap()
                onSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 40, height: 36)
                    .background(MenuStyle.panel, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .frame(height: 38)
    }

    private func stepTab(index: Int, step: String) -> some View {
        let current = store.state.screen == step
        let reached = (MenuStore.steps.firstIndex(of: store.state.screen) ?? 0) >= index
        return Button {
            guard !current else { return }
            haptics.tap()
            store.go(to: step)
        } label: {
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Text("\(index + 1)")
                        .font(.system(size: 12, weight: .heavy).monospacedDigit())
                        .frame(width: 20, height: 20)
                        .background(current ? MenuStyle.accent : Color.white.opacity(reached ? 0.25 : 0.12), in: Circle())
                    Text(step.uppercased())
                        .font(.system(size: 14, weight: .heavy))
                        .tracking(1)
                        .foregroundStyle(current ? .white : MenuStyle.dim)
                }
                Capsule()
                    .fill(current ? MenuStyle.accent : .clear)
                    .frame(height: 3)
            }
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var leftPanel: some View {
        switch store.state.screen {
        case "track": TrackStepPanel(store: store, haptics: haptics)
        case "mode": ModeStepPanel(store: store, haptics: haptics)
        default: CarStepPanel(store: store, haptics: haptics)
        }
    }

    @ViewBuilder
    private var rightColumn: some View {
        VStack(alignment: .trailing, spacing: 10) {
            switch store.state.screen {
            case "track":
                Spacer(minLength: 0)
                hint("Drag to orbit · pinch to zoom")
                navRow(primary: "Next: Mode", icon: "chevron.right", action: store.next)
            case "mode":
                RaceSetupPanel(store: store, haptics: haptics)
                navRow(primary: startTitle, icon: "flag.checkered", action: store.start)
            default:
                if let car = store.car, !car.stats.isEmpty {
                    statsCard(car)
                }
                Spacer(minLength: 0)
                hint("Drag to spin · pinch to zoom")
                navRow(primary: "Next: Track", icon: "chevron.right", action: store.next, enabled: store.car?.available ?? true)
            }
        }
    }

    private var startTitle: String {
        switch store.state.mode {
        case "free": return "Start driving"
        case "hotlap": return "Start hot lap"
        default: return "Start race"
        }
    }

    private func hint(_ text: String) -> some View {
        Label(text, systemImage: "hand.draw")
            .font(.caption.weight(.semibold))
            .foregroundStyle(MenuStyle.dim)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(MenuStyle.panel, in: Capsule())
    }

    private func statsCard(_ car: CatalogCar) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(car.stats.enumerated()), id: \.offset) { i, stat in
                if i > 0 {
                    Rectangle().fill(MenuStyle.line).frame(width: 1)
                }
                VStack(spacing: 2) {
                    Text(stat.1)
                        .font(.system(size: 15, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(stat.0.uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(MenuStyle.dim)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .frame(height: 56)
        .menuPanel()
    }

    private func navRow(primary: String, icon: String, action: @escaping () -> Void, enabled: Bool = true) -> some View {
        HStack(spacing: 10) {
            if store.state.screen != MenuStore.steps.first {
                Button {
                    haptics.tap()
                    store.back()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .heavy))
                        .frame(width: 54, height: 54)
                        .background(MenuStyle.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(MenuStyle.line))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
            }
            Button {
                haptics.tap()
                action()
            } label: {
                HStack(spacing: 8) {
                    Text(primary.uppercased())
                        .font(.system(size: 17, weight: .black))
                        .italic()
                        .tracking(0.5)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .heavy))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(enabled ? MenuStyle.accent : Color.gray.opacity(0.4), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: MenuStyle.accent.opacity(enabled ? 0.45 : 0), radius: 12, y: 4)
            }
            .buttonStyle(PressStyle())
            .disabled(!enabled)
        }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    func menuPanel() -> some View {
        background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(MenuStyle.panel)
                .background(.ultraThinMaterial.opacity(0.6), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(MenuStyle.line))
        }
    }
}

struct SectionTitle: View {
    let text: String
    var trailing: String = ""

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(.system(size: 11, weight: .heavy))
                .tracking(1.4)
                .foregroundStyle(MenuStyle.accent)
            Spacer()
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(MenuStyle.dim)
                    .lineLimit(1)
            }
        }
    }
}

struct ChoiceRow: View {
    let title: String
    let detail: String
    let selected: Bool
    var badge: String = ""
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Capsule()
                    .fill(selected ? MenuStyle.accent : .clear)
                    .frame(width: 4, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(MenuStyle.dim)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 4)
                if !badge.isEmpty {
                    Text(badge.uppercased())
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.6)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.12), in: Capsule())
                        .foregroundStyle(MenuStyle.dim)
                } else if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(MenuStyle.accent)
                }
            }
            .padding(.vertical, 7)
            .padding(.trailing, 10)
            .background(selected ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

struct CarStepPanel: View {
    let store: MenuStore
    let haptics: HapticsPlayer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Choose car")
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    if store.catalog.cars.isEmpty {
                        ChoiceRow(title: store.state.car.isEmpty ? "Waiting for the Mac…" : store.state.car, detail: "", selected: true) {}
                    }
                    ForEach(store.catalog.cars) { car in
                        ChoiceRow(
                            title: car.name,
                            detail: car.detail,
                            selected: car.id == store.state.car,
                            badge: car.available ? "" : "Coming soon",
                            enabled: car.available
                        ) {
                            guard car.id != store.state.car else { return }
                            haptics.tap()
                            store.set("car", car.id)
                        }
                    }
                }
            }
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
            if let paints = store.car?.paints, !paints.isEmpty {
                Rectangle().fill(MenuStyle.line).frame(height: 1)
                SectionTitle(text: "Paint", trailing: paints.indices.contains(store.state.paint) ? paints[store.state.paint].name : "")
                PaintGrid(paints: paints, selected: store.state.paint) { i in
                    haptics.tap()
                    store.set("paint", i)
                }
            }
        }
        .padding(12)
        .menuPanel()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct PaintGrid: View {
    let paints: [CatalogPaint]
    let selected: Int
    let onPick: (Int) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 8) {
            ForEach(Array(paints.enumerated()), id: \.offset) { i, paint in
                let rgb = paint.rgb + [0, 0, 0]
                Button {
                    onPick(i)
                } label: {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: min(rgb[0] * 1.25 + 0.08, 1), green: min(rgb[1] * 1.25 + 0.08, 1), blue: min(rgb[2] * 1.25 + 0.08, 1)),
                                    Color(red: rgb[0] * 0.7, green: rgb[1] * 0.7, blue: rgb[2] * 0.7),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                        .padding(4)
                        .overlay(Circle().strokeBorder(i == selected ? MenuStyle.accent : .clear, lineWidth: 2.5))
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(paint.name)
            }
        }
    }
}

struct TrackStepPanel: View {
    let store: MenuStore
    let haptics: HapticsPlayer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Choose track")
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    if store.catalog.tracks.isEmpty {
                        ChoiceRow(title: store.state.track.isEmpty ? "Waiting for the Mac…" : store.state.track, detail: "", selected: true) {}
                    }
                    ForEach(store.catalog.tracks) { track in
                        ChoiceRow(
                            title: track.name,
                            detail: track.detail,
                            selected: track.id == store.state.track,
                            badge: track.available ? (track.modes == ["free"] ? "Free drive" : "") : "Coming soon",
                            enabled: track.available
                        ) {
                            guard track.id != store.state.track else { return }
                            haptics.tap()
                            store.set("track", track.id)
                        }
                    }
                }
            }
            .frame(maxHeight: 170)
            .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(MenuStyle.line).frame(height: 1)
            SectionTitle(text: "Lighting")
            Segmented(options: store.catalog.lighting, selected: store.state.lighting) { i in
                haptics.tap()
                store.set("lighting", i)
            }
        }
        .padding(12)
        .menuPanel()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct Segmented: View {
    let options: [String]
    let selected: Int
    let onPick: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                Button {
                    guard i != selected else { return }
                    onPick(i)
                } label: {
                    Text(option)
                        .font(.system(size: 13, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(i == selected ? MenuStyle.accent : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .foregroundStyle(i == selected ? .white : MenuStyle.dim)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ModeStepPanel: View {
    let store: MenuStore
    let haptics: HapticsPlayer

    private static let modes: [(id: String, title: String, detail: String, icon: String)] = [
        ("race", "Race", "Grid start against AI drivers", "flag.checkered"),
        ("free", "Free drive", "No timing, no traffic", "car.fill"),
        ("hotlap", "Hot lap", "Timed laps with a live delta", "stopwatch.fill"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Choose mode", trailing: store.track?.name ?? "")
            ForEach(Self.modes, id: \.id) { mode in
                let enabled = store.modes.contains(mode.id)
                let selected = store.state.mode == mode.id
                Button {
                    guard !selected else { return }
                    haptics.tap()
                    store.set("mode", mode.id)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: mode.icon)
                            .font(.system(size: 18, weight: .bold))
                            .frame(width: 40, height: 40)
                            .background(selected ? MenuStyle.accent : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode.title.uppercased())
                                .font(.system(size: 16, weight: .black))
                                .italic()
                            Text(enabled ? mode.detail : "Not on this track")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(MenuStyle.dim)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .background(selected ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? MenuStyle.accent.opacity(0.8) : .clear, lineWidth: 1.5))
                    .opacity(enabled ? 1 : 0.4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            }
        }
        .padding(12)
        .menuPanel()
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct RaceSetupPanel: View {
    let store: MenuStore
    let haptics: HapticsPlayer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: store.state.mode == "race" ? "Race setup" : "Setup")
            if store.state.mode == "race" {
                StepperRow(title: "AI level", value: levelName, canDown: level > 1, canUp: level < store.catalog.aiLevels.count) { d in
                    haptics.tap()
                    store.set("ai_level", Double(min(max(level + d, 1), store.catalog.aiLevels.count)))
                }
                StepperRow(title: "Opponents", value: "\(store.state.opponents)", canDown: store.state.opponents > 0, canUp: store.state.opponents < 11) { d in
                    haptics.tap()
                    store.set("opponents", min(max(store.state.opponents + d, 0), 11))
                }
                StepperRow(title: "Laps", value: "\(store.state.laps)", canDown: store.state.laps > 1, canUp: store.state.laps < 20) { d in
                    haptics.tap()
                    store.set("laps", min(max(store.state.laps + d, 1), 20))
                }
            }
            Text("GRAPHICS")
                .font(.system(size: 10, weight: .heavy))
                .tracking(1)
                .foregroundStyle(MenuStyle.dim)
                .padding(.top, 2)
            Segmented(options: store.catalog.graphics, selected: store.state.graphics) { i in
                haptics.tap()
                store.set("graphics", i)
            }
        }
        .padding(12)
        .menuPanel()
        .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private var level: Int { Int(store.state.aiLevel.rounded()) }

    private var levelName: String {
        let names = store.catalog.aiLevels
        return names[min(max(level - 1, 0), names.count - 1)]
    }
}

struct StepperRow: View {
    let title: String
    let value: String
    let canDown: Bool
    let canUp: Bool
    let onStep: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(MenuStyle.dim)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 4)
            stepButton("minus", enabled: canDown) { onStep(-1) }
            Text(value)
                .font(.system(size: 16, weight: .heavy).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 62)
            stepButton("plus", enabled: canUp) { onStep(1) }
        }
        .frame(height: 36)
    }

    private func stepButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .heavy))
                .frame(width: 34, height: 32)
                .background(Color.white.opacity(enabled ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .foregroundStyle(enabled ? .white : MenuStyle.dim)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
