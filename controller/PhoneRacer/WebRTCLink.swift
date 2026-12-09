import Foundation
import WebRTC

/// The phone's side of a pairing with the web build of the game. A browser
/// cannot receive UDP, so the phone and the page meet in a room on the pairing
/// server (web/signal), where the page offers a WebRTC connection and the phone
/// answers. They then talk directly over a data channel that is unordered and
/// never retransmits, carrying exactly the packets ControllerLink sends over UDP
/// to the desktop game.
final class WebRTCLink: NSObject, @unchecked Sendable {
    /// Same numbers as the page (game/scripts/input/web_phone_link.gd): the
    /// channel is negotiated with a fixed id, so neither side waits to be told.
    static let channelId: Int32 = 0
    static let stunServers = ["stun:stun.cloudflare.com:3478", "stun:stun.l.google.com:19302"]

    var onPacket: ((Data) -> Void)?
    var onState: ((String) -> Void)?

    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory()
    }()

    private let signal: URL
    private let room: String
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "controller.webrtc", qos: .userInteractive)
    private lazy var session = URLSession(configuration: .default)
    private var socket: URLSessionWebSocketTask?
    private var peer: RTCPeerConnection?
    private var channel: RTCDataChannel?
    private var closed = false
    private var retry = 1.0

    init(signal: URL, room: String) {
        self.signal = signal
        self.room = room
    }

    func start() {
        queue.async { self.connectSignal() }
    }

    func close() {
        lock.lock()
        closed = true
        let socket = self.socket
        let peer = self.peer
        let channel = self.channel
        self.socket = nil
        self.peer = nil
        self.channel = nil
        lock.unlock()
        socket?.cancel(with: .goingAway, reason: nil)
        channel?.close()
        peer?.close()
    }

    var isOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return channel?.readyState == .open
    }

    func send(_ data: Data) {
        lock.lock()
        let channel = self.channel
        lock.unlock()
        guard let channel, channel.readyState == .open else { return }
        channel.sendData(RTCDataBuffer(data: data, isBinary: true))
    }

    // MARK: Signalling

    private func connectSignal() {
        lock.lock()
        let done = closed
        lock.unlock()
        guard !done else { return }
        guard var parts = URLComponents(url: signal.appendingPathComponent("room").appendingPathComponent(room), resolvingAgainstBaseURL: false) else { return }
        parts.queryItems = [URLQueryItem(name: "role", value: "phone")]
        guard let url = parts.url else { return }
        let task = session.webSocketTask(with: url)
        lock.lock()
        socket = task
        lock.unlock()
        onState?("Looking for the game in room \(room)…")
        task.resume()
        receiveSignal(task)
    }

    private func receiveSignal(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message {
                    self.queue.async {
                        self.retry = 1.0
                        self.handleSignal(text)
                    }
                }
                self.receiveSignal(task)
            case .failure:
                self.queue.async { self.signalFailed(task) }
            }
        }
    }

    private func signalFailed(_ task: URLSessionWebSocketTask) {
        lock.lock()
        let current = socket === task && !closed
        if current { socket = nil }
        lock.unlock()
        guard current else { return }
        onState?("Pairing server unreachable, retrying…")
        let delay = retry
        retry = min(retry * 2, 15)
        queue.asyncAfter(deadline: .now() + delay) { self.connectSignal() }
    }

    private func sendSignal(_ message: [String: Any]) {
        guard let body = try? JSONSerialization.data(withJSONObject: message), let text = String(data: body, encoding: .utf8) else { return }
        lock.lock()
        let socket = self.socket
        lock.unlock()
        socket?.send(.string(text)) { _ in }
    }

    private func handleSignal(_ text: String) {
        guard let message = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              let type = message["type"] as? String else { return }
        switch type {
        case "offer":
            if let sdp = message["sdp"] as? String { answer(sdp) }
        case "candidate":
            guard let candidate = message["candidate"] as? String else { return }
            let index = (message["index"] as? NSNumber)?.int32Value ?? 0
            let mid = message["mid"] as? String
            lock.lock()
            let peer = self.peer
            lock.unlock()
            peer?.add(RTCIceCandidate(sdp: candidate, sdpMLineIndex: index, sdpMid: mid)) { _ in }
        case "peer":
            onState?("Connecting to the game…")
        case "left":
            onState?("The game's page closed; waiting for it…")
        default:
            break
        }
    }

    // MARK: Peer connection

    private func answer(_ sdp: String) {
        let config = RTCConfiguration()
        config.iceServers = [RTCIceServer(urlStrings: Self.stunServers)]
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: self) else { return }
        let dc = RTCDataChannelConfiguration()
        dc.isNegotiated = true
        dc.channelId = Self.channelId
        dc.isOrdered = false
        dc.maxRetransmits = 0
        let channel = pc.dataChannel(forLabel: "racer", configuration: dc)
        channel?.delegate = self
        lock.lock()
        let old = (peer, self.channel)
        peer = pc
        self.channel = channel
        lock.unlock()
        old.1?.close()
        old.0?.close()
        pc.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: sdp)) { [weak self, weak pc] error in
            guard let self, let pc, error == nil else { return }
            pc.answer(for: constraints) { description, _ in
                guard let description else { return }
                pc.setLocalDescription(description) { error in
                    guard error == nil else { return }
                    self.sendSignal(["type": "answer", "sdp": description.sdp])
                }
            }
        }
    }
}

extension WebRTCLink: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        sendSignal(["type": "candidate", "mid": candidate.sdpMid ?? "0", "index": candidate.sdpMLineIndex, "candidate": candidate.sdp])
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        switch newState {
        case .failed: onState?("Could not reach the game's browser; is the phone on the same Wi-Fi?")
        case .disconnected: onState?("Connection to the game dropped…")
        default: break
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}

extension WebRTCLink: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        if dataChannel.readyState == .open {
            onState?("Connected to the game in the browser")
        }
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        onPacket?(buffer.data)
    }
}
