import Foundation

enum LinkKind: UInt8, CaseIterable {
    case usb = 1, lan = 2, p2p = 3, ble = 4

    var title: String {
        switch self {
        case .usb: return "USB"
        case .lan: return "WI-FI"
        case .p2p: return "DIRECT"
        case .ble: return "BLUETOOTH"
        }
    }

    var isStream: Bool { self != .lan }
}

enum LinkWire {
    static let magic: UInt16 = 0x5052
    static let version: UInt8 = 1
    static let typeInput: UInt8 = 1
    static let typeEcho: UInt8 = 2
    static let typeBusy: UInt8 = 9
    static let typeBye: UInt8 = 10
    static let typeHello: UInt8 = 16
    static let maxMessage = 2048
    static let usbPort: UInt16 = 47802
    static let bonjourType = "_roadster-link._tcp"
    static let bluetoothPrefix: [UInt8] = Array("RRCLK1".utf8)

    static func header(_ type: UInt8) -> Data {
        var data = Data(capacity: InputPacket.size)
        data.put(magic)
        data.put(version)
        data.put(type)
        return data
    }

    static func type(of data: Data) -> UInt8? {
        guard data.count >= 4, data.read(0, as: UInt16.self) == magic, data.read(2, as: UInt8.self) == version else { return nil }
        return data.read(3, as: UInt8.self)
    }

    static func bluetoothService(id: [UInt8], psm: UInt16) -> [UInt8] {
        bluetoothPrefix + id + [UInt8(psm >> 8), UInt8(psm & 255)]
    }
}

extension Data {
    mutating func put<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    mutating func put(_ value: Float) {
        put(value.bitPattern)
    }

    func read<T: FixedWidthInteger>(_ offset: Int, as type: T.Type) -> T {
        withUnsafeBytes { T(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: T.self)) }
    }
}

struct InputPacket: Equatable {
    static let size = 88
    static let flagStandby: UInt8 = 1
    static let flagClockKnown: UInt8 = 2

    var seq: UInt32 = 0
    var sentAt: UInt64 = 0
    var steer: Float = 0
    var throttle: Float = 0
    var brake: Float = 0
    var buttons: UInt32 = 0
    var orbitYaw: Float = 0
    var orbitPitch: Float = 0
    var orbitZoom: Float = 1
    var inclination: Float = 0
    var heading: Float = 0
    var stickX: Float = 0
    var stickY: Float = 0
    var eventAt: UInt64 = 0
    /// `eventAt` is a touch's own time. Not sent.
    var fromTouch = false

    func encoded(session: UInt64, link: UInt8, standby: Bool, clockOffset: Int64?) -> Data {
        var data = LinkWire.header(LinkWire.typeInput)
        data.put(seq)
        data.put(sentAt)
        data.put(steer)
        data.put(throttle)
        data.put(brake)
        data.put(buttons)
        data.put(orbitYaw)
        data.put(orbitPitch)
        data.put(orbitZoom)
        data.put(inclination)
        data.put(heading)
        data.put(stickX)
        data.put(stickY)
        data.put(session)
        data.put(link)
        data.put((standby ? Self.flagStandby : 0) | (clockOffset == nil ? 0 : Self.flagClockKnown))
        data.put(UInt16(0))
        data.put(eventAt)
        data.put(clockOffset ?? 0)
        return data
    }
}

struct EchoPacket: Equatable {
    static let shortSize = 24
    static let fullSize = 32

    let seq: UInt32
    let sentAt: UInt64
    let hold: UInt32
    let arrival: UInt64?
    let busy: Bool

    init?(_ data: Data) {
        guard let type = LinkWire.type(of: data), type == LinkWire.typeEcho || type == LinkWire.typeBusy,
              data.count >= Self.shortSize else { return nil }
        seq = data.read(4, as: UInt32.self)
        sentAt = data.read(8, as: UInt64.self)
        hold = data.read(16, as: UInt32.self)
        arrival = data.count >= Self.fullSize ? data.read(24, as: UInt64.self) : nil
        busy = type == LinkWire.typeBusy
    }

    func roundTrip(receivedAt now: UInt64) -> UInt64? {
        guard now >= sentAt else { return nil }
        let total = now - sentAt
        return total - min(total, UInt64(hold))
    }
}

struct HelloPacket: Equatable {
    static let size = 24
    static let version: UInt8 = 1

    let link: LinkKind
    let id: [UInt8]
    let key: [UInt8]

    init(link: LinkKind, identity: HostIdentity) {
        self.link = link
        id = identity.id
        key = identity.key
    }

    init?(_ data: Data) {
        guard data.count >= Self.size, LinkWire.type(of: data) == LinkWire.typeHello,
              data.read(4, as: UInt8.self) == Self.version,
              let link = LinkKind(rawValue: data.read(5, as: UInt8.self)) else { return nil }
        self.link = link
        let bytes = [UInt8](data)
        id = Array(bytes[8..<16])
        key = Array(bytes[16..<24])
    }

    func matches(_ identity: HostIdentity, on link: LinkKind) -> Bool {
        guard self.link == link, id == identity.id, key.count == identity.key.count else { return false }
        return zip(key, identity.key).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    var encoded: Data {
        var data = LinkWire.header(LinkWire.typeHello)
        data.put(Self.version)
        data.put(link.rawValue)
        data.put(UInt16(0))
        data.append(contentsOf: id)
        data.append(contentsOf: key)
        return data
    }
}

struct StreamFramer {
    enum Failure: Error { case badLength }

    private var buffer = Data()

    static func frame(_ message: Data) -> Data {
        var data = Data(capacity: message.count + 2)
        data.put(UInt16(message.count))
        data.append(message)
        return data
    }

    mutating func push(_ bytes: Data) throws -> [Data] {
        buffer.append(bytes)
        var messages: [Data] = []
        var offset = 0
        while buffer.count - offset >= 2 {
            let length = Int(buffer.read(offset, as: UInt16.self))
            guard length > 0, length <= LinkWire.maxMessage else { throw Failure.badLength }
            guard buffer.count - offset - 2 >= length else { break }
            let start = buffer.startIndex + offset + 2
            messages.append(Data(buffer[start..<start + length]))
            offset += 2 + length
        }
        if offset > 0 { buffer = Data(buffer.dropFirst(offset)) }
        return messages
    }
}
