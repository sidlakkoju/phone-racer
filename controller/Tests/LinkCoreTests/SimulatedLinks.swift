import Foundation
@testable import LinkCore

struct Dice {
    var state: UInt64

    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(1 << 31)
    }

    mutating func between(_ low: Double, _ high: Double) -> Double {
        low + (high - low) * next()
    }
}

final class SimulatedLinks {
    struct Link {
        let id: Int
        let kind: LinkKind
        var oneWay: (inout Dice, UInt64) -> Double
        var alive: (UInt64) -> Bool
        var loss = 0.0
        var full = true
        var busy = false
    }

    private struct Flight {
        let at: UInt64
        let id: Int
        let seq: UInt32
        let sentAt: UInt64
        let reply: Bool
    }

    static let ms: UInt64 = 1_000
    var links: [Link] = []
    var selector: LinkSelector
    var now: UInt64 = 10_000_000
    let start: UInt64 = 10_000_000
    var directRunning = false
    var directStarts = 0
    var directStops = 0
    var arrivals: [UInt32: UInt64] = [:]
    var sentTimes: [UInt32: UInt64] = [:]
    var sentPerLink: [Int: Int] = [:]
    var standbyPerLink: [Int: Int] = [:]
    var switches: [(at: UInt64, to: Int?)] = []
    var redials: [Int: Int] = [:]
    private var flights: [Flight] = []
    private var seq: UInt32 = 0
    private var dice: Dice

    init(seed: UInt64 = 265) {
        dice = Dice(state: seed)
        selector = LinkSelector(now: 10_000_000)
    }

    static func steady(_ oneWayMs: Double, jitter: Double = 0.1) -> (inout Dice, UInt64) -> Double {
        { dice, _ in oneWayMs + dice.between(0, jitter) }
    }

    func add(_ id: Int, _ kind: LinkKind, _ oneWay: @escaping (inout Dice, UInt64) -> Double,
             loss: Double = 0, full: Bool = true, busy: Bool = false, alive: @escaping (UInt64) -> Bool = { _ in true }) {
        links.append(Link(id: id, kind: kind, oneWay: oneWay, alive: alive, loss: loss, full: full, busy: busy))
        selector.add(id, kind: kind, now: now)
        if kind != .p2p { selector.setReady(id, true, now: now) }
    }

    func at(_ ms: UInt64) -> UInt64 { start + ms * Self.ms }

    var elapsedMs: Double { Double(now - start) / 1000 }

    func run(ms: UInt64) {
        let end = now + ms * Self.ms
        while now < end {
            deliver()
            if (now - start) % (10 * Self.ms) == 0 { send() }
            if (now - start) % (50 * Self.ms) == 0 { maintain() }
            noteSwitch()
            let tick = now + 10 * Self.ms - (now - start) % (10 * Self.ms)
            now = min(end, tick, max(now + 1, flights.map(\.at).min() ?? tick))
        }
    }

    private func noteSwitch() {
        if switches.isEmpty ? selector.active != nil : switches.last!.to != selector.active {
            switches.append((now, selector.active))
        }
    }

    private func maintain() {
        selector.update(now: now)
        for id in selector.redials(now: now) { redials[id, default: 0] += 1 }
        if selector.wantsDirect != directRunning, let direct = links.first(where: { $0.kind == .p2p }) {
            directRunning = selector.wantsDirect
            if directRunning { directStarts += 1 } else { directStops += 1 }
            selector.setReady(direct.id, directRunning, now: now)
        }
    }

    private func send() {
        seq += 1
        sentTimes[seq] = now
        for route in selector.route(now: now) {
            sentPerLink[route.id, default: 0] += 1
            if route.standby { standbyPerLink[route.id, default: 0] += 1 }
            launch(route.id, seq, sentAt: now, reply: false)
        }
    }

    private func launch(_ id: Int, _ seq: UInt32, sentAt: UInt64, reply: Bool) {
        let link = links.first { $0.id == id }!
        guard link.alive(now), dice.next() >= link.loss else { return }
        flights.append(Flight(at: now + UInt64(link.oneWay(&dice, now) * 1000), id: id, seq: seq, sentAt: sentAt, reply: reply))
    }

    private func deliver() {
        let due = flights.filter { $0.at <= now }.sorted { $0.at < $1.at }
        guard !due.isEmpty else { return }
        flights.removeAll { $0.at <= now }
        for flight in due {
            let link = links.first { $0.id == flight.id }!
            guard link.alive(now) else { continue }
            if flight.reply {
                selector.echo(flight.id, sentAt: flight.sentAt, trip: now - flight.sentAt, full: link.full, busy: link.busy, now: now)
            } else {
                arrivals[flight.seq] = min(arrivals[flight.seq] ?? now, now)
                launch(flight.id, flight.seq, sentAt: flight.sentAt, reply: true)
            }
        }
    }
}
