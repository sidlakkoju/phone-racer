import SwiftUI

enum TuningStyle {
    static let amber = Color(red: 1, green: 0.76, blue: 0.28)
    static let card = Color.white.opacity(0.06)
    static let rowOn = Color.white.opacity(0.12)
    static let background = Color(white: 0.05)
}

struct TuningView: View {
    let store: TuningStore
    var onDone: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var category = ""
    @State private var query = ""
    @State private var searchOpen = false
    @State private var changedOnly = false
    @State private var confirmingReset = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider().overlay(MenuStyle.line)
            if store.rows.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Waiting for the Mac…")
                        .foregroundStyle(.secondary)
                    Button("Retry") { store.refresh() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    rail
                        .frame(width: 214)
                        .background(Color.black.opacity(0.3))
                    pane
                }
            }
        }
        .background(TuningStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .alert("Reset everything?", isPresented: $confirmingReset) {
            Button("Reset all", role: .destructive) { store.resetAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every setting in every section goes back to its default. Nothing is written to disk until you save.")
        }
        .onAppear { store.refresh() }
        .onChange(of: store.categories) { _, cats in
            if !cats.contains(category) { category = cats.first ?? "" }
        }
    }

    private var current: String {
        store.categories.contains(category) ? category : (store.categories.first ?? "")
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button("Done") {
                if let onDone { onDone() } else { dismiss() }
            }
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            if searchOpen {
                searchField
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("TUNING")
                        .font(.system(size: 17, weight: .heavy))
                        .tracking(1.2)
                    if !store.carName.isEmpty {
                        Text(store.carName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(MenuStyle.dim)
                            .lineLimit(1)
                    }
                    if store.unsaved {
                        Text("not saved")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(TuningStyle.amber)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                Button {
                    searchOpen = true
                    searchFocused = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 34, height: 30)
                        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search")
            }
            changedChip
            Menu {
                Button("Start race") { store.go(to: "race") }
                Button("Go to track") { store.go(to: "track") }
            } label: {
                Image(systemName: "location")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 34, height: 30)
                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .foregroundStyle(.white)
            }
            .accessibilityLabel("Teleport")
            Button {
                store.save()
            } label: {
                Text("Save")
                    .font(.system(size: 15, weight: .heavy))
                    .padding(.horizontal, 18)
                    .frame(height: 30)
                    .background(MenuStyle.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(store.rows.isEmpty)
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(MenuStyle.dim)
            TextField("Search settings", text: $query)
                .font(.system(size: 14, weight: .semibold))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
            Button {
                query = ""
                searchOpen = false
                searchFocused = false
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(MenuStyle.dim)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close search")
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var changedChip: some View {
        Button {
            changedOnly.toggle()
        } label: {
            Text("Changed only · \(store.changedCount)")
                .font(.system(size: 13, weight: .heavy).monospacedDigit())
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(changedOnly ? TuningStyle.amber : Color.white.opacity(0.1), in: Capsule())
                .foregroundStyle(changedOnly ? .black : (store.changedCount > 0 ? TuningStyle.amber : MenuStyle.dim))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(changedOnly ? .isSelected : [])
    }

    private var rail: some View {
        VStack(spacing: 6) {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.categories, id: \.self) { name in
                        CategoryRow(
                            name: name,
                            changed: store.changedCount(in: name),
                            selected: query.isEmpty && name == current
                        ) {
                            category = name
                            query = ""
                            searchOpen = false
                            searchFocused = false
                        }
                    }
                }
                .padding(.top, 8)
            }
            .scrollIndicators(.hidden)
            Button {
                searchFocused = false
                confirmingReset = true
            } label: {
                Text("Reset everything…")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(MenuStyle.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
    }

    private var visibleRows: [TuningRow] {
        let source = query.isEmpty ? store.rows(in: current) : store.rows.filter { $0.matches(query) }
        return changedOnly ? source.filter(\.changed) : source
    }

    private var paneTitle: String {
        if !query.isEmpty { return "RESULTS FOR “\(query.uppercased())” · \(visibleRows.count)" }
        let count = store.rows(in: current).count
        return "\(current.uppercased()) · \(count) \(count == 1 ? "SETTING" : "SETTINGS")"
    }

    private var pane: some View {
        let rows = visibleRows
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(paneTitle)
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(1.1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                if query.isEmpty {
                    let n = store.changedCount(in: current)
                    Button {
                        store.resetSection(current)
                    } label: {
                        Text("Reset section")
                            .font(.system(size: 12, weight: .heavy))
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(Color.white.opacity(n > 0 ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .foregroundStyle(n > 0 ? .white : MenuStyle.dim)
                    }
                    .buttonStyle(.plain)
                    .disabled(n == 0)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            if rows.isEmpty {
                VStack(spacing: 6) {
                    Text(emptyTitle)
                        .font(.system(size: 15, weight: .heavy))
                    Text(changedOnly ? "Turn off “Changed only” to see every setting." : "Try another word.")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MenuStyle.dim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(sections(rows), id: \.title) { section in
                            if !section.title.isEmpty {
                                Text(section.title.uppercased())
                                    .font(.system(size: 10, weight: .heavy))
                                    .tracking(1.3)
                                    .foregroundStyle(MenuStyle.accent)
                                    .padding(.top, 6)
                                    .padding(.leading, 4)
                            }
                            ForEach(section.rows) { row in
                                TuningCard(row: row, store: store)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
                .scrollDismissesKeyboard(.immediately)
                .id(query.isEmpty ? current : "search")
            }
            if !store.status.isEmpty {
                Text(store.status)
                    .font(.footnote.bold())
                    .foregroundStyle(store.status.hasPrefix("Save failed") ? MenuStyle.accent : .green)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            }
        }
    }

    private var emptyTitle: String {
        if !query.isEmpty { return "Nothing matches “\(query)”" }
        return changedOnly ? "Nothing changed in \(current)" : "No settings"
    }

    private func sections(_ rows: [TuningRow]) -> [(title: String, rows: [TuningRow])] {
        var result: [(title: String, rows: [TuningRow])] = []
        let searching = !query.isEmpty
        let multi = searching || store.groups(in: current).count > 1
        for row in rows {
            let title = multi ? (searching ? "\(row.category) · \(row.group)" : row.group) : ""
            if let last = result.indices.last, result[last].title == title {
                result[last].rows.append(row)
            } else {
                result.append((title, [row]))
            }
        }
        return result
    }
}

struct CategoryRow: View {
    let name: String
    let changed: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Capsule()
                    .fill(selected ? MenuStyle.accent : .clear)
                    .frame(width: 4, height: 24)
                Text(name)
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(selected ? .white : .white.opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if changed > 0 {
                    Text("\(changed)")
                        .font(.system(size: 12, weight: .heavy).monospacedDigit())
                        .foregroundStyle(TuningStyle.amber)
                }
            }
            .padding(.vertical, 8)
            .padding(.trailing, 10)
            .background(selected ? TuningStyle.rowOn : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(changed > 0 ? "\(name), \(changed) changed" : name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct TuningCard: View {
    let row: TuningRow
    let store: TuningStore

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.label)
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(row.changed ? TuningStyle.amber : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(row.formatted)
                        .font(.system(size: 16, weight: .heavy).monospacedDigit())
                        .foregroundStyle(row.changed ? TuningStyle.amber : .white)
                    if !row.unit.isEmpty {
                        Text(row.unit)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(MenuStyle.dim)
                    }
                }
                .lineLimit(1)
                if row.changed {
                    Button {
                        store.reset(row.id)
                    } label: {
                        Text("↺ \(row.defaultText)")
                            .font(.system(size: 12, weight: .heavy).monospacedDigit())
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(TuningStyle.amber.opacity(0.2), in: Capsule())
                            .foregroundStyle(TuningStyle.amber)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Reset \(row.label) to \(row.defaultText)")
                }
            }
            if !row.help.isEmpty {
                Text(row.help)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MenuStyle.dim)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if row.isToggle {
                Toggle(isOn: Binding(
                    get: { row.value > 0.5 },
                    set: { store.set(row.id, $0 ? 1 : 0, final: true) }
                )) {
                    Text(row.formatted)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(MenuStyle.dim)
                }
                .tint(MenuStyle.accent)
                .accessibilityLabel(row.label)
            } else {
                HStack(spacing: 10) {
                    stepButton("minus", -1, enabled: row.value > row.min + row.step * 0.01)
                    TuningSlider(row: row, store: store)
                    stepButton("plus", 1, enabled: row.value < row.max - row.step * 0.01)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(TuningStyle.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background(row.changed ? TuningStyle.amber.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(row.changed ? TuningStyle.amber.opacity(0.35) : .clear)
        )
    }

    private func stepButton(_ icon: String, _ direction: Double, enabled: Bool) -> some View {
        Button {
            store.nudge(row.id, by: direction)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .heavy))
                .frame(width: 32, height: 28)
                .background(Color.white.opacity(enabled ? 0.12 : 0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .foregroundStyle(enabled ? .white : MenuStyle.dim)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("\(direction < 0 ? "Decrease" : "Increase") \(row.label)")
    }
}

struct TuningSlider: View {
    let row: TuningRow
    let store: TuningStore

    private var span: Double { max(row.max - row.min, 1e-9) }

    private func fraction(_ v: Double) -> CGFloat {
        CGFloat(min(max((v - row.min) / span, 0), 1))
    }

    private func value(at x: CGFloat, width: CGFloat) -> Double {
        let t = Double(min(max(x / max(width, 1), 0), 1))
        let raw = row.min + t * span
        let snapped = row.min + ((raw - row.min) / row.step).rounded() * row.step
        return min(max(snapped, row.min), row.max)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let zero = row.min < 0 && row.max > 0 ? fraction(0) : 0
            let t = fraction(row.value)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 5)
                Capsule()
                    .fill(MenuStyle.accent)
                    .frame(width: abs(t - zero) * w, height: 5)
                    .offset(x: min(t, zero) * w)
                Rectangle()
                    .fill(Color.white.opacity(0.65))
                    .frame(width: 2, height: 15)
                    .offset(x: fraction(row.defaultValue) * w - 1)
                Circle()
                    .fill(.white)
                    .frame(width: 20, height: 20)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .offset(x: t * w - 10)
            }
            .frame(width: w, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        store.editing = row.id
                        store.set(row.id, value(at: g.location.x, width: w), final: false)
                    }
                    .onEnded { g in
                        store.set(row.id, value(at: g.location.x, width: w), final: true)
                        store.editing = nil
                    }
            )
        }
        .frame(height: 28)
        .padding(.horizontal, 10)
        .accessibilityElement()
        .accessibilityLabel(row.label)
        .accessibilityValue("\(row.formatted) \(row.unit)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: store.nudge(row.id, by: 1)
            case .decrement: store.nudge(row.id, by: -1)
            @unknown default: break
            }
        }
    }
}
