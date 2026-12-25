import XCTest
@testable import LinkCore

final class StreamSessionTests: XCTestCase {
    private let identity = HostIdentity(id: "0102030405060708", key: "1112131415161718")!

    private final class Rig {
        var written: [Data] = []
        var opened = 0
        var closed = 0
        var packets: [Data] = []
        var session: StreamSession!

        init(_ kind: LinkKind, _ identity: HostIdentity, speaksFirst: Bool) {
            session = StreamSession(kind: kind, identity: identity, speaksFirst: speaksFirst, window: 8, clock: { 0 }) { [unowned self] in self.written.append($0) }
            session.onOpen = { [unowned self] in self.opened += 1 }
            session.onClose = { [unowned self] in self.closed += 1 }
            session.onPacket = { [unowned self] in self.packets.append($0) }
            session.start()
        }
    }

    private func hello(_ kind: LinkKind, _ identity: HostIdentity) -> Data {
        StreamFramer.frame(HelloPacket(link: kind, identity: identity).encoded)
    }

    func testTheGameGreetsFirstOnACable() {
        let rig = Rig(.usb, identity, speaksFirst: false)
        rig.session.offer(input: Data([1]), seq: 1)
        XCTAssertEqual(rig.written, [])
        rig.session.received(hello(.usb, identity))
        XCTAssertEqual(rig.written, [hello(.usb, identity)])
        XCTAssertEqual(rig.opened, 1)
        rig.session.wrote()
        XCTAssertEqual(rig.written.last, StreamFramer.frame(Data([1])))
    }

    func testThePhoneGreetsFirstOnPeerToPeer() {
        let rig = Rig(.p2p, identity, speaksFirst: true)
        XCTAssertEqual(rig.written, [hello(.p2p, identity)])
        XCTAssertFalse(rig.session.isOpen)
        rig.session.wrote()
        rig.session.received(hello(.p2p, identity))
        XCTAssertTrue(rig.session.isOpen)
        XCTAssertEqual(rig.written.count, 1)
    }

    func testAStrangerIsTurnedAwayWithoutAnAnswer() {
        let stranger = HostIdentity(id: "0102030405060708", key: "1112131415161700")!
        for first in [hello(.usb, stranger), hello(.ble, identity), StreamFramer.frame(LinkWire.header(6)), Data([0, 0])] {
            let rig = Rig(.usb, identity, speaksFirst: false)
            rig.session.received(first)
            XCTAssertEqual(rig.closed, 1)
            XCTAssertEqual(rig.opened, 0)
            XCTAssertEqual(rig.written, [])
            XCTAssertEqual(rig.packets, [])
        }
    }

    func testASlowStreamSendsTheNewestInputNext() {
        let rig = Rig(.usb, identity, speaksFirst: false)
        rig.session.received(hello(.usb, identity) + StreamFramer.frame(Data([42])))
        XCTAssertEqual(rig.packets, [Data([42])])
        for seq in UInt8(1)...5 { rig.session.offer(input: Data([seq]), seq: UInt32(seq)) }
        XCTAssertEqual(rig.written.count, 1)
        rig.session.wrote()
        XCTAssertEqual(rig.written.last, StreamFramer.frame(Data([5])))
        rig.session.wrote()
        XCTAssertEqual(rig.written.count, 2)
    }

    func testClosesOnce() {
        let rig = Rig(.usb, identity, speaksFirst: false)
        rig.session.close()
        rig.session.close()
        rig.session.received(hello(.usb, identity))
        XCTAssertEqual(rig.closed, 1)
        XCTAssertEqual(rig.opened, 0)
    }
}
