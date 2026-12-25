import SwiftUI
import UIKit

struct HoldPad: UIViewRepresentable {
    let onChange: (Bool) -> Void

    func makeUIView(context: Context) -> HoldPadView {
        HoldPadView(onChange: onChange)
    }

    func updateUIView(_ uiView: HoldPadView, context: Context) {
        uiView.onChange = onChange
    }
}

final class HoldPadView: UIView {
    var onChange: (Bool) -> Void
    private var active = Set<UITouch>()

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError() }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let wasIdle = active.isEmpty
        active.formUnion(touches)
        if wasIdle { TouchTime.during(touches, event) { onChange(true) } }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        TouchTime.during(touches, event) { lift(touches) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        TouchTime.during(touches, event) { lift(touches) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { release() }
    }

    func release() {
        guard !active.isEmpty else { return }
        active.removeAll()
        onChange(false)
    }

    private func lift(_ touches: Set<UITouch>) {
        guard !active.isEmpty else { return }
        active.subtract(touches)
        if active.isEmpty { onChange(false) }
    }
}
