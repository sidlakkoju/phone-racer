import Foundation

struct LinkSelector {
    struct Route: Equatable {
        let id: Int
        let standby: Bool
    }

    static let probeGap: UInt64 = 100_000
    static let earlyCopyGap: UInt64 = 1_000_000
    static let searchFull: UInt64 = 2_000_000
    static let searchGap: UInt64 = 50_000
    static let window: UInt64 = 2_000_000
    static let lossWindow: UInt64 = 1_000_000
    static let minSamples = 5
    static let clearShare = 0.8
    static let clearMargin = 500.0
    static let clearFor: UInt64 = 1_000_000
    static let spreadShare = 1.0
    static let lossCost = 10_000.0
    static let quietFloor: UInt64 = 60_000
    static let quietCeiling: UInt64 = 400_000
    static let failoverRatio = 2.5
    static let freshFor: UInt64 = 100_000
    static let steadyGap: UInt64 = 350_000
    static let proofFor: UInt64 = 2_000_000
    static let lostAfter: UInt64 = 1_000_000
    static let legacySilence: UInt64 = 1_500_000
    static let directAfter: UInt64 = 1_000_000
    static let busyPatience: UInt64 = 300_000
    static let sendPause: UInt64 = 200_000
    static let rankGap: UInt64 = 50_000

    private struct Entry {
        enum Reply { case pending, busyOrShort, full }

        let id: Int
        let kind: LinkKind
        var ready = false
        var openedAt: UInt64
        var lastSent: UInt64?
        var lastEcho: UInt64?
        var lastEarlyCopy: UInt64?
        var steadySince: UInt64?
        var betterSince: UInt64?
        var needsProof = false
        var trips: [(at: UInt64, trip: Double)] = []
        var sends: [(at: UInt64, reply: Reply)] = []

        mutating func reset(now: UInt64) {
            openedAt = now
            lastSent = nil
            lastEcho = nil
            steadySince = nil
            betterSince = nil
            trips.removeAll()
            sends.removeAll()
        }

        mutating func trim(now: UInt64) {
            let oldTrips = trips.prefix { elapsed(from: $0.at, to: now) > LinkSelector.window }.count
            if oldTrips > 0 { trips.removeFirst(oldTrips) }
            let oldSends = sends.prefix { elapsed(from: $0.at, to: now) > LinkSelector.lossWindow }.count
            if oldSends > 0 { sends.removeFirst(oldSends) }
        }

        var medianTrip: Double {
            LatencyWindow.pick(0.5, from: trips.map(\.trip).sorted())
        }

        func score(now: UInt64) -> Double? {
            guard trips.count >= LinkSelector.minSamples else { return nil }
            let sorted = trips.map(\.trip).sorted()
            let median = LatencyWindow.pick(0.5, from: sorted)
            let spread = sorted.reduce(0) { $0 + abs($1 - median) } / Double(sorted.count)
            let due = max(200_000, UInt64(median * 3))
            let settled = sends.filter { elapsed(from: $0.at, to: now) > due }
            let lost = settled.isEmpty ? 0 : Double(settled.filter { $0.reply == .pending }.count) / Double(settled.count)
            return median + spread * LinkSelector.spreadShare + lost * LinkSelector.lossCost
        }

        func answered(within span: UInt64, of now: UInt64) -> Bool {
            guard ready, let lastEcho else { return false }
            return elapsed(from: lastEcho, to: now) <= span
        }

        func canCopyEarly(now: UInt64) -> Bool {
            // A backed-up stream may still be waiting to send its last probe.
            guard sends.last?.reply == .full else { return false }
            guard let lastEarlyCopy else { return true }
            return elapsed(from: lastEarlyCopy, to: now) >= LinkSelector.earlyCopyGap
        }
    }

    private var entries: [Entry] = []
    private(set) var active: Int?
    private(set) var legacy = false
    private(set) var hedging = false
    private(set) var wantsDirect = false
    private var searchingSince: UInt64
    private var expectFrom: UInt64
    private var warmBase: UInt64
    private var lastRoute: UInt64?
    private var lastRank: UInt64 = 0
    private var firstBusy: UInt64?
    private var usualGap = 10_000.0
    private var activeTrip = 0.0

    init(now: UInt64) {
        searchingSince = now
        expectFrom = now
        warmBase = now
    }

    var activeKind: LinkKind? {
        entries.first { $0.id == active }?.kind
    }

    mutating func add(_ id: Int, kind: LinkKind, now: UInt64) {
        guard !entries.contains(where: { $0.id == id }) else { return }
        entries.append(Entry(id: id, kind: kind, openedAt: now))
        entries.sort { ($0.kind.rawValue, $0.id) < ($1.kind.rawValue, $1.id) }
    }

    mutating func setReady(_ id: Int, _ ready: Bool, now: UInt64) {
        guard let i = index(id), entries[i].ready != ready else { return }
        entries[i].ready = ready
        entries[i].reset(now: now)
        if !ready, active == id {
            entries[i].needsProof = true
            if !failOver(now: now) { search(now: now) }
        }
    }

    mutating func route(now: UInt64) -> [Route] {
        let previous = lastRoute
        if elapsed(from: lastRoute ?? 0, to: now) > Self.sendPause {
            expectFrom = now
            warmBase = now
        }
        lastRoute = max(lastRoute ?? now, now)
        update(now: now)
        let copyEarly = crossesEarlyThreshold(after: previous, now: now)
        var routes: [Route] = []
        for i in entries.indices where entries[i].ready {
            let entry = entries[i]
            let idle = entry.lastSent.map { elapsed(from: $0, to: now) } ?? .max
            if let active {
                if entry.id == active {
                    routes.append(Route(id: entry.id, standby: false))
                } else if !legacy, hedging || idle >= Self.probeGap {
                    routes.append(Route(id: entry.id, standby: true))
                } else if copyEarly, idle >= quietLimit / 2, entry.canCopyEarly(now: now) {
                    // An extra snapshot must not move the next probe or count as a ranking sample.
                    entries[i].lastEarlyCopy = now
                    routes.append(Route(id: entry.id, standby: true))
                    continue
                } else {
                    continue
                }
            } else if elapsed(from: searchingSince, to: now) < Self.searchFull || idle >= Self.searchGap {
                routes.append(Route(id: entry.id, standby: false))
            } else {
                continue
            }
            noteSent(i, at: now)
        }
        return routes
    }

    mutating func noteRepeat(_ id: Int, now: UInt64) {
        guard let i = index(id) else { return }
        noteSent(i, at: now)
    }

    mutating func echo(_ id: Int, sentAt: UInt64, trip: UInt64, full: Bool, busy: Bool, now: UInt64) {
        guard let i = index(id), entries[i].ready else { return }
        if let sent = entries[i].sends.lastIndex(where: { $0.at == sentAt }) {
            entries[i].sends[sent].reply = full && !busy ? .full : .busyOrShort
        } else if let lastCopy = entries[i].lastEarlyCopy, sentAt <= lastCopy {
            // Only a recorded send can distinguish an old probe from a delayed extra copy.
            return
        }
        if let last = entries[i].lastEcho {
            let gap = elapsed(from: last, to: now)
            if gap > Self.steadyGap { entries[i].steadySince = now }
            if active == id, gap <= Self.probeGap { usualGap += (Double(gap) - usualGap) / 16 }
        } else {
            entries[i].steadySince = now
        }
        entries[i].lastEcho = max(entries[i].lastEcho ?? now, now)
        entries[i].trips.append((now, Double(trip)))
        entries[i].trim(now: now)
        if active == nil {
            if busy {
                let since = firstBusy ?? now
                firstBusy = since
                guard elapsed(from: since, to: now) >= Self.busyPatience else { return }
            }
            activate(id, now: now)
        }
        if active == id { legacy = !full }
        update(now: now)
    }

    mutating func update(now: UInt64) {
        updateDirect(now: now)
        guard let active, let i = index(active) else { return }
        let sending = entries[i].lastSent.map { elapsed(from: $0, to: now) <= Self.sendPause } ?? false
        let silent = sending ? elapsed(from: max(entries[i].lastEcho ?? 0, expectFrom), to: now) : 0
        if legacy {
            hedging = false
            if silent >= Self.legacySilence { search(now: now) }
            return
        }
        let limit = quietLimit
        hedging = silent >= limit
        if hedging {
            if Double(silent) >= Double(limit) * Self.failoverRatio {
                entries[i].needsProof = true
                entries[i].steadySince = nil
                if !failOver(now: now), silent >= Self.lostAfter { search(now: now) }
            }
            return
        }
        if elapsed(from: lastRank, to: now) >= Self.rankGap {
            lastRank = now
            rank(against: i, now: now)
        }
    }

    mutating func redials(now: UInt64) -> [Int] {
        guard !legacy, let lastRoute, elapsed(from: lastRoute, to: now) <= Self.sendPause else { return [] }
        var ids: [Int] = []
        for i in entries.indices {
            let entry = entries[i]
            let patience: UInt64
            if entry.kind.isStream {
                guard entry.ready else { continue }
                patience = 3_000_000
            } else {
                patience = active == nil ? Self.legacySilence : 5_000_000
            }
            let heard = max(entry.lastEcho ?? 0, entry.openedAt, warmBase)
            guard elapsed(from: heard, to: now) >= patience else { continue }
            entries[i].openedAt = now
            ids.append(entry.id)
        }
        return ids
    }

    private var quietLimit: UInt64 {
        let usual = max(usualGap, activeTrip) * 4
        return min(Self.quietCeiling, max(Self.quietFloor, UInt64(usual)))
    }

    // Copy one live input halfway to the normal hedge. A gap in sending isn't evidence of loss.
    private func crossesEarlyThreshold(after previous: UInt64?, now: UInt64) -> Bool {
        guard !legacy, !hedging, let previous, let active, let i = index(active) else { return false }
        let primary = entries[i]
        guard primary.kind == .lan, let echo = primary.lastEcho else { return false }
        let since = max(echo, expectFrom)
        let limit = quietLimit
        let threshold = limit / 2
        guard elapsed(from: since, to: now) >= threshold,
              elapsed(from: since, to: previous) < threshold,
              elapsed(from: previous, to: now) < threshold,
              primary.sends.last(where: { $0.reply != .pending })?.reply == .full else { return false }
        // Save the extra traffic for a sudden interruption on an otherwise responsive LAN.
        return primary.sends.allSatisfy { $0.reply != .pending || elapsed(from: $0.at, to: now) < limit }
    }

    private func index(_ id: Int) -> Int? {
        entries.firstIndex { $0.id == id }
    }

    private mutating func noteSent(_ i: Int, at now: UInt64) {
        entries[i].lastSent = now
        entries[i].sends.append((now, .pending))
        if entries[i].sends.count > 600 { entries[i].trim(now: now) }
    }

    private mutating func activate(_ id: Int, now: UInt64) {
        active = id
        hedging = false
        legacy = false
        firstBusy = nil
        expectFrom = now
        usualGap = 10_000
        activeTrip = index(id).map { entries[$0].medianTrip } ?? 0
        for i in entries.indices {
            entries[i].betterSince = nil
            if entries[i].id == id { entries[i].needsProof = false }
        }
    }

    private mutating func search(now: UInt64) {
        active = nil
        legacy = false
        hedging = false
        firstBusy = nil
        searchingSince = now
    }

    private mutating func failOver(now: UInt64) -> Bool {
        let responsive = entries.filter { $0.id != active && $0.answered(within: Self.freshFor, of: now) }
        guard let next = best(responsive, now: now) else { return false }
        activate(next, now: now)
        return true
    }

    private mutating func rank(against i: Int, now: UInt64) {
        for j in entries.indices { entries[j].trim(now: now) }
        activeTrip = entries[i].medianTrip
        guard let current = entries[i].score(now: now) else { return }
        var challengers: [Entry] = []
        for j in entries.indices where j != i {
            let entry = entries[j]
            guard entry.answered(within: Self.steadyGap, of: now),
                  let steady = entry.steadySince,
                  let score = entry.score(now: now) else {
                entries[j].betterSince = nil
                continue
            }
            let leavingDirect = entries[i].kind == .p2p && entry.kind != .p2p
            let better = leavingDirect ? !Self.clearlyBetter(current, than: score) : Self.clearlyBetter(score, than: current)
            guard better else {
                entries[j].betterSince = nil
                continue
            }
            let since = entry.betterSince ?? now
            entries[j].betterSince = since
            let proved = !entry.needsProof || elapsed(from: steady, to: now) >= Self.proofFor
            if proved, elapsed(from: since, to: now) >= Self.clearFor { challengers.append(entry) }
        }
        if let next = best(challengers, now: now) { activate(next, now: now) }
    }

    private func best(_ candidates: [Entry], now: UInt64) -> Int? {
        let scored = candidates.map { ($0.id, $0.score(now: now) ?? $0.medianTrip) }
        guard let fastest = scored.map(\.1).min() else { return nil }
        return scored.first { !Self.clearlyBetter(fastest, than: $0.1) }?.0
    }

    private static func clearlyBetter(_ a: Double, than b: Double) -> Bool {
        a < b * clearShare && a + clearMargin < b
    }

    private mutating func updateDirect(now: UInt64) {
        let warm = entries.filter { $0.kind != .p2p }.compactMap(\.lastEcho).max() ?? 0
        if elapsed(from: max(warm, warmBase), to: now) >= Self.directAfter {
            wantsDirect = true
        } else if wantsDirect, let active, let i = index(active), entries[i].kind != .p2p,
                  let steady = entries[i].steadySince, elapsed(from: steady, to: now) >= Self.proofFor {
            wantsDirect = false
        }
    }
}
