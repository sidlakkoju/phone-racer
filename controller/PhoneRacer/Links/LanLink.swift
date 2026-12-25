import Foundation
import Network

final class LanLink: PhoneLink, @unchecked Sendable {
    private let host: String
    private let port: UInt16
    private let lock = NSLock()
    private var connection: NWConnection?
    private var closed = true
    private var retryDelay = 0.25

    init(host: String, port: UInt16, queue: DispatchQueue) {
        self.host = host
        self.port = port
        super.init(kind: .lan, queue: queue)
    }

    override func open() {
        lock.lock()
        closed = false
        lock.unlock()
        dial()
    }

    override func close() {
        lock.lock()
        closed = true
        let old = connection
        connection = nil
        lock.unlock()
        old?.cancel()
    }

    override func redial() {
        dial()
    }

    override func send(input data: Data, seq: UInt32) {
        send(command: data)
    }

    override func send(command data: Data) {
        lock.lock()
        let conn = connection
        lock.unlock()
        conn?.send(content: data, completion: .idempotent)
    }

    override func answered(_ seq: UInt32) {
        lock.lock()
        retryDelay = 0.25
        lock.unlock()
    }

    private func dial() {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let params = NWParameters.udp
        params.serviceClass = .interactiveVoice
        let next = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        lock.lock()
        guard !closed else {
            lock.unlock()
            return
        }
        let old = connection
        connection = next
        lock.unlock()
        onReady?(false)
        old?.cancel()
        next.stateUpdateHandler = { [weak self, weak next] state in
            guard let self, let next, self.isCurrent(next) else { return }
            switch state {
            case .ready:
                self.onReady?(true)
            case .waiting(let error):
                self.onReady?(false)
                self.onNote?("Waiting: \(error.localizedDescription)")
            case .failed(let error):
                self.onNote?("Failed: \(error.localizedDescription)")
                self.retry(next)
            default:
                break
            }
        }
        next.betterPathUpdateHandler = { [weak self, weak next] better in
            guard better, let self, let next, self.isCurrent(next) else { return }
            self.dial()
        }
        next.start(queue: queue)
        receive(on: next)
    }

    private func isCurrent(_ conn: NWConnection) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return connection === conn
    }

    private func retry(_ conn: NWConnection) {
        lock.lock()
        guard connection === conn else {
            lock.unlock()
            return
        }
        connection = nil
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 1)
        lock.unlock()
        conn.cancel()
        onReady?(false)
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let idle = self.connection == nil && !self.closed
            self.lock.unlock()
            if idle { self.dial() }
        }
    }

    private func receive(on conn: NWConnection) {
        conn.receiveMessage { [weak self, weak conn] data, _, _, error in
            guard let self, let conn, self.isCurrent(conn) else { return }
            if let data { self.onPacket?(data) }
            if error != nil {
                self.retry(conn)
            } else {
                self.receive(on: conn)
            }
        }
    }
}
