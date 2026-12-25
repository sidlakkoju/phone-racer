import SwiftUI

struct DrawView: View {
    let store: MenuStore
    let sketch: SketchStore
    let haptics: HapticsPlayer
    let panelWidth: CGFloat
    var compact = false
    @State private var live: [CGPoint] = []
    @State private var reveal: CGFloat = 1
    @FocusState private var naming: Bool

    var body: some View {
        Group {
            if compact {
                VStack(spacing: 6) {
                    HStack {
                        BackButton {
                            haptics.tap()
                            store.go(to: "track")
                        }
                        GrSegmented(options: SketchStore.lengths, selected: sketch.length, height: 40) {
                            haptics.tap()
                            sketch.setLength($0)
                        }
                        .frame(maxWidth: 260)
                        Spacer(minLength: 0)
                        Button("Clear") { sketch.clear() }
                            .font(Gr.title(15))
                            .frame(minHeight: 44)
                            .disabled(!sketch.hasDrawing)
                        PrimaryButton(title: sketch.saving ? "Saving…" : "Save", enabled: sketch.canSave) {
                            haptics.tap()
                            sketch.save()
                        }
                    }
                    canvas
                        .disabled(sketch.saving)
                    status
                }
                .foregroundStyle(.white)
            } else {
                detailed
            }
        }
        .onChange(of: sketch.outline) { old, new in
            guard !new.isEmpty, old != new else { return }
            reveal = 0
            withAnimation(.easeOut(duration: 0.55)) { reveal = 1 }
            haptics.tap()
        }
    }

    private var detailed: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                panel
                Spacer(minLength: 0)
                HStack {
                    BackButton {
                        haptics.tap()
                        store.back()
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(width: min(panelWidth, 250))
            VStack(spacing: 10) {
                canvas
                HStack(spacing: 10) {
                    status
                    Spacer(minLength: 0)
                    PrimaryButton(title: sketch.saving ? "Saving…" : "Save track →", enabled: sketch.canSave) {
                        naming = false
                        haptics.tap()
                        sketch.save()
                    }
                }
            }
        }
        .padding(.top, 8)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("NEW TRACK")
                .font(Gr.mono(10))
                .tracking(1.4)
                .foregroundStyle(Gr.dim)
                .padding(.horizontal, 4)
            TextField(sketch.defaultName.isEmpty ? "Track name" : sketch.defaultName, text: Binding(get: { sketch.name }, set: { sketch.name = String($0.prefix(32)) }))
                .font(Gr.mono(13))
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
                .focused($naming)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Capsule().fill(Color.white.opacity(0.1)))
            Text("LENGTH")
                .font(Gr.mono(10))
                .tracking(1.4)
                .foregroundStyle(Gr.dim)
                .padding(.horizontal, 4)
                .padding(.top, 4)
            GrSegmented(options: SketchStore.lengths, selected: sketch.length) { i in
                haptics.tap()
                sketch.setLength(i)
            }
            Text(String(format: "%.1f KM", SketchStore.lengthKm[min(max(sketch.length, 0), SketchStore.lengthKm.count - 1)]))
                .font(Gr.mono(10))
                .foregroundStyle(Color(white: 0.8))
                .frame(maxWidth: .infinity)
                .contentTransition(.numericText())
                .animation(Gr.snap, value: sketch.length)
            Text("Where it crosses itself, one road goes over the other on a bridge or through a tunnel.")
                .font(Gr.title(11, heavy: false))
                .foregroundStyle(Color(white: 0.7))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
            Button {
                haptics.tap()
                live = []
                sketch.clear()
            } label: {
                Text("CLEAR")
                    .font(Gr.mono(11))
                    .tracking(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(Capsule().fill(Color.white.opacity(sketch.hasDrawing ? 0.12 : 0.05)))
                    .foregroundStyle(sketch.hasDrawing ? .white : Gr.faint)
            }
            .buttonStyle(GrPress())
            .disabled(!sketch.hasDrawing)
        }
        .padding(10)
        .grGlass(20, opacity: 0.72)
    }

    private var status: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
                .shadow(color: statusColor, radius: 4)
                .opacity(sketch.waiting ? 0.4 : 1)
                .animation(sketch.waiting ? .easeInOut(duration: 0.5).repeatForever() : .default, value: sketch.waiting)
            Text(statusText.uppercased())
                .font(Gr.mono(11))
                .tracking(0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(sketch.error ? Gr.red : .white)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 14)
        .frame(height: 34)
        .grGlass(17, opacity: 0.6)
        .animation(.easeOut(duration: 0.2), value: statusText)
    }

    private var statusText: String {
        if !live.isEmpty { return "Drawing…" }
        if sketch.waiting { return "Cleaning…" }
        if !sketch.message.isEmpty { return sketch.message.replacingOccurrences(of: "  ·  ", with: " · ") }
        return "Draw a loop on the grid"
    }

    private var statusColor: Color {
        if sketch.error { return Gr.red }
        if sketch.ok { return Gr.green }
        return Gr.amber
    }

    private var canvas: some View {
        GeometryReader { g in
            ZStack {
                Canvas { ctx, size in
                    let step: CGFloat = 24
                    var dots = Path()
                    var y = step / 2
                    while y < size.height {
                        var x = step / 2
                        while x < size.width {
                            dots.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                            x += step
                        }
                        y += step
                    }
                    ctx.fill(dots, with: .color(.white.opacity(0.16)))
                    let raw = live.isEmpty ? sketch.stroke : live
                    if raw.count > 1 {
                        var p = Path()
                        p.addLines(raw)
                        let faded = !live.isEmpty || sketch.outline.isEmpty
                        ctx.stroke(p, with: .color(.white.opacity(faded ? 0.85 : 0.22)), style: StrokeStyle(lineWidth: faded ? 4 : 2, lineCap: .round, lineJoin: .round))
                    }
                }
                if live.isEmpty, sketch.outline.count >= 3 {
                    CleanedOutline(points: sketch.outline, crossings: sketch.crossings, reveal: reveal)
                        .allowsHitTesting(false)
                }
                if sketch.stroke.isEmpty, live.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "scribble.variable")
                            .font(.system(size: 28, weight: .semibold))
                        Text("DRAW ONE CLOSED LOOP")
                            .font(Gr.mono(11))
                            .tracking(1.2)
                    }
                    .foregroundStyle(.white.opacity(0.45))
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { v in
                        if live.isEmpty {
                            naming = false
                            sketch.draw([])
                            live = [v.location]
                            return
                        }
                        let p = CGPoint(x: min(max(v.location.x, 0), g.size.width), y: min(max(v.location.y, 0), g.size.height))
                        if let last = live.last, hypot(p.x - last.x, p.y - last.y) >= 3 {
                            live.append(p)
                        }
                    }
                    .onEnded { _ in
                        let points = live
                        live = []
                        sketch.send(points, canvas: g.size)
                    }
            )
        }
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black.opacity(0.35)))
        .grGlass(22, opacity: 0.45)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .animation(.easeOut(duration: 0.2), value: sketch.stroke.isEmpty)
    }
}

struct CleanedOutline: View {
    let points: [CGPoint]
    let crossings: [TrackCrossing]
    let reveal: CGFloat

    var body: some View {
        let path = Path { p in
            guard let first = points.first else { return }
            p.move(to: first)
            for q in points.dropFirst() { p.addLine(to: q) }
            p.closeSubpath()
        }
        ZStack {
            path.trim(from: 0, to: reveal)
                .stroke(Color.black.opacity(0.5), style: StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round))
            path.trim(from: 0, to: reveal)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            if points.count >= 2 {
                let a = points[0]
                let b = points[1]
                let len = max(hypot(b.x - a.x, b.y - a.y), 0.001)
                let nx = -(b.y - a.y) / len * 8
                let ny = (b.x - a.x) / len * 8
                Path { p in
                    p.move(to: CGPoint(x: a.x + nx, y: a.y + ny))
                    p.addLine(to: CGPoint(x: a.x - nx, y: a.y - ny))
                }
                .stroke(Gr.red, style: StrokeStyle(lineWidth: 5))
            }
            ForEach(Array(crossings.enumerated()), id: \.offset) { _, c in
                VStack(spacing: 2) {
                    CrossingMark(tunnel: c.tunnel)
                        .scaleEffect(1.2)
                    Text(c.tunnel ? "TUNNEL" : "BRIDGE")
                        .font(Gr.mono(8))
                        .tracking(0.8)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.black.opacity(0.6)))
                }
                .scaleEffect(reveal >= 1 ? 1 : 0.4)
                .opacity(reveal >= 1 ? 1 : 0)
                .animation(Gr.spring, value: reveal >= 1)
                .position(x: c.x, y: c.y + 8)
            }
        }
    }
}
