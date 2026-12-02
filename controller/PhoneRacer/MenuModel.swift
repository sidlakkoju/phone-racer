import Foundation
import Observation

struct MenuState: Equatable {
    var screen = ""
    var car = ""
    var paint = 0
    var track = ""
    var lighting = 0
    var mode = "race"
    var aiLevel = 3.0
    var opponents = 7
    var laps = 3
    var graphics = 2
    var rev = -1

    init() {}

    init?(json data: Data) {
        guard let m = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func int(_ key: String, _ fallback: Int) -> Int { (m[key] as? NSNumber)?.doubleValue.rounded().clampedInt ?? fallback }
        screen = m["screen"] as? String ?? ""
        car = m["car"] as? String ?? ""
        paint = int("paint", 0)
        track = m["track"] as? String ?? ""
        lighting = int("lighting", 0)
        mode = m["mode"] as? String ?? "race"
        aiLevel = (m["ai_level"] as? NSNumber)?.doubleValue ?? 3
        opponents = int("opponents", 7)
        laps = int("laps", 3)
        graphics = int("graphics", 2)
        rev = int("rev", 0)
    }
}

private extension Double {
    var clampedInt: Int? { isFinite ? Int(Swift.max(Swift.min(self, 1e9), -1e9)) : nil }
}

struct CatalogPaint: Hashable {
    let name: String
    let rgb: [Double]
}

struct CatalogCar: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    let stats: [(String, String)]
    let paints: [CatalogPaint]
    let model: String
    let available: Bool

    static func == (a: CatalogCar, b: CatalogCar) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct GridLayout: Hashable {
    let slots: [[Double]]
    let eye: [Double]
    let look: [Double]
    let fov: Double
}

struct CatalogTrack: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    let modes: [String]
    let model: String
    let start: [Double]?
    let grid: GridLayout?
    let available: Bool
}

struct Catalog {
    var cars: [CatalogCar] = []
    var tracks: [CatalogTrack] = []
    var lighting: [String] = ["Sunny afternoon", "Golden hour"]
    var graphics: [String] = ["Low", "Medium", "Default", "Max"]
    var aiLevels: [String] = ["Rookie", "Amateur", "Pro", "Expert", "Alien"]

    static let modelsURL = Bundle.main.url(forResource: "Models", withExtension: nil)

    static func load() -> Catalog {
        var c = Catalog()
        guard let url = modelsURL?.appendingPathComponent("catalog.json"),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return c }
        c.cars = (root["cars"] as? [[String: Any]] ?? []).compactMap { car in
            guard let id = car["id"] as? String else { return nil }
            let stats = car["stats"] as? [String: Any] ?? [:]
            let order = [("power", "Power"), ("weight", "Weight"), ("zero_100", "0–100"), ("top", "Top speed")]
            return CatalogCar(
                id: id,
                name: car["name"] as? String ?? id,
                detail: car["detail"] as? String ?? "",
                stats: order.compactMap { key, label in (stats[key] as? String).map { (label, $0) } },
                paints: (car["paints"] as? [[String: Any]] ?? []).map {
                    CatalogPaint(name: $0["name"] as? String ?? "", rgb: ($0["rgb"] as? [NSNumber] ?? []).map(\.doubleValue))
                },
                model: car["model"] as? String ?? "car_\(id).usdz",
                available: car["available"] as? Bool ?? true
            )
        }
        c.tracks = (root["tracks"] as? [[String: Any]] ?? []).compactMap { track in
            guard let id = track["id"] as? String else { return nil }
            return CatalogTrack(
                id: id,
                name: track["name"] as? String ?? id,
                detail: track["detail"] as? String ?? "",
                modes: track["modes"] as? [String] ?? ["race", "free", "hotlap"],
                model: track["model"] as? String ?? "track_\(id).usdz",
                start: (track["start"] as? [NSNumber])?.map(\.doubleValue),
                grid: Self.grid(track["grid"]),
                available: track["available"] as? Bool ?? true
            )
        }
        if let names = Self.names(root["lighting"]) { c.lighting = names }
        if let names = Self.names(root["graphics"]) { c.graphics = names }
        if let names = Self.names(root["ai_levels"]) { c.aiLevels = names }
        return c
    }

    static func grid(_ value: Any?) -> GridLayout? {
        guard let g = value as? [String: Any],
              let slots = g["slots"] as? [[NSNumber]],
              let eye = (g["eye"] as? [NSNumber])?.map(\.doubleValue), eye.count == 3,
              let look = (g["look"] as? [NSNumber])?.map(\.doubleValue), look.count == 3 else { return nil }
        return GridLayout(slots: slots.map { $0.map(\.doubleValue) }, eye: eye, look: look, fov: (g["fov"] as? NSNumber)?.doubleValue ?? 42)
    }

    private static func names(_ value: Any?) -> [String]? {
        guard let list = value as? [Any], !list.isEmpty else { return nil }
        let names = list.compactMap { ($0 as? String) ?? (($0 as? [String: Any])?["name"] as? String) }
        return names.count == list.count ? names : nil
    }

    func car(_ id: String) -> CatalogCar? { cars.first { $0.id == id } }
    func track(_ id: String) -> CatalogTrack? { tracks.first { $0.id == id } }

    static func modelURL(_ file: String) -> URL? {
        guard let url = modelsURL?.appendingPathComponent(file), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
}

@MainActor
@Observable
final class MenuStore {
    private(set) var state = MenuState()
    let catalog = Catalog.load()

    @ObservationIgnored private let link: ControllerLink
    @ObservationIgnored private var server = MenuState()
    @ObservationIgnored private var lastMessage = Date.distantPast
    @ObservationIgnored private var lastGameMenu = Date.distantPast
    @ObservationIgnored private var localChange = Date.distantPast

    static let steps = ["car", "track", "mode"]
    private static let messageTimeout = 3.0
    private static let optimisticHold = 1.5

    init(link: ControllerLink) {
        self.link = link
        link.onMenu = { [weak self] data in
            guard let next = MenuState(json: data) else { return }
            Task { @MainActor in self?.receive(next) }
        }
    }

    var visible: Bool { !state.screen.isEmpty }

    func receive(_ next: MenuState) {
        let now = Date()
        let resync = now.timeIntervalSince(lastMessage) > Self.messageTimeout
        lastMessage = now
        if next.rev > server.rev || resync {
            server = next
            localChange = .distantPast
            if state != next { state = next }
        } else if next.rev == server.rev {
            server = next
            if now.timeIntervalSince(localChange) > Self.optimisticHold, state != next {
                state = next
            }
        }
    }

    func observe(gameMenu: String?) {
        let now = Date()
        if let gameMenu {
            lastGameMenu = now
            let quiet = now.timeIntervalSince(lastMessage) > Self.optimisticHold
                && now.timeIntervalSince(localChange) > Self.optimisticHold
            if quiet, gameMenu != state.screen {
                state.screen = gameMenu
                server.screen = gameMenu
            }
        } else if visible,
                  now.timeIntervalSince(lastMessage) > Self.messageTimeout,
                  now.timeIntervalSince(lastGameMenu) > Self.messageTimeout {
            state.screen = ""
            server.screen = ""
        }
    }

    func set(_ key: String, _ value: Any) {
        var next = state
        switch key {
        case "car":
            guard let v = value as? String else { return }
            next.car = v
            if let count = catalog.car(v)?.paints.count, count > 0 {
                next.paint = min(next.paint, count - 1)
            }
        case "paint": next.paint = value as? Int ?? next.paint
        case "track": next.track = value as? String ?? next.track
        case "lighting": next.lighting = value as? Int ?? next.lighting
        case "mode": next.mode = value as? String ?? next.mode
        case "ai_level": next.aiLevel = value as? Double ?? next.aiLevel
        case "opponents": next.opponents = value as? Int ?? next.opponents
        case "laps": next.laps = value as? Int ?? next.laps
        case "graphics": next.graphics = value as? Int ?? next.graphics
        default: return
        }
        localChange = Date()
        state = next
        link.sendCommand(["op": "menu_set", "key": key, "value": value])
    }

    func go(to screen: String) {
        guard Self.steps.contains(screen) else { return }
        localChange = Date()
        state.screen = screen
        link.sendCommand(["op": "menu_screen", "to": screen])
    }

    func back() {
        if let i = Self.steps.firstIndex(of: state.screen), i > 0 { go(to: Self.steps[i - 1]) }
    }

    func next() {
        if let i = Self.steps.firstIndex(of: state.screen), i + 1 < Self.steps.count { go(to: Self.steps[i + 1]) }
    }

    func start() {
        localChange = Date()
        state.screen = ""
        link.sendCommand(["op": "menu_start"])
    }

    func open() {
        link.sendCommand(["op": "menu_open"])
    }

    var car: CatalogCar? { catalog.car(state.car) }
    var track: CatalogTrack? { catalog.track(state.track) }

    var paintRGB: [Double]? {
        guard let paints = car?.paints, paints.indices.contains(state.paint) else { return nil }
        return paints[state.paint].rgb
    }

    var modes: [String] { track?.modes ?? ["race", "free", "hotlap"] }

    var gridPaints: [[Double]] {
        guard let paints = car?.paints, !paints.isEmpty else { return [] }
        let field = 1 + (state.mode == "race" ? max(state.opponents, 0) : 0)
        return (0..<min(field, 12)).map { k in
            paints[(state.paint + k) % paints.count].rgb
        }
    }
}
