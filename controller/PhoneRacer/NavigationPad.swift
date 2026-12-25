import SwiftUI

/// The game owns focus and selection. The phone only needs to know which
/// panel is active so it can offer the right shortcuts.
struct NavigationPad: View {
    let panel: String
    let store: MenuStore
    let roadster: Bool
    let link: ControllerLink
    let haptics: HapticsPlayer
    let onSettings: () -> Void
    let onRewind: (Bool) -> Void
    @State private var naming = false
    @State private var name = ""

    private func startNaming() {
        name = store.track?.name ?? ""
        naming = true
    }

    private func send(_ action: String) {
        haptics.tap()
        link.sendCommand(["op": "menu_nav", "panel": panel, "action": action])
    }

    var body: some View {
        GeometryReader { geo in
            let unit = min(90, geo.size.height / 3.4, geo.size.width / 8)
            HStack {
                VStack(spacing: 4) {
                    arrow("up", unit)
                    HStack(spacing: 4) {
                        arrow("left", unit)
                        Image(systemName: "dpad.fill")
                            .font(.system(size: unit * 0.35))
                            .foregroundStyle(Gr.faint)
                            .frame(width: unit, height: unit)
                            .accessibilityHidden(true)
                        arrow("right", unit)
                    }
                    arrow("down", unit)
                }
                Spacer()
                VStack(spacing: 8) {
                    Button(action: onSettings) {
                        Image(systemName: "iphone.gen3")
                            .font(.title2)
                            .frame(width: 48, height: 44)
                    }
                    .accessibilityLabel("Controller settings")
                    shortcuts
                }
                .font(Gr.title(15))
                .foregroundStyle(Gr.soft)
                Spacer()
                VStack(spacing: 12) {
                    Button {
                        if panel == "rename" { startNaming() } else { send("select") }
                    } label: {
                        Text(["layout", "tuning"].contains(panel) ? "Save" : panel == "rename" ? "Type" : "Select")
                            .font(Gr.display(24))
                            .frame(width: unit * 2.2, height: unit * 1.35)
                            .foregroundStyle(Gr.ink)
                            .background(Gr.amber, in: RoundedRectangle(cornerRadius: 18))
                    }
                    Button { send("back") } label: {
                        Text(panel == "pause" ? "Resume" : "Back")
                            .font(Gr.display(18))
                            .frame(width: unit * 2.2, height: unit)
                            .background(Gr.tile, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 16)
        .foregroundStyle(.white)
        .buttonStyle(GrPress())
        // The game asks for a name, and the phone is the keyboard.
        .onChange(of: panel, initial: true) { _, next in
            if next == "rename" { startNaming() } else { naming = false }
        }
        .alert("Rename track", isPresented: $naming) {
            TextField("Track name", text: $name)
                .textInputAutocapitalization(.words)
            Button("Save") { store.renameTrack(store.state.track, to: name) }
            Button("Cancel", role: .cancel) { send("back") }
        }
    }

    private func arrow(_ direction: String, _ size: CGFloat) -> some View {
        Button { send(direction) } label: {
            Image(systemName: "chevron." + direction)
                .font(.system(size: size * 0.34, weight: .bold))
                .frame(width: size, height: size)
                .background(Gr.tile, in: RoundedRectangle(cornerRadius: 14))
        }
        .accessibilityLabel(Text(direction.capitalized))
        .buttonRepeatBehavior(.enabled)
    }

    private func shortcut(_ label: String, _ action: String) -> some View {
        Button { send(action) } label: {
            Text(label)
                .frame(minWidth: 96, minHeight: 44)
                .background(Gr.well, in: Capsule())
        }
    }

    @ViewBuilder private var shortcuts: some View {
        switch panel {
        case "car":
            shortcut("Settings", "settings")
            shortcut("Lineup", "lineup")
            shortcut("Wheels", "rims")
            shortcut("Tune", "tune")
        case "track":
            shortcut("Settings", "settings")
            if store.track?.drawn == true {
                shortcut("Rename", "rename")
                shortcut("Delete", "delete")
            }
        case "mode":
            shortcut("Settings", "settings")
        case "rims":
            shortcut("View", "view")
            shortcut("Brakes", "brakes")
            shortcut("Color", "color")
        case "tuning":
            shortcut("Category", "category")
            shortcut("Reset", "reset")
        case "layout":
            shortcut("Next", "next")
            shortcut("Larger", "plus")
            shortcut("Smaller", "minus")
            shortcut("Reset", "reset")
        case "pause":
            Label("Rewind", systemImage: "backward.fill")
                .frame(minHeight: 48)
                .overlay { HoldPad { onRewind($0) } }
            if roadster { shortcut("Display", "display") }
        default:
            EmptyView()
        }
    }
}
