import SwiftUI
import UIKit

struct PedalStrip: UIViewRepresentable {
    enum Kind {
        case brake, throttle

        var color: UIColor {
            switch self {
            case .brake: return UIColor(red: 0.95, green: 0.33, blue: 0.3, alpha: 1)
            case .throttle: return UIColor(red: 0.3, green: 0.85, blue: 0.48, alpha: 1)
            }
        }

        var title: String {
            switch self {
            case .brake: return "BRAKE"
            case .throttle: return "THROTTLE"
            }
        }
    }

    let kind: Kind
    let onChange: (Float) -> Void

    func makeUIView(context: Context) -> PedalStripView {
        PedalStripView(kind: kind, onChange: onChange)
    }

    func updateUIView(_ uiView: PedalStripView, context: Context) {}
}

final class PedalStripView: UIView {
    private let onChange: (Float) -> Void
    private let fill = CALayer()
    private let track = CALayer()
    private let label = UILabel()
    private var active = Set<UITouch>()
    private var value: Float = 0

    init(kind: PedalStrip.Kind, onChange: @escaping (Float) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        track.backgroundColor = UIColor(white: 1, alpha: 0.06).cgColor
        track.cornerRadius = 22
        track.masksToBounds = true
        fill.backgroundColor = kind.color.withAlphaComponent(0.85).cgColor
        layer.addSublayer(track)
        track.addSublayer(fill)
        label.text = kind.title
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = UIColor(white: 1, alpha: 0.5)
        label.textAlignment = .center
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    static let fullTravel: CGFloat = 0.75
    static let restZone: CGFloat = 0.1

    private var travel: CGRect {
        let bottom = bounds.maxY - bounds.height * Self.restZone
        let top = bounds.maxY - bounds.height * Self.fullTravel
        return CGRect(x: bounds.minX, y: top, width: bounds.width, height: bottom - top)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = travel.insetBy(dx: 16, dy: 0)
        label.frame = CGRect(x: 0, y: travel.maxY + 8, width: bounds.width, height: 24)
        layoutFill()
        CATransaction.commit()
    }

    private func layoutFill() {
        let h = track.bounds.height * CGFloat(value)
        fill.frame = CGRect(x: 0, y: track.bounds.height - h, width: track.bounds.width, height: h)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        active.formUnion(touches)
        update()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        update()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        active.subtract(touches)
        update()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        active.subtract(touches)
        update()
    }

    private func update() {
        let range = travel
        var next: CGFloat = 0
        for touch in active {
            let y = touch.location(in: self).y
            next = max(next, (range.maxY - y) / range.height)
        }
        value = Float(min(max(next, 0), 1))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutFill()
        CATransaction.commit()
        onChange(value)
    }
}
