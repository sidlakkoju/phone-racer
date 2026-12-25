import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

struct LookAreaFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

struct LookUI: Equatable {
    var holding = false
    var locked = false
    var glancing = false
    var lockSliding = false
    var lockProgress: CGFloat = 0
}

struct OrbitGesture: Equatable {
    var held = false
    var glance = true
    var yaw: Float = 0
    var pitch: Float = 0
    var zoom: Float = 1
    var ui = LookUI()
}

struct OrbitSurface: UIViewRepresentable {
    let pad: CGRect
    let lockTarget: CGRect
    let viewArea: CGRect
    let stickArea: CGRect
    /// Changes when the app lets go of every control, which also ends a locked look.
    let resets: Int
    let onChange: (OrbitGesture) -> Void

    func makeUIView(context: Context) -> OrbitSurfaceView {
        OrbitSurfaceView(onChange: onChange)
    }

    func updateUIView(_ uiView: OrbitSurfaceView, context: Context) {
        uiView.pad = pad
        uiView.lockTarget = lockTarget
        uiView.viewArea = viewArea
        uiView.stickArea = stickArea
        uiView.onChange = onChange
        uiView.reset(resets)
    }
}

final class OrbitSurfaceView: UIView, UIGestureRecognizerDelegate {
    static let radiansPerPoint: CGFloat = 0.009
    static let slideDeadZone: CGFloat = 14
    static let lockDirection: CGFloat = 1.2
    static let zoomRange: ClosedRange<Float> = 0.125 ... 8

    private enum Slide {
        case none, glance, lock
    }

    var pad: CGRect = .zero
    var lockTarget: CGRect = .zero
    var viewArea: CGRect = .zero
    var stickArea: CGRect = .null
    var onChange: (OrbitGesture) -> Void
    private var hold: UITouch?
    private var holdStart: CGPoint = .zero
    private var holdLast: CGPoint = .zero
    private var slide = Slide.none
    private var unlockTouch: UITouch?
    private var state = OrbitGesture()
    private var resets = 0
    private let drag = ViewDragRecognizer(target: nil, action: nil)

    init(onChange: @escaping (OrbitGesture) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        drag.delegate = self
        drag.onMove = { [weak self] delta, scale in self?.dragged(by: delta, scale: scale) }
        drag.isActive = { [weak self] in self?.active ?? false }
    }

    required init?(coder: NSCoder) { fatalError() }

    private var padHitArea: CGRect { pad.insetBy(dx: -6, dy: -6) }

    private var active: Bool { hold != nil || state.ui.locked }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        padHitArea.contains(point)
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        window?.removeGestureRecognizer(drag)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window {
            window.addGestureRecognizer(drag)
        } else {
            release()
            if state.ui.locked { unlock() }
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let p = touch.location(in: self)
        return viewArea.contains(p) && !padHitArea.contains(p) && !stickArea.contains(p)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches where padHitArea.contains(touch.location(in: self)) {
            if state.ui.locked {
                if unlockTouch == nil { unlockTouch = touch }
            } else if hold == nil {
                let p = touch.location(in: self)
                hold = touch
                holdStart = p
                holdLast = p
                slide = .none
                state = OrbitGesture(held: true, glance: true, ui: LookUI(holding: true))
            }
        }
        TouchTime.during(touches, event) { publish() }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let hold, touches.contains(hold) else { return }
        let p = hold.location(in: self)
        switch slide {
        case .none:
            let dx = p.x - holdStart.x
            let dy = p.y - holdStart.y
            if hypot(dx, dy) > Self.slideDeadZone {
                slide = dy > 0 && dy > abs(dx) * Self.lockDirection ? .lock : .glance
                state.ui.glancing = slide == .glance
                state.ui.lockSliding = slide == .lock
            }
        case .glance:
            move(by: CGPoint(x: p.x - holdLast.x, y: p.y - holdLast.y))
        case .lock:
            let progress = (p.y - holdStart.y) / max(lockTarget.midY - holdStart.y, 1)
            state.ui.lockProgress = min(max(progress, 0), 1)
            if progress >= 1 || lockTarget.insetBy(dx: -10, dy: -10).contains(p) {
                latchLock()
                return
            }
        }
        holdLast = p
        TouchTime.during(touches, event) { publish() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        TouchTime.during(touches, event) { lift(touches, cancelled: false) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        TouchTime.during(touches, event) { lift(touches, cancelled: true) }
    }

    private func dragged(by delta: CGPoint, scale: CGFloat) {
        guard active else { return }
        move(by: delta)
        state.zoom = min(max(state.zoom * Float(scale), Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        if hold != nil { state.glance = false }
        publish()
    }

    private func move(by d: CGPoint) {
        state.yaw += Float(d.x * Self.radiansPerPoint)
        state.pitch += Float(d.y * Self.radiansPerPoint)
    }

    /// Drops the look without publishing: the caller has already told the game.
    func reset(_ count: Int) {
        guard count != resets else { return }
        resets = count
        hold = nil
        unlockTouch = nil
        slide = .none
        state = OrbitGesture()
    }

    private func latchLock() {
        hold = nil
        slide = .none
        state.held = true
        state.glance = false
        state.ui = LookUI(locked: true)
        publish()
    }

    private func unlock() {
        unlockTouch = nil
        state = OrbitGesture(held: false, glance: false, ui: LookUI())
        publish()
    }

    private func lift(_ touches: Set<UITouch>, cancelled: Bool) {
        for touch in touches {
            if touch === hold {
                release()
            } else if touch === unlockTouch {
                unlockTouch = nil
                if !cancelled && pad.insetBy(dx: -24, dy: -24).contains(touch.location(in: self)) {
                    unlock()
                }
            }
        }
    }

    private func release() {
        guard hold != nil else { return }
        hold = nil
        slide = .none
        guard !state.ui.locked else { return }
        state = OrbitGesture(held: false, glance: state.glance, ui: LookUI())
        publish()
    }

    private func publish() {
        onChange(state)
    }
}

final class ViewDragRecognizer: UIGestureRecognizer {
    static let startDistance: CGFloat = 8
    static let startScale: CGFloat = 0.06

    var onMove: ((CGPoint, CGFloat) -> Void)?
    var isActive: () -> Bool = { false }
    private var points: [ObjectIdentifier: CGPoint] = [:]
    private var travel: CGFloat = 0
    private var pendingMove: CGPoint = .zero
    private var pendingScale: CGFloat = 1

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            points[ObjectIdentifier(touch)] = touch.location(in: view)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        let before = metrics()
        for touch in touches where points[ObjectIdentifier(touch)] != nil {
            points[ObjectIdentifier(touch)] = touch.location(in: view)
        }
        let after = metrics()
        let move = CGPoint(x: after.center.x - before.center.x, y: after.center.y - before.center.y)
        let scale = points.count >= 2 && before.spread > 4 && after.spread > 4 ? after.spread / before.spread : 1
        switch state {
        case .possible:
            guard isActive() else { return }
            pendingMove.x += move.x
            pendingMove.y += move.y
            pendingScale *= scale
            travel += hypot(move.x, move.y)
            if travel > Self.startDistance || abs(log(pendingScale)) > Self.startScale {
                state = .began
                onMove?(pendingMove, pendingScale)
            }
        case .began, .changed:
            state = .changed
            TouchTime.during(touches, event) { onMove?(move, scale) }
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches)
    }

    override func reset() {
        super.reset()
        points.removeAll()
        travel = 0
        pendingMove = .zero
        pendingScale = 1
    }

    private func lift(_ touches: Set<UITouch>) {
        for touch in touches {
            points.removeValue(forKey: ObjectIdentifier(touch))
        }
        guard points.isEmpty else { return }
        state = state == .began || state == .changed ? .ended : .failed
    }

    private func metrics() -> (center: CGPoint, spread: CGFloat) {
        guard !points.isEmpty else { return (.zero, 0) }
        var c = CGPoint.zero
        for p in points.values {
            c.x += p.x
            c.y += p.y
        }
        c.x /= CGFloat(points.count)
        c.y /= CGFloat(points.count)
        var spread: CGFloat = 0
        for p in points.values {
            spread += hypot(p.x - c.x, p.y - c.y)
        }
        return (c, spread / CGFloat(points.count))
    }
}
