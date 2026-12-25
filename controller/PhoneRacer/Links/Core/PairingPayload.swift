import Foundation

struct HostIdentity: Equatable {
    static let byteCount = 8
    let id: [UInt8]
    let key: [UInt8]

    init?(id: String, key: String) {
        guard let id = Self.bytes(id), let key = Self.bytes(key) else { return nil }
        self.id = id
        self.key = key
    }

    var idHex: String { Self.hex(id) }
    var keyHex: String { Self.hex(key) }

    static func hex(_ bytes: [UInt8]) -> String {
        let digits = Array("0123456789abcdef")
        return String(bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] })
    }

    private static func bytes(_ text: String) -> [UInt8]? {
        let nibbles = text.utf8.map { c -> UInt8? in
            switch c {
            case 48...57: return c - 48
            case 65...70: return c - 55
            case 97...102: return c - 87
            default: return nil
            }
        }
        guard nibbles.count == byteCount * 2, !nibbles.contains(nil) else { return nil }
        return (0..<byteCount).map { nibbles[$0 * 2]! << 4 | nibbles[$0 * 2 + 1]! }
    }
}

struct PairingPayload: Equatable {
    static let defaultPort: UInt16 = 47800

    let hosts: [String]
    let port: UInt16
    let room: String?
    let signal: URL?
    let identity: HostIdentity?

    var isWeb: Bool { room != nil && signal != nil }

    init(hosts: [String], port: UInt16 = PairingPayload.defaultPort, identity: HostIdentity? = nil) {
        self.hosts = hosts
        self.port = port
        self.identity = identity
        self.room = nil
        self.signal = nil
    }

    init(room: String, signal: URL) {
        self.hosts = []
        self.port = Self.defaultPort
        self.identity = nil
        self.room = room
        self.signal = signal
    }

    init?(string: String) {
        guard let c = URLComponents(string: string), c.scheme == "phoneracer", c.host == "pair" else { return nil }
        let items = c.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let room = value("room"), !room.isEmpty,
           let signal = value("signal").flatMap(URL.init(string:)),
           ["ws", "wss"].contains(signal.scheme ?? "") {
            self.init(room: room, signal: signal)
            return
        }
        let hosts = (value("hosts") ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let identity = HostIdentity(id: value("id") ?? "", key: value("key") ?? "")
        guard !hosts.isEmpty || identity != nil else { return nil }
        self.init(hosts: hosts, port: value("port").flatMap(UInt16.init) ?? Self.defaultPort, identity: identity)
    }
}
