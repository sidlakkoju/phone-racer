import UIKit

enum TouchTime {
    private(set) static var current: TimeInterval?

    static func during(_ touches: Set<UITouch>, _ event: UIEvent?, _ body: () -> Void) {
        current = touches.map { newest($0, event).timestamp }.max()
        body()
        current = nil
    }

    static func newest(_ touch: UITouch, _ event: UIEvent?) -> UITouch {
        event?.coalescedTouches(for: touch)?.last ?? touch
    }
}

@MainActor
final class DriveUpdates {
    static let restAfter: TimeInterval = 5

    private let link: UIUpdateLink
    private var held = false
    private var lastTouch = 0.0

    init(view: UIView) {
        link = UIUpdateLink(view: view)
        link.requiresContinuousUpdates = true
        link.wantsLowLatencyEventDispatch = true
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.addAction { [weak self] _, _ in self?.restIfIdle() }
    }

    func touched(holding: Bool) {
        held = holding
        lastTouch = CACurrentMediaTime()
        link.isEnabled = true
    }

    func stop() {
        link.isEnabled = false
    }

    private func restIfIdle() {
        if !held, CACurrentMediaTime() - lastTouch > Self.restAfter { stop() }
    }
}
