import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class SketchStore {
    static let lengths = ["Short", "Medium", "Long"]
    static let lengthKm = [1.6, 2.4, 3.4]
    static let pointsPerChunk = 100
    static let maxChunks = 64

    private(set) var stroke: [CGPoint] = []
    private(set) var outline: [CGPoint] = []
    private(set) var crossings: [TrackCrossing] = []
    private(set) var ok = false
    private(set) var message = ""
    private(set) var error = false
    private(set) var waiting = false
    private(set) var saving = false
    private(set) var length = 1
    private(set) var defaultName = ""
    var name = ""

    @ObservationIgnored private let link: ControllerLink
    @ObservationIgnored private var sid = Int.random(in: 1000 ..< 900_000)
    @ObservationIgnored private var chunks: [[String: Any]] = []
    @ObservationIgnored private var sentAt = Date.distantPast
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private var lengthChanged = Date.distantPast

    init(link: ControllerLink) {
        self.link = link
    }

    var hasDrawing: Bool { !stroke.isEmpty }
    var canSave: Bool { ok && !waiting && !saving }

    func begin(name: String) {
        retry?.cancel()
        chunks = []
        stroke = []
        outline = []
        crossings = []
        ok = false
        message = ""
        error = false
        waiting = false
        saving = false
        self.name = name
    }

    func observe(_ state: MenuState) {
        if let len = state.sketchLength, Date().timeIntervalSince(lengthChanged) > 1.5, len != length {
            length = len
        }
        if !state.sketchName.isEmpty, state.sketchName != defaultName {
            defaultName = state.sketchName
        }
    }

    func draw(_ points: [CGPoint]) {
        stroke = points
        outline = []
        crossings = []
        ok = false
        error = false
        message = ""
    }

    func send(_ points: [CGPoint], canvas: CGSize) {
        guard points.count >= 8, canvas.width > 1, canvas.height > 1 else {
            // Drop the loop the computer still holds, or a later length change brings it back.
            clear()
            stroke = points
            error = true
            message = "Draw a longer loop."
            return
        }
        stroke = points
        sid += 1
        let thinned = Self.thin(points, limit: Self.pointsPerChunk * Self.maxChunks)
        let n = max(1, Int((Double(thinned.count) / Double(Self.pointsPerChunk)).rounded(.up)))
        chunks = (0..<n).map { k in
            let part = thinned[(k * Self.pointsPerChunk) ..< min((k + 1) * Self.pointsPerChunk, thinned.count)]
            let flat = part.flatMap { [Int($0.x.rounded()), Int($0.y.rounded())] }
            return ["op": "menu_sketch", "sid": sid, "k": k, "n": n, "w": Int(canvas.width.rounded()), "h": Int(canvas.height.rounded()), "p": flat]
        }
        waiting = true
        tries = 0
        transmit()
    }

    func setLength(_ i: Int) {
        guard !saving, Self.lengths.indices.contains(i), i != length else { return }
        length = i
        lengthChanged = Date()
        sendLength()
        guard !chunks.isEmpty else { return }
        waiting = true
        tries = 0
        retryLater()
    }

    func clear() {
        retry?.cancel()
        sid += 1
        chunks = []
        stroke = []
        outline = []
        crossings = []
        ok = false
        error = false
        message = ""
        waiting = false
        saving = false
        link.sendCommand(["op": "menu_sketch_clear"])
    }

    func save() {
        guard canSave else { return }
        saving = true
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        link.sendCommand(["op": "menu_sketch_save", "name": trimmed.isEmpty ? defaultName : trimmed])
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard let self, !Task.isCancelled, self.saving else { return }
            self.saving = false
        }
    }

    func receive(_ m: [String: Any]) {
        let replySid = (m["sid"] as? NSNumber)?.intValue ?? -1
        if m["saved"] == nil, replySid != sid { return }
        retry?.cancel()
        waiting = false
        if let saved = m["saved"] as? String {
            saving = false
            if !saved.isEmpty { return }
        }
        ok = m["ok"] as? Bool ?? false
        error = m["error"] as? Bool ?? false
        message = m["msg"] as? String ?? ""
        if let len = (m["len"] as? NSNumber)?.intValue, Date().timeIntervalSince(lengthChanged) > 1.5 || len == length {
            length = len
        }
        outline = TrackShape.points(m["outline"]).map { CGPoint(x: $0.x, y: $0.y) }
        crossings = TrackShape.crossings(m["cross"])
    }

    private func sendLength() {
        link.sendCommand(["op": "menu_sketch_length", "i": length])
    }

    private func transmit() {
        for chunk in chunks { link.sendCommand(chunk) }
        sentAt = Date()
        tries += 1
        retryLater()
    }

    private func retryLater() {
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.9))
            guard let self, !Task.isCancelled, self.waiting else { return }
            if self.tries < 4 {
                self.sendLength()
                self.transmit()
            } else {
                self.waiting = false
                self.error = true
                self.message = "No answer from the computer"
            }
        }
    }

    static func thin(_ points: [CGPoint], limit: Int) -> [CGPoint] {
        guard points.count > limit else { return points }
        return (0..<limit).map { points[$0 * points.count / limit] }
    }
}
