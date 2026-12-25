import Foundation

final class StreamSession: @unchecked Sendable {
    private enum Phase { case greeting, open, closed }

    var onOpen: (() -> Void)?
    var onPacket: ((Data) -> Void)?
    var onClose: (() -> Void)?

    private let kind: LinkKind
    private let identity: HostIdentity
    private let speaksFirst: Bool
    private let clock: () -> UInt64
    private let write: (Data) -> Void
    private let lock = NSLock()
    private var phase = Phase.greeting
    private var framer = StreamFramer()
    private var outbox: StreamOutbox
    private var writing = false

    init(kind: LinkKind, identity: HostIdentity, speaksFirst: Bool, window: Int, clock: @escaping () -> UInt64, write: @escaping (Data) -> Void) {
        self.kind = kind
        self.identity = identity
        self.speaksFirst = speaksFirst
        self.clock = clock
        self.write = write
        outbox = StreamOutbox(window: window)
    }

    var isOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return phase == .open
    }

    func start() {
        if speaksFirst { greet() }
    }

    func received(_ bytes: Data) {
        lock.lock()
        guard phase != .closed else {
            lock.unlock()
            return
        }
        let messages = try? framer.push(bytes)
        lock.unlock()
        guard let messages else { return close() }
        for message in messages where !accept(message) { return close() }
    }

    func wrote() {
        lock.lock()
        writing = false
        lock.unlock()
        pump()
    }

    func offer(input data: Data, seq: UInt32) {
        lock.lock()
        outbox.offer(input: data, seq: seq)
        lock.unlock()
        pump()
    }

    func offer(command data: Data) {
        guard data.count <= LinkWire.maxMessage else { return }
        lock.lock()
        outbox.offer(command: data)
        lock.unlock()
        pump()
    }

    func answered(_ seq: UInt32) {
        lock.lock()
        outbox.answered(seq)
        lock.unlock()
        pump()
    }

    func close() {
        lock.lock()
        let first = phase != .closed
        phase = .closed
        lock.unlock()
        if first { onClose?() }
    }

    private func accept(_ message: Data) -> Bool {
        lock.lock()
        let current = phase
        lock.unlock()
        switch current {
        case .closed:
            return false
        case .open:
            onPacket?(message)
            return true
        case .greeting:
            guard let hello = HelloPacket(message), hello.matches(identity, on: kind) else { return false }
            if !speaksFirst { greet() }
            lock.lock()
            phase = .open
            lock.unlock()
            onOpen?()
            pump()
            return true
        }
    }

    private func greet() {
        lock.lock()
        writing = true
        lock.unlock()
        write(StreamFramer.frame(HelloPacket(link: kind, identity: identity).encoded))
    }

    private func pump() {
        lock.lock()
        guard phase == .open, !writing, let next = outbox.next(now: clock()) else {
            lock.unlock()
            return
        }
        writing = true
        lock.unlock()
        write(StreamFramer.frame(next))
    }
}
