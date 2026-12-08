import SwiftUI

struct SettingsSheet: View {
    let tuning: TuningStore
    let menuAvailable: Bool
    let onPair: () -> Void
    let onMainMenu: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        TuningView(store: tuning, onDone: { dismiss() })
                    } label: {
                        Label("Advanced tuning", systemImage: "slider.horizontal.3")
                    }
                } footer: {
                    Text("Live car, AI and world parameters on the Mac.")
                }
                Section("Mac") {
                    Button {
                        onPair()
                    } label: {
                        Label("Pair with a Mac", systemImage: "qrcode.viewfinder")
                    }
                    if menuAvailable {
                        Button {
                            onMainMenu()
                            dismiss()
                        } label: {
                            Label("Main menu", systemImage: "house")
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .bold()
                }
            }
        }
        .tint(MenuStyle.accent)
    }
}
