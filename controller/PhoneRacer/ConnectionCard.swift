import SwiftUI

struct ConnectionCard: View {
    let link: ControllerLink
    let canReconnect: Bool
    let haptics: HapticsPlayer
    let onReconnect: () -> Void
    let onPair: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)
                .accessibilityHidden(true)
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                card(link.snapshot())
            }
        }
    }

    private func card(_ s: LinkSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Circle()
                    .fill(s.linked ? Gr.green : Gr.amber)
                    .frame(width: 9, height: 9)
                Text(s.linked ? "CONNECTED" : s.state.uppercased())
                    .font(Gr.display(19))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 8)
                Button {
                    haptics.tap()
                    onClose()
                } label: {
                    RoundIcon(systemName: "xmark", size: 32)
                }
                .buttonStyle(GrPress(scale: 0.88))
                .accessibilityLabel("Close")
            }
            if s.linked {
                VStack(spacing: 8) {
                    let kind = link.linkName
                    row("CONNECTION", kind ?? "BROWSER")
                    if kind == nil || kind == LinkKind.lan.title {
                        row("COMPUTER", s.address.uppercased())
                    }
                    row("ROUND TRIP", String(format: "%.1f MS", s.rttP50Ms))
                }
            }
            HStack(spacing: 10) {
                if s.linked || !s.disconnected && s.state != "Not paired" {
                    action("DISCONNECT", primary: true) { link.disconnect() }
                } else if canReconnect {
                    action("RECONNECT", primary: true, run: onReconnect)
                }
                if !s.linked {
                    action("SCAN CODE", primary: !canReconnect, run: onPair)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(width: 360)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(white: 0.118)))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Gr.hairline))
        .animation(Gr.spring, value: s.linked)
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(name).foregroundStyle(Gr.dim).fixedSize()
            Spacer(minLength: 8)
            Text(value).lineLimit(1).minimumScaleFactor(0.6)
        }
        .font(Gr.mono(12))
        .tracking(0.8)
    }

    private func action(_ title: String, primary: Bool, run: @escaping () -> Void) -> some View {
        Button {
            haptics.tap()
            run()
        } label: {
            Text(title)
                .font(Gr.display(15))
                .foregroundStyle(primary ? Gr.ink : .white)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(primary ? Gr.amber : Gr.tile))
                .contentShape(Rectangle())
        }
        .buttonStyle(GrPress(scale: 0.95))
    }
}
