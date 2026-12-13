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
    var category: String = ""
    var categoryOrder: Int?
    var title: String = ""
    var unit: String = ""
    var help: String = ""
    var scale: Double = 1
    var precision: Int?
    var value: Double

    var label: String { title.isEmpty ? Self.pretty(name) : title }
    var changed: Bool { abs(value - defaultValue) > step * 0.05 }
    var formatted: String { format(value) }
    var defaultText: String { format(defaultValue) }

    func format(_ v: Double) -> String {
        if isToggle { return v > 0.5 ? "On" : "Off" }
        let text = String(format: "%.\(precision ?? Self.decimals(step * scale))f", v * scale)
        if text.hasPrefix("-"), Double(text.dropFirst()) == 0 { return String(text.dropFirst()) }
        return text.replacingOccurrences(of: "-", with: "\u{2212}")
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return true }
        return [label, help, group, category, name].contains { $0.localizedCaseInsensitiveContains(q) }
    }

    static func decimals(_ displayStep: Double) -> Int {
        let x = abs(displayStep)
        for d in 0..<4 {
            let scaled = x * pow(10, Double(d))
            if abs(scaled - scaled.rounded()) < 1e-6 * Swift.max(1, scaled) { return d }
        }
        return 3
    }

    static func pretty(_ name: String) -> String {
        var base = name
        for suffix in ["_deg", "_kmh", "_rpm"] where base.hasSuffix(suffix) {
            base = String(base.dropLast(suffix.count))
        }
        let words = base.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    static func fallbackUnit(_ name: String) -> String {
        if name.hasSuffix("_deg") { return "\u{00B0}" }
        if name.hasSuffix("_kmh") { return "km/h" }
        if name.hasSuffix("_rpm") { return "rpm" }
        return ""
    }
}

@MainActor
@Observable
final class TuningStore {
    var rows: [TuningRow] = []
    var status = ""
    var carName = ""
    var unsaved = false
    var editing: Int?
    private var target: CatalogCar?

    func begin(car: CatalogCar?) {
        target = car
        rows = []
        pendingRows = []
        latestValues = [:]
        editing = nil
        status = ""
        carName = ""
        refresh()
    }

    private func send(_ message: [String: Any]) {
        var command = message
        command["target_car"] = target?.id
        link.sendCommand(command)
    }

    @ObservationIgnored private let link: ControllerLink
    @ObservationIgnored private var lastSent: [Int: Date] = [:]
    @ObservationIgnored private var pendingRows: [TuningRow?] = []
    @ObservationIgnored private var latestValues: [Int: Double] = [:]

    init(link: ControllerLink) {
        self.link = link
        link.onTuning = { [weak self] data in
            Task { @MainActor in self?.apply(data) }
        }
    }

    var categories: [String] {
        var seen: [String] = []
        var order: [String: Int] = [:]
        for row in rows where !seen.contains(row.category) {
            seen.append(row.category)
            order[row.category] = row.categoryOrder ?? Int.max
        }
        return seen.enumerated()
            .sorted { (order[$0.element] ?? Int.max, $0.offset) < (order[$1.element] ?? Int.max, $1.offset) }
            .map(\.element)
    }

    var changedCount: Int { rows.filter(\.changed).count }

    func rows(in category: String) -> [TuningRow] {
        rows.filter { $0.category == category }
    }

    func changedCount(in category: String) -> Int {
        rows.filter { $0.category == category && $0.changed }.count
    }

    func groups(in category: String) -> [String] {
        var seen: [String] = []
        for row in rows where row.category == category && !seen.contains(row.group) {
            seen.append(row.group)
        }
        return seen
    }

    func refresh() {
        send(["op": "schema"])
    }

    func set(_ index: Int, _ value: Double, final: Bool) {
        guard rows.indices.contains(index) else { return }
        rows[index].value = value
        let now = Date()
        if final || now.timeIntervalSince(lastSent[index] ?? .distantPast) > 0.05 {
            lastSent[index] = now
            send(["op": "set", "i": index, "v": value])
        }
    }

    func nudge(_ index: Int, by direction: Double) {
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        let next = min(max(row.value + direction * row.step, row.min), row.max)
        set(index, next, final: true)
    }

    func reset(_ index: Int) {
        send(["op": "default", "i": index])
    }

    func resetSection(_ category: String) {
        for row in rows where row.category == category && row.changed {
            reset(row.id)
        }
    }

    func resetAll() {
        send(["op": "defaults"])
    }

    func save() {
        send(["op": "save"])
    }

    func go(to place: String) {
        link.sendCommand(["op": "goto", "to": place])
    }

    func leaveGarage() {
        link.sendCommand(["op": "garage_close"])
    }

    private func apply(_ data: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let target, let name = message["car"] as? String, name != target.name {
            status = "Select \(target.name) in the game, then retry."
            return
        }
        let offset = (message["o"] as? NSNumber)?.intValue ?? 0
        let total = (message["n"] as? NSNumber)?.intValue
        if message["t"] as? String == "schema", let schema = message["rows"] as? [[String: Any]] {
            let count = total ?? schema.count
            if pendingRows.count != count {
                pendingRows = Array(repeating: nil, count: count)
            }
            for (i, row) in schema.enumerated() where pendingRows.indices.contains(offset + i) {
                let index = offset + i
                let group = row["g"] as? String ?? ""
                let name = row["n"] as? String ?? ""
                var category = row["c"] as? String ?? group
                if ["rear_steer_low", "rear_steer_high", "torque_vectoring", "rear_grip_scale"].contains(name) {
                    category = "Rear wheels"
                } else if category == "Controls" {
                    category = group == "Steering" ? "Steering" : "Phone & assists"
                } else if category == "Engine & drivetrain" {
                    category = "Powertrain"
                }
                let sections = ["Aero", "Rear wheels", "Steering", "Tyres & brakes", "Suspension & body",
                                "Powertrain", "Phone & assists", "Feedback", "Race"]
                pendingRows[index] = TuningRow(
                    id: index,
                    group: group,
                    name: name,
                    step: (row["s"] as? NSNumber)?.doubleValue ?? 1,
                    min: (row["min"] as? NSNumber)?.doubleValue ?? 0,
                    max: (row["max"] as? NSNumber)?.doubleValue ?? 1,
                    defaultValue: (row["d"] as? NSNumber)?.doubleValue ?? 0,
                    isToggle: row["b"] as? Bool ?? false,
                    category: category,
                    categoryOrder: sections.firstIndex(of: category),
                    title: row["l"] as? String ?? "",
                    unit: row["u"] as? String ?? TuningRow.fallbackUnit(name),
                    help: row["h"] as? String ?? "",
                    scale: (row["k"] as? NSNumber)?.doubleValue ?? 1,
                    precision: (row["p"] as? NSNumber)?.intValue,
                    value: latestValues[index] ?? 0
                )
            }
            if !pendingRows.contains(where: { $0 == nil }) {
                rows = pendingRows.compactMap { $0 }
                pendingRows = []
            }
        }
        if let values = message["v"] as? [NSNumber] {
            for (i, value) in values.enumerated() {
                let index = offset + i
                latestValues[index] = value.doubleValue
                if pendingRows.indices.contains(index) {
                    pendingRows[index]?.value = value.doubleValue
                }
                if rows.indices.contains(index) && index != editing {
                    rows[index].value = value.doubleValue
                }
            }
        }
        status = message["status"] as? String ?? ""
        if message["t"] as? String == "schema" {
            carName = message["car"] as? String ?? ""
            unsaved = message["dirty"] as? Bool ?? false
        } else if let dirty = message["dirty"] as? Bool {
            unsaved = dirty
        }
    }
}
