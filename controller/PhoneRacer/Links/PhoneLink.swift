import Foundation

class PhoneLink: @unchecked Sendable {
    let kind: LinkKind
    let queue: DispatchQueue
    var onReady: ((Bool) -> Void)?
    var onPacket: ((Data) -> Void)?
    var onNote: ((String) -> Void)?

    init(kind: LinkKind, queue: DispatchQueue) {
        self.kind = kind
        self.queue = queue
    }

    func open() {}
    func close() {}
    func redial() {}
    func send(input data: Data, seq: UInt32) {}
    func send(command data: Data) {}
    func answered(_ seq: UInt32) {}

    static func nowMicros() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds / 1000
    }
}

class StreamLink: PhoneLink, @unchecked Sendable {
    let identity: HostIdentity
    private let lock = NSLock()
    private var current: StreamSession?

    init(kind: LinkKind, identity: HostIdentity, queue: DispatchQueue) {
        self.identity = identity
        super.init(kind: kind, queue: queue)
    }

    var session: StreamSession? {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func adopt(_ next: StreamSession) {
        lock.lock()
        let old = current
        current = next
        lock.unlock()
        if old != nil { onReady?(false) }
        old?.close()
        onReady?(true)
    }

    @discardableResult
    func drop(_ session: StreamSession) -> Bool {
        lock.lock()
        let wasCurrent = current === session
        if wasCurrent { current = nil }
        lock.unlock()
        if wasCurrent { onReady?(false) }
        return wasCurrent
    }

    override func send(input data: Data, seq: UInt32) {
        session?.offer(input: data, seq: seq)
    }

    override func send(command data: Data) {
        session?.offer(command: data)
    }

    override func answered(_ seq: UInt32) {
        session?.answered(seq)
    }

    override func redial() {
        session?.close()
    }
}
