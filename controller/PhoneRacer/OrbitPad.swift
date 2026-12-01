import SwiftUI
import UIKit

struct OrbitPadFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

struct OrbitSurface: UIViewRepresentable {
    let pad: CGRect
    let onChange: (OrbitGesture) -> Void

    func makeUIView(context: Context) -> OrbitSurfaceView {
        OrbitSurfaceView(onChange: onChange)
    }

    func updateUIView(_ uiView: OrbitSurfaceView, context: Context) {
        uiView.pad = pad
        uiView.onChange = onChange
    }
}

struct OrbitGesture: Equatable {
    var held = false
    var glance = true
    var yaw: Float = 0
    var pitch: Float = 0
}

final class OrbitSurfaceView: UIView {
    static let radiansPerPoint: CGFloat = 0.009
    static let slideDeadZone: CGFloat = 14

    var pad: CGRect = .zero
    var onChange: (OrbitGesture) -> Void
    private var hold: UITouch?
    private var holdStart: CGPoint = .zero
    private var holdLast: CGPoint = .zero
    private var sliding = false
    private var drags: [ObjectIdentifier: CGPoint] = [:]
    private var state = OrbitGesture()

    init(onChange: @escaping (OrbitGesture) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError() }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        hold != nil || pad.contains(point)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if hold == nil, let first = touches.first(where: { pad.contains($0.location(in: self)) }) {
            let p = first.location(in: self)
            hold = first
            holdStart = p
            holdLast = p
            sliding = false
            drags.removeAll()
            state = OrbitGesture(held: true, glance: true, yaw: 0, pitch: 0)
        }
        guard hold != nil else { return }
        for touch in touches where touch !== hold {
            drags[ObjectIdentifier(touch)] = touch.location(in: self)
            state.glance = false
        }
        publish()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard hold != nil else { return }
        for touch in touches {
            let p = touch.location(in: self)
            if touch === hold {
                if !sliding && hypot(p.x - holdStart.x, p.y - holdStart.y) > Self.slideDeadZone {
                    sliding = true
                }
                if sliding { move(by: CGPoint(x: p.x - holdLast.x, y: p.y - holdLast.y)) }
                holdLast = p
            } else if let last = drags[ObjectIdentifier(touch)] {
                move(by: CGPoint(x: p.x - last.x, y: p.y - last.y))
                drags[ObjectIdentifier(touch)] = p
            }
        }
        publish()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        lift(touches)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { release() }
    }

    private func move(by d: CGPoint) {
        state.yaw += Float(d.x * Self.radiansPerPoint)
        state.pitch += Float(d.y * Self.radiansPerPoint)
    }

    private func lift(_ touches: Set<UITouch>) {
        for touch in touches {
            if touch === hold {
                release()
                return
            }
            drags.removeValue(forKey: ObjectIdentifier(touch))
        }
    }

    private func release() {
        guard hold != nil else { return }
        hold = nil
        drags.removeAll()
        state = OrbitGesture(held: false, glance: state.glance, yaw: 0, pitch: 0)
        publish()
    }

    private func publish() {
        onChange(state)
    }
}
