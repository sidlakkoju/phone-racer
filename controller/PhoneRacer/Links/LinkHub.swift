import Foundation
import UIKit

final class LinkHub: @unchecked Sendable {
    private struct Member {
        let id: Int
        let link: PhoneLink
        let hostIndex: Int?
        var meter = LinkMeter()
    }

    var onPacket: ((Data) -> Void)?
    var onNote: ((String) -> Void)?
    var onHost: ((Int) -> Void)?

    private let lock = NSLock()
    private let queue: DispatchQueue
    private var session = UInt64.random(in: 1 ... .max)
    private var selector = LinkSelector(now: PhoneLink.nowMicros())
    private var clock = ClockOffset()
    private var events = EventLog()
    private var members: [Member] = []
    private var payload: PairingPayload?
    private var nextId = 1
    private var directOpen = false
    private var lastActive: Int?
    private var lastSent: (seq: UInt32, ids: [Int])?
    private var timer: DispatchSourceTimer?
    private var suspended = false

    init(queue: DispatchQueue) {
        self.queue = queue
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in self?.suspend() }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { [weak self] _ in self?.resume() }
    }

    var isOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !members.isEmpty
    }

    var activeKind: LinkKind? {
        lock.lock()
        defer { lock.unlock() }
        return selector.activeKind
    }

    func latencies() -> [LatencySummary] {
        lock.lock()
        let all = members.compactMap { $0.meter.summary($0.link.kind) }
        lock.unlock()
        return LinkKind.allCases.compactMap { kind in all.filter { $0.link == kind }.min { $0.p50Ms < $1.p50Ms } }
    }

    func pair(_ payload: PairingPayload, renew: Bool) {
        lock.lock()
        if renew { session = UInt64.random(in: 1 ... .max) }
        self.payload = payload
        let waiting = suspended
        lock.unlock()
        closeLinks()
        if !waiting { openLinks() }
    }

    func close() {
        lock.lock()
        payload = nil
        lock.unlock()
        closeLinks()
    }

    func send(_ packet: InputPacket) {
        lock.lock()
        events.note(packet)
        let routes = selector.route(now: packet.sentAt)
        let hedging = selector.hedging
        lastSent = (packet.seq, routes.filter { !$0.standby || hedging }.map(\.id))
        let out = routes.compactMap { route in encode(packet, for: route.id, standby: route.standby) }
        lock.unlock()
        for (link, data) in out { link.send(input: data, seq: packet.seq) }
    }

    func sendAgain(_ packet: InputPacket) {
        lock.lock()
        guard let lastSent, lastSent.seq == packet.seq else {
            lock.unlock()
            return
        }
        var out: [(PhoneLink, Data)] = []
        for id in lastSent.ids {
            guard let (link, data) = encode(packet, for: id, standby: selector.active != nil && selector.active != id), !link.kind.isStream else { continue }
            selector.noteRepeat(id, now: packet.sentAt)
            out.append((link, data))
        }
        lock.unlock()
        for (link, data) in out { link.send(input: data, seq: packet.seq) }
    }

    func send(command data: Data) {
        lock.lock()
        let target = members.first { $0.id == selector.active } ?? members.first { $0.id == lastActive } ?? members.first { $0.link.kind == .lan }
        lock.unlock()
        target?.link.send(command: data)
    }

    private func encode(_ packet: InputPacket, for id: Int, standby: Bool) -> (PhoneLink, Data)? {
        guard let link = members.first(where: { $0.id == id })?.link else { return nil }
        return (link, packet.encoded(session: session, link: link.kind.rawValue, standby: standby, clockOffset: clock.value))
    }

    private func openLinks() {
        let now = PhoneLink.nowMicros()
        lock.lock()
        guard let payload, members.isEmpty else {
            lock.unlock()
            return
        }
        selector = LinkSelector(now: now)
        clock.reset()
        directOpen = false
        lastActive = nil
        var links: [(PhoneLink, Int?)] = payload.hosts.enumerated().map { (LanLink(host: $1, port: payload.port, queue: queue), $0) }
        if let identity = payload.identity {
            links.append((UsbLink(identity: identity, queue: queue), nil))
            links.append((DirectLink(identity: identity, queue: queue), nil))
            links.append((BluetoothLink(identity: identity, queue: queue), nil))
        }
        for (link, hostIndex) in links {
            let id = nextId
            nextId += 1
            members.append(Member(id: id, link: link, hostIndex: hostIndex))
            selector.add(id, kind: link.kind, now: now)
            link.onReady = { [weak self] ready in self?.setReady(id, ready) }
            link.onPacket = { [weak self] data in self?.receive(data, from: id) }
            link.onNote = { [weak self] text in self?.note(text) }
        }
        let tick = DispatchSource.makeTimerSource(queue: queue)
        tick.schedule(deadline: .now() + 0.05, repeating: 0.05, leeway: .milliseconds(5))
        tick.setEventHandler { [weak self] in self?.maintain() }
        timer = tick
        lock.unlock()
        for (link, _) in links where link.kind != .p2p { link.open() }
        tick.resume()
    }

    private func closeLinks() {
        lock.lock()
        let old = members
        members = []
        timer?.cancel()
        timer = nil
        lock.unlock()
        old.forEach { $0.link.close() }
    }

    private func suspend() {
        lock.lock()
        suspended = true
        lock.unlock()
        closeLinks()
    }

    private func resume() {
        lock.lock()
        let was = suspended
        suspended = false
        lock.unlock()
        if was { openLinks() }
    }

    private func setReady(_ id: Int, _ ready: Bool) {
        lock.lock()
        selector.setReady(id, ready, now: PhoneLink.nowMicros())
        let host = activeChange()
        lock.unlock()
        if let host { onHost?(host) }
    }

    private func note(_ text: String) {
        lock.lock()
        let searching = selector.active == nil
        lock.unlock()
        if searching { onNote?(text) }
    }

    private func maintain() {
        let now = PhoneLink.nowMicros()
        lock.lock()
        selector.update(now: now)
        let stale = selector.redials(now: now).compactMap { id in members.first { $0.id == id }?.link }
        var direct: PhoneLink?
        if selector.wantsDirect != directOpen {
            direct = members.first { $0.link.kind == .p2p }?.link
            directOpen = selector.wantsDirect
        }
        let open = directOpen
        let host = activeChange()
        lock.unlock()
        if let host { onHost?(host) }
        stale.forEach { $0.redial() }
        if open { direct?.open() } else { direct?.close() }
    }

    private func activeChange() -> Int? {
        guard let active = selector.active, active != lastActive else { return nil }
        lastActive = active
        return members.first { $0.id == active }?.hostIndex
    }

    private func receive(_ data: Data, from id: Int) {
        guard let echo = EchoPacket(data) else {
            onPacket?(data)
            return
        }
        let now = PhoneLink.nowMicros()
        guard let trip = echo.roundTrip(receivedAt: now) else { return }
        lock.lock()
        guard let i = members.firstIndex(where: { $0.id == id }) else {
            lock.unlock()
            return
        }
        selector.echo(id, sentAt: echo.sentAt, trip: trip, full: echo.arrival != nil, busy: echo.busy, now: now)
        let first = members[i].meter.firstEcho(echo.seq)
        if let arrival = echo.arrival {
            clock.add(sentAt: echo.sentAt, receivedAt: now, hold: UInt64(echo.hold), arrival: arrival)
            if first, let eventAt = events.eventAt(echo.seq), let offset = clock.value {
                members[i].meter.add(arrival: arrival, eventAt: eventAt, offset: offset)
            }
        }
        let link = members[i].link
        let forward = first && selector.active == id
        let host = activeChange()
        lock.unlock()
        link.answered(echo.seq)
        if let host { onHost?(host) }
        if forward { onPacket?(data) }
    }
}
