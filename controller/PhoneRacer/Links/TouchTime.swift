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
final class DriveUpdates: NSObject {
    static let restAfter: TimeInterval = 5

    private var link: CADisplayLink?
    private var held = false
    private var lastTouch = 0.0

    func touched(holding: Bool) {
        held = holding
        lastTouch = CACurrentMediaTime()
        guard link == nil else { return }
        let next = CADisplayLink(target: self, selector: #selector(restIfIdle))
        next.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        next.add(to: .main, forMode: .common)
        link = next
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func restIfIdle() {
        if !held, CACurrentMediaTime() - lastTouch > Self.restAfter { stop() }
    }
}
