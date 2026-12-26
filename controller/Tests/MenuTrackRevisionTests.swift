// From controller/ on Linux or macOS 14+, run the model and its test extension together.
// cat PhoneRacer/Links/Core/*.swift PhoneRacer/MenuModel.swift Tests/MenuTrackRevisionTests.swift | swift -

// Stand in for the iPhone-only dependencies and advance the retry clock without sleeping.
struct Hinge: Decodable {}
final class SketchStore {
    init(link: ControllerLink) {}
    func observe(_ state: MenuState) {}
    func receive(_ message: [String: Any]) {}
    func begin(name: String) {}
}
final class ControllerLink {
    var onMenu: ((Data) -> Void)?
    var onTracks: ((Data) -> Void)?
    var requests = 0

    func sendCommand(_ command: [String: Any]) {
        precondition(command["op"] as? String == "menu_tracks")
        requests += 1
    }
}

struct Date {
    static var now = 0.0
    static let distantPast = Date(seconds: -100)
    var seconds = Date.now
    func timeIntervalSince(_ other: Date) -> Double { seconds - other.seconds }
}

extension MenuStore {
    func menu(_ token: Any?, rev: Int = 42) {
        var packet: [String: Any] = ["rev": rev]
        packet["tracks_rev"] = token
        receive(MenuState(json: try! JSONSerialization.data(withJSONObject: packet))!)
    }

    func chunk(_ token: Any?, offset: Int = 0, total: Int = 1) {
        var packet: [String: Any] = ["t": "tracks", "n": total, "o": offset, "tracks": [["id": "\(offset)"]]]
        packet["rev"] = token
        let data = try! JSONSerialization.data(withJSONObject: packet)
        receiveTracks(try! JSONSerialization.jsonObject(with: data) as! [String: Any])
    }
}

MainActor.assumeIsolated {
    let builtIn = 4_202_795_263
    for token in [0, 1, 1_000_000_000, 1_000_000_001, 2_147_483_648, builtIn, Int(UInt32.max)] {
        let link = ControllerLink()
        let store = MenuStore(link: link)
        store.menu(token)
        precondition(store.state.tracksRev == token && store.canDraw && link.requests == 1)
        store.chunk(token)
        Date.now += 2
        store.menu(token)
        precondition(store.gameTracks?.count == 1 && link.requests == 1, "Refetched \(token)")
    }

    let link = ControllerLink()
    let store = MenuStore(link: link)
    let invalid: [Any?] = [nil, NSNull(), -1, -2, true, false, "7", 0.5, 4_294_967_296, 1e30]
    for token in invalid {
        store.menu(token)
        store.chunk(token)
        precondition(store.state.tracksRev == -1 && !store.canDraw && link.requests == 0 && store.gameTracks == nil)
    }

    store.menu(builtIn)
    store.chunk(builtIn, offset: 1, total: 2)
    Date.now += 1
    store.menu(builtIn)
    precondition(link.requests == 1 && store.gameTracks == nil)
    Date.now += 1
    store.menu(builtIn)
    precondition(link.requests == 2)
    store.chunk(nil) // A malformed reply must not discard the valid second chunk.
    store.chunk(builtIn, total: 2)
    precondition(store.gameTracks?.map(\.id) == ["0", "1"])
    Date.now += 2
    store.menu(builtIn, rev: 1) // A restarted game with the same catalogue.
    precondition(store.state.rev == 1 && link.requests == 2)
    store.menu(builtIn + 1, rev: 1)
    precondition(link.requests == 3)
    store.chunk(builtIn + 1)
    Date.now += 2
    store.menu(builtIn + 1, rev: 1)
    precondition(link.requests == 3 && store.gameTracks?.count == 1)
    print("PASS  menu track revisions")
}
