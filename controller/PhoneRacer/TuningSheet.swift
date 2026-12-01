import SwiftUI

struct TuningSheet: View {
    let store: TuningStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if store.rows.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Waiting for the Mac…")
                            .foregroundStyle(.secondary)
                        Button("Retry") { store.refresh() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(store.groups, id: \.name) { group in
                            Section(group.name) {
                                ForEach(group.rows) { row in
                                    TuningRowView(row: row, store: store)
                                }
                            }
                        }
                        Section {
                            Button("Reset everything to default", role: .destructive) { store.resetAll() }
                        } footer: {
                            Text("Changes apply live. Swipe a row left to restore its default. Save writes them to the Mac.")
                        }
                    }
                    .safeAreaInset(edge: .bottom) {
                        if !store.status.isEmpty {
                            Text(store.status)
                                .font(.footnote.bold())
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(.green.opacity(0.25), in: Capsule())
                                .padding(.bottom, 8)
                        }
                    }
                }
            }
            .navigationTitle("Tuning")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Button("Start race") { store.go(to: "race") }
                        Button("Go to track") { store.go(to: "track") }
                        Button("Go to test ground") { store.go(to: "ground") }
                    } label: {
                        Label("Teleport", systemImage: "location")
                    }
                    Button("Save") { store.save() }
                        .bold()
                }
            }
        }
        .onAppear { store.refresh() }
    }
}

struct TuningRowView: View {
    let row: TuningRow
    let store: TuningStore

    var body: some View {
        Group {
            if row.isToggle {
                Toggle(isOn: Binding(
                    get: { row.value > 0.5 },
                    set: { store.set(row.id, $0 ? 1 : 0, final: true) }
                )) {
                    label
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        label
                        Spacer()
                        Text(row.formatted)
                            .font(.body.monospacedDigit())
                            .foregroundStyle(row.changed ? .orange : .primary)
                            .lineLimit(1)
                            .fixedSize()
                        stepButton("minus", -1)
                        stepButton("plus", 1)
                    }
                    Slider(
                        value: Binding(
                            get: { row.value },
                            set: { store.set(row.id, $0, final: false) }
                        ),
                        in: row.min...row.max,
                        step: row.step,
                        onEditingChanged: { active in
                            store.editing = active ? row.id : nil
                            if !active { store.set(row.id, row.value, final: true) }
                        }
                    )
                }
            }
        }
        .swipeActions {
            Button("Default") { store.reset(row.id) }
                .tint(.blue)
        }
    }

    private var label: some View {
        Text(row.label)
            .foregroundStyle(row.changed ? .orange : .primary)
            .lineLimit(2)
            .minimumScaleFactor(0.85)
    }

    private func stepButton(_ icon: String, _ direction: Double) -> some View {
        Button {
            store.nudge(row.id, by: direction)
        } label: {
            Image(systemName: icon)
                .frame(width: 32, height: 28)
        }
        .buttonStyle(.bordered)
    }
}
