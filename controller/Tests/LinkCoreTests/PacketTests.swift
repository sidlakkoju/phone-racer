import XCTest
@testable import LinkCore

final class PacketTests: XCTestCase {
    func testPairingWithIdentity() throws {
        let p = try XCTUnwrap(PairingPayload(string: "phoneracer://pair?hosts=10.0.0.2,192.168.1.4&port=5000&id=0011223344556677&key=8899AABBccddeeff"))
        XCTAssertEqual(p.hosts, ["10.0.0.2", "192.168.1.4"])
        XCTAssertEqual(p.port, 5000)
        XCTAssertEqual(p.identity?.id, [0, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77])
        XCTAssertEqual(p.identity?.keyHex, "8899aabbccddeeff")
        XCTAssertFalse(p.isWeb)
    }

    func testOlderAndWebCodesStillWork() throws {
        let old = try XCTUnwrap(PairingPayload(string: "phoneracer://pair?hosts=%2010.0.0.2%20,"))
        XCTAssertEqual(old, PairingPayload(hosts: ["10.0.0.2"], port: 47800))
        XCTAssertNil(old.identity)
        let web = try XCTUnwrap(PairingPayload(string: "phoneracer://pair?room=ABCD&signal=wss://pair.example.com"))
        XCTAssertTrue(web.isWeb)
        XCTAssertEqual(web.room, "ABCD")
        XCTAssertNil(PairingPayload(string: "phoneracer://pair?port=1"))
        XCTAssertNil(PairingPayload(string: "https://pair?hosts=10.0.0.2"))
    }

    func testBadIdentityIsNoIdentity() {
        for query in ["id=0011223344556677", "key=0011223344556677", "id=00112233445566&key=0011223344556677",
                      "id=001122334455667g&key=0011223344556677", "id=0011223344556677&key=00112233445566778",
                      "id=+011223344556677&key=0011223344556677", "id=&key="] {
            let p = PairingPayload(string: "phoneracer://pair?hosts=10.0.0.2&" + query)
            XCTAssertEqual(p?.hosts, ["10.0.0.2"], query)
            XCTAssertNil(p?.identity, query)
        }
    }

    func testCableOnlyCodeNeedsNoAddress() {
        let p = PairingPayload(string: "phoneracer://pair?hosts=&port=47800&id=0011223344556677&key=0011223344556677")
        XCTAssertEqual(p?.hosts, [])
        XCTAssertNotNil(p?.identity)
    }

    func testInputPacketLayout() {
        let packet = InputPacket(seq: 0x01020304, sentAt: 0x1122334455667788, steer: 1, throttle: 0.5, brake: 0.25, buttons: 0x801,
                                 orbitYaw: 2, orbitPitch: 3, orbitZoom: 4, inclination: 5, heading: 6, stickX: -1, stickY: 1, eventAt: 0x99)
        let data = packet.encoded(session: 0xAABBCCDDEEFF0011, link: 2, standby: true, clockOffset: -5)
        XCTAssertEqual(data.count, 88)
        XCTAssertEqual(Array(data[0..<8]), [0x52, 0x50, 1, 1, 4, 3, 2, 1])
        XCTAssertEqual(data.read(8, as: UInt64.self), 0x1122334455667788)
        let floats = stride(from: 16, to: 28, by: 4).map { Float(bitPattern: data.read($0, as: UInt32.self)) }
        XCTAssertEqual(floats, [1, 0.5, 0.25])
        XCTAssertEqual(data.read(28, as: UInt32.self), 0x801)
        let rest = stride(from: 32, to: 60, by: 4).map { Float(bitPattern: data.read($0, as: UInt32.self)) }
        XCTAssertEqual(rest, [2, 3, 4, 5, 6, -1, 1])
        XCTAssertEqual(data.read(60, as: UInt64.self), 0xAABBCCDDEEFF0011)
        XCTAssertEqual(data[68], 2)
        XCTAssertEqual(data[69], 3)
        XCTAssertEqual(data.read(70, as: UInt16.self), 0)
        XCTAssertEqual(data.read(72, as: UInt64.self), 0x99)
        XCTAssertEqual(data.read(80, as: Int64.self), -5)
        let unknown = packet.encoded(session: 1, link: 1, standby: false, clockOffset: nil)
        XCTAssertEqual(unknown[69], 0)
        XCTAssertEqual(unknown.read(80, as: Int64.self), 0)
    }

    private func echo(type: UInt8 = 2, full: Bool) -> Data {
        var data = LinkWire.header(type)
        data.put(UInt32(7))
        data.put(UInt64(1_000))
        data.put(UInt32(40))
        data.put(UInt32(0))
        if full { data.put(UInt64(123_456)) }
        return data
    }

    func testEchoSizes() throws {
        let short = try XCTUnwrap(EchoPacket(echo(full: false)))
        XCTAssertEqual(short.seq, 7)
        XCTAssertNil(short.arrival)
        XCTAssertEqual(short.roundTrip(receivedAt: 3_000), 1_960)
        XCTAssertEqual(short.roundTrip(receivedAt: 1_010), 0)
        XCTAssertNil(short.roundTrip(receivedAt: 999))
        let full = try XCTUnwrap(EchoPacket(echo(full: true)))
        XCTAssertEqual(full.arrival, 123_456)
        XCTAssertFalse(full.busy)
        XCTAssertEqual(EchoPacket(echo(type: 9, full: false))?.busy, true)
        XCTAssertNil(EchoPacket(echo(full: false).dropLast()))
        XCTAssertNil(EchoPacket(echo(type: 6, full: true)))
        let sliced = (Data([1, 2, 3]) + echo(full: true)).dropFirst(3)
        XCTAssertEqual(EchoPacket(sliced)?.arrival, 123_456)
    }

    func testHello() throws {
        let identity = try XCTUnwrap(HostIdentity(id: "0102030405060708", key: "1112131415161718"))
        let data = HelloPacket(link: .ble, identity: identity).encoded
        XCTAssertEqual(Array(data), [0x52, 0x50, 1, 16, 1, 4, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18])
        let hello = try XCTUnwrap(HelloPacket(data))
        XCTAssertTrue(hello.matches(identity, on: .ble))
        XCTAssertFalse(hello.matches(identity, on: .usb))
        let other = try XCTUnwrap(HostIdentity(id: "0102030405060708", key: "1112131415161719"))
        XCTAssertFalse(hello.matches(other, on: .ble))
        XCTAssertNil(HelloPacket(data.dropLast()))
    }

    func testBluetoothService() {
        XCTAssertEqual(LinkWire.bluetoothService(id: [1, 2, 3, 4, 5, 6, 7, 8], psm: 0x00C1),
                       [0x52, 0x52, 0x43, 0x4C, 0x4B, 0x31, 1, 2, 3, 4, 5, 6, 7, 8, 0, 0xC1])
    }

    func testFramingSurvivesAnySplit() throws {
        let messages = [Data([1]), Data(repeating: 7, count: 2048), Data([9, 9, 9])]
        let stream = messages.map(StreamFramer.frame).reduce(Data(), +)
        for size in [1, 2, 3, 100, 5000] {
            var framer = StreamFramer()
            var got: [Data] = []
            var rest = stream
            while !rest.isEmpty {
                got += try framer.push(rest.prefix(size))
                rest = rest.dropFirst(size)
            }
            XCTAssertEqual(got, messages)
        }
    }

    func testBadLengthsCloseTheStream() {
        var empty = StreamFramer()
        XCTAssertThrowsError(try empty.push(Data([0, 0])))
        var huge = StreamFramer()
        XCTAssertThrowsError(try huge.push(Data([1, 8])))
    }
}
