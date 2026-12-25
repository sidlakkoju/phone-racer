import Foundation
import Network

private func lowDelayTcp() -> NWParameters {
    let tcp = NWProtocolTCP.Options()
    tcp.noDelay = true
    tcp.connectionTimeout = 3
    let params = NWParameters(tls: nil, tcp: tcp)
    params.serviceClass = .interactiveVoice
    return params
}

final class TcpPipe: @unchecked Sendable {
    private(set) var session: StreamSession!
    private let connection: NWConnection
    private var greeted = false

    init(_ connection: NWConnection, link: StreamLink, speaksFirst: Bool, onClosed: @escaping (TcpPipe) -> Void) {
        self.connection = connection
        session = StreamSession(kind: link.kind, identity: link.identity, speaksFirst: speaksFirst, window: 8, clock: PhoneLink.nowMicros) { [weak self] data in
            connection.send(content: data, completion: .contentProcessed { error in
                if error == nil { self?.session.wrote() } else { self?.session.close() }
            })
        }
        session.onOpen = { [weak self, weak link] in
            guard let self, let link else { return }
            link.adopt(self.session)
        }
        session.onPacket = { [weak link] in link?.onPacket?($0) }
        session.onClose = { [weak self, weak link] in
            connection.cancel()
            guard let self else { return }
            link?.drop(self.session)
            onClosed(self)
        }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.greet()
            case .failed, .cancelled:
                self?.session.close()
            default:
                break
            }
        }
        connection.start(queue: link.queue)
        link.queue.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, !self.session.isOpen else { return }
            self.session.close()
        }
    }

    private func greet() {
        guard !greeted else { return }
        greeted = true
        session.start()
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let data { self.session.received(data) }
            if complete || error != nil {
                self.session.close()
            } else {
                self.receive()
            }
        }
    }
}

final class UsbLink: StreamLink, @unchecked Sendable {
    private var listener: NWListener?
    private var pipes: [TcpPipe] = []
    private var closed = true

    init(identity: HostIdentity, queue: DispatchQueue) {
        super.init(kind: .usb, identity: identity, queue: queue)
    }

    override func open() {
        queue.async {
            self.closed = false
            self.listen()
        }
    }

    override func close() {
        queue.async {
            self.closed = true
            self.listener?.cancel()
            self.listener = nil
            self.pipes.forEach { $0.session.close() }
        }
    }

    private func listen() {
        guard !closed, listener == nil else { return }
        let params = lowDelayTcp()
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: LinkWire.usbPort)!)
        guard let next = try? NWListener(using: params) else { return retry() }
        listener = next
        next.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        next.stateUpdateHandler = { [weak self, weak next] state in
            guard let self, let next, self.listener === next, case .failed = state else { return }
            next.cancel()
            self.listener = nil
            self.retry()
        }
        next.start(queue: queue)
    }

    private func retry() {
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.listen() }
    }

    private func accept(_ conn: NWConnection) {
        guard !closed, pipes.count < 4 else { return conn.cancel() }
        pipes.append(TcpPipe(conn, link: self, speaksFirst: false) { [weak self] pipe in
            self?.queue.async { self?.pipes.removeAll { $0 === pipe } }
        })
    }
}

final class DirectLink: StreamLink, @unchecked Sendable {
    private var browser: NWBrowser?
    private var endpoint: NWEndpoint?
    private var pipe: TcpPipe?
    private var closed = true

    init(identity: HostIdentity, queue: DispatchQueue) {
        super.init(kind: .p2p, identity: identity, queue: queue)
    }

    override func open() {
        queue.async {
            self.closed = false
            self.browse()
        }
    }

    override func close() {
        queue.async {
            self.closed = true
            self.browser?.cancel()
            self.browser = nil
            self.endpoint = nil
            self.pipe?.session.close()
        }
    }

    private func browse() {
        guard !closed, browser == nil else { return }
        let params = NWParameters()
        params.includePeerToPeer = true
        let next = NWBrowser(for: .bonjour(type: LinkWire.bonjourType, domain: nil), using: params)
        browser = next
        next.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            self.endpoint = results.map(\.endpoint).first {
                if case .service(let name, _, _, _) = $0 { return name == self.identity.idHex }
                return false
            }
            self.connect()
        }
        next.stateUpdateHandler = { [weak self, weak next] state in
            guard let self, let next, self.browser === next, case .failed = state else { return }
            next.cancel()
            self.browser = nil
            self.queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.browse() }
        }
        next.start(queue: queue)
    }

    private func connect() {
        guard !closed, pipe == nil, let endpoint else { return }
        let params = lowDelayTcp()
        params.includePeerToPeer = true
        pipe = TcpPipe(NWConnection(to: endpoint, using: params), link: self, speaksFirst: true) { [weak self] pipe in
            self?.queue.async {
                guard let self, self.pipe === pipe else { return }
                self.pipe = nil
                self.queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.connect() }
            }
        }
    }
}
