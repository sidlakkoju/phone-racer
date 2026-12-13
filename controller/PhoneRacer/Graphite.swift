import SwiftUI

enum Gr {
    static let amber = Color(red: 1, green: 176 / 255, blue: 0)
    static let green = Color(red: 57 / 255, green: 217 / 255, blue: 138 / 255)
    static let red = Color(red: 1, green: 59 / 255, blue: 48 / 255)
    static let night = Color(red: 157 / 255, green: 180 / 255, blue: 1)
    static let ink = Color(red: 12/255, green: 13/255, blue: 17/255)
    static let cream = Color(red: 1, green: 248/255, blue: 233/255)
    static let soft = Color(white: 0.9)
    static let dim = Color(white: 0.604)
    static let faint = Color(white: 0.42)
    static let leader = Color(white: 0.353)
    static let chip = Color.white.opacity(0.12)
    static let hairline = Color.white.opacity(0.1)
    static let tile = Color(white: 0.141)
    static let well = Color(white: 0.114)
    static let raised = Color(white: 0.165)
    static let ground = Color(white: 0.067)

    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.72)
    static let glide = Animation.spring(response: 0.55, dampingFraction: 0.86)
    static let snap = Animation.spring(response: 0.26, dampingFraction: 0.62)

    static func display(_ size: CGFloat, black: Bool = true) -> Font {
        .custom(black ? "BigShouldersDisplay-Black" : "BigShouldersDisplay-ExtraBold", fixedSize: size)
    }

    static func mono(_ size: CGFloat, bold: Bool = true) -> Font {
        .custom(bold ? "JetBrainsMono-Bold" : "JetBrainsMono-Medium", fixedSize: size)
    }

    static func title(_ size: CGFloat, heavy: Bool = true) -> Font {
        .custom(heavy ? "InterTight-ExtraBold" : "InterTight-Bold", fixedSize: size)
    }

    static func rgb(_ c: [Double]) -> Color {
        let v = c + [0, 0, 0]
        return Color(red: v[0], green: v[1], blue: v[2])
    }
}

struct GrPress: ButtonStyle {
    var scale: CGFloat = 0.93

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(Gr.snap, value: configuration.isPressed)
    }
}

struct GrGlass: ViewModifier {
    var radius: CGFloat = 20
    var opacity: Double = 0.62

    func body(content: Content) -> some View {
        content.background {
            let shape = RoundedRectangle(cornerRadius: min(radius, 9), style: .continuous)
            shape.fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(shape.fill(Gr.ink.opacity(min(1, opacity + 0.16))))
                .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        }
    }
}

struct GrExtruded: ViewModifier {
    var depth = 3

    func body(content: Content) -> some View {
        content
            .shadow(color: Color(white: 0.27), radius: 0, x: 1, y: 1)
            .shadow(color: Color(white: depth > 1 ? 0.2 : 0), radius: 0, x: depth > 1 ? 1 : 0, y: depth > 1 ? 1 : 0)
            .shadow(color: Color(white: depth > 2 ? 0.13 : 0), radius: 0, x: depth > 2 ? 1 : 0, y: depth > 2 ? 1 : 0)
            .shadow(color: .black.opacity(0.55), radius: 9, x: 5, y: 8)
    }
}

extension View {
    func slanted() -> some View {
        transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.17, d: 1, tx: 3, ty: 0))
    }

    func stamp(_ size: CGFloat = 14, selected: Bool = false) -> some View {
        font(Gr.title(size)).slanted()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(selected ? Gr.ink : Gr.cream)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background {
                Capsule().fill(selected ? Gr.cream : Gr.ink)
                    .shadow(color: .black.opacity(0.5), radius: 0, y: 3)
            }
    }

    func grGlass(_ radius: CGFloat = 20, opacity: Double = 0.62) -> some View {
        modifier(GrGlass(radius: radius, opacity: opacity))
    }

    func grExtruded(_ depth: Int = 3) -> some View {
        modifier(GrExtruded(depth: depth))
    }

    func grLegible() -> some View {
        shadow(color: .black.opacity(0.75), radius: 4, y: 1)
    }
}

struct DottedLeader: View {
    var color: Color = Gr.leader

    var body: some View {
        GeometryReader { g in
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0.5))
                p.addLine(to: CGPoint(x: g.size.width, y: 0.5))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.01, 3]))
        }
        .frame(height: 1)
    }
}

struct LeaderRow: View {
    let title: String
    let value: String
    let on: Bool
    var size: CGFloat = 12

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)
            DottedLeader(color: on ? Gr.dim : Gr.leader)
                .offset(y: 4)
                .frame(minWidth: 10)
            Text(value)
                .lineLimit(1)
                .layoutPriority(2)
        }
        .font(Gr.title(size + 1, heavy: on).italic())
        .foregroundStyle(on ? Gr.ink : Gr.soft)
    }
}

struct PillList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let selected: Item.ID?
    var rowHeight: CGFloat = 32
    var spacing: CGFloat = 2
    var enabled: (Item) -> Bool = { _ in true }
    let onPick: (Item) -> Void
    @ViewBuilder let row: (Item, Bool) -> Row

    private var index: Int? { items.firstIndex { $0.id == selected } }

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(items) { item in
                let on = item.id == selected
                Button {
                    onPick(item)
                } label: {
                    row(item, on)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: rowHeight)
                        .contentShape(Rectangle())
                        .animation(.easeOut(duration: 0.18), value: on)
                }
                .buttonStyle(GrPress(scale: 0.97))
                .disabled(!enabled(item))
                .opacity(enabled(item) ? 1 : 0.4)
            }
        }
        .background(alignment: .top) {
            if let index {
                Capsule()
                    .fill(Color.white)
                    .frame(height: rowHeight)
                    .offset(y: CGFloat(index) * (rowHeight + spacing))
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
            }
        }
        .animation(Gr.spring, value: index)
    }
}

struct GrSegmented: View {
    let options: [String]
    let selected: Int
    var height: CGFloat = 30
    var fill: (Int) -> Color = { _ in .white }
    let onPick: (Int) -> Void

    var body: some View {
        GeometryReader { g in
            let w = (g.size.width - 4) / CGFloat(max(options.count, 1))
            ZStack(alignment: .leading) {
                if options.indices.contains(selected) {
                    Capsule()
                        .fill(fill(selected))
                        .frame(width: w, height: height - 4)
                        .offset(x: 2 + CGFloat(selected) * w)
                }
                HStack(spacing: 0) {
                    ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                        Button {
                            guard i != selected else { return }
                            onPick(i)
                        } label: {
                            Text(option.uppercased())
                                .font(Gr.mono(11))
                                .tracking(0.8)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .foregroundStyle(i == selected ? Gr.ink : Color(white: 0.81))
                                .frame(width: w, height: height - 4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(GrPress(scale: 0.94))
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(height: height)
            .background(Capsule().fill(Color(white: 0.055).opacity(0.6)))
        }
        .frame(height: height)
        .animation(Gr.spring, value: selected)
    }
}

struct GrStepper: View {
    let title: String
    let value: String
    let canDown: Bool
    let canUp: Bool
    var height: CGFloat = 36
    let onStep: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Text(title.uppercased())
                .font(Gr.mono(11, bold: false))
                .tracking(1)
                .foregroundStyle(Gr.dim)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 6)
            arrow("‹", enabled: canDown) { onStep(-1) }
            Text(value.uppercased())
                .font(Gr.mono(11))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 76)
                .contentTransition(.numericText())
                .animation(Gr.snap, value: value)
            arrow("›", enabled: canUp) { onStep(1) }
        }
        .padding(.horizontal, 10)
        .frame(height: height)
    }

    private func arrow(_ glyph: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(glyph)
                .font(Gr.mono(14))
                .frame(width: min(30, height - 4), height: min(30, height - 4))
                .background(Circle().fill(Color.white.opacity(enabled ? 0.12 : 0.04)))
                .foregroundStyle(enabled ? .white : Gr.faint)
                .contentShape(Circle())
        }
        .buttonStyle(GrPress(scale: 0.86))
        .disabled(!enabled)
        .accessibilityLabel(glyph == "‹" ? "Less" : "More")
    }
}

struct PaintSphere: View {
    let rgb: [Double]
    let selected: Bool
    var size: CGFloat = 28

    var body: some View {
        let c = Gr.rgb(rgb)
        Circle()
            .fill(
                RadialGradient(
                    stops: [
                        .init(color: .white, location: 0),
                        .init(color: c, location: 0.29),
                        .init(color: c, location: 0.48),
                        .init(color: .black.opacity(0.7), location: 1),
                    ],
                    center: UnitPoint(x: 0.35, y: 0.3),
                    startRadius: 0,
                    endRadius: size * 1.19
                )
            )
            .frame(width: size, height: size)
            .background {
                if selected {
                    Circle()
                        .fill(Color(white: 0.055).opacity(0.9))
                        .padding(-2.5)
                        .background(Circle().fill(Color.white).padding(-4.5))
                }
            }
            .shadow(color: .black.opacity(0.55), radius: selected ? 5 : 2, y: selected ? 7 : 3)
            .scaleEffect(selected ? 1.12 : 1)
            .offset(y: selected ? -3 : 0)
            .animation(Gr.spring, value: selected)
    }
}

struct RoundIcon: View {
    let systemName: String
    var size: CGFloat = 32
    var weight: Font.Weight = .bold

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: weight))
            .frame(width: size, height: size)
            .grGlass(size / 2)
            .contentShape(Circle())
    }
}
