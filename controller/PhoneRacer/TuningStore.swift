import Foundation
import Observation

struct TuningRow: Identifiable {
    let id: Int
    let group: String
    let name: String
    let step: Double
    let min: Double
    let max: Double
    let defaultValue: Double
    let isToggle: Bool
    var value: Double

    var label: String { name.replacingOccurrences(of: "_", with: " ") }
    var changed: Bool { abs(value - defaultValue) > step * 0.05 }

    var formatted: String {
        if isToggle { return value > 0.5 ? "on" : "off" }
        if step >= 1 { return String(format: "%.0f", value) }
        if step >= 0.05 { return String(format: "%.2f", value) }
        return String(format: "%.3f", value)
    }
}

@MainActor
@Observable
final class TuningStore {
    var rows: [TuningRow] = []
    var status = ""
    var editing: Int?

    @ObservationIgnored private let link: ControllerLink
    @ObservationIgnored private var lastSent: [Int: Date] = [:]

    init(link: ControllerLink) {
        self.link = link
        link.onTuning = { [weak self] data in
            Task { @MainActor in self?.apply(data) }
        }
    }

    var groups: [(name: String, rows: [TuningRow])] {
        var result: [(name: String, rows: [TuningRow])] = []
        for row in rows {
            if let last = result.indices.last, result[last].name == row.group {
                result[last].rows.append(row)
            } else {
                result.append((row.group, [row]))
            }
        }
        return result
    }

    func refresh() {
        link.sendCommand(["op": "schema"])
    }

    func set(_ index: Int, _ value: Double, final: Bool) {
        guard rows.indices.contains(index) else { return }
        rows[index].value = value
        let now = Date()
        if final || now.timeIntervalSince(lastSent[index] ?? .distantPast) > 0.05 {
            lastSent[index] = now
            link.sendCommand(["op": "set", "i": index, "v": value])
        }
    }

    func nudge(_ index: Int, by direction: Double) {
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        let next = min(max(row.value + direction * row.step, row.min), row.max)
        set(index, next, final: true)
    }

    func reset(_ index: Int) {
        link.sendCommand(["op": "default", "i": index])
    }

    func resetAll() {
        link.sendCommand(["op": "defaults"])
    }

    func save() {
        link.sendCommand(["op": "save"])
    }

    func go(to place: String) {
        link.sendCommand(["op": "goto", "to": place])
    }

    private func apply(_ data: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if message["t"] as? String == "schema", let schema = message["rows"] as? [[String: Any]] {
            rows = schema.enumerated().map { index, row in
                TuningRow(
                    id: index,
                    group: row["g"] as? String ?? "",
                    name: row["n"] as? String ?? "",
                    step: (row["s"] as? NSNumber)?.doubleValue ?? 1,
                    min: (row["min"] as? NSNumber)?.doubleValue ?? 0,
                    max: (row["max"] as? NSNumber)?.doubleValue ?? 1,
                    defaultValue: (row["d"] as? NSNumber)?.doubleValue ?? 0,
                    isToggle: row["b"] as? Bool ?? false,
                    value: 0
                )
            }
        }
        if let values = message["v"] as? [NSNumber] {
            for (index, value) in values.enumerated() where rows.indices.contains(index) && index != editing {
                rows[index].value = value.doubleValue
            }
        }
        status = message["status"] as? String ?? ""
    }
}
