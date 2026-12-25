import XCTest
@testable import LinkCore

final class ClockAndQueueTests: XCTestCase {
    func testOffsetComesFromTheQuickestTrip() {
        var clock = ClockOffset()
        XCTAssertNil(clock.value)
        clock.add(sentAt: 1_000_000, receivedAt: 1_010_000, hold: 0, arrival: 501_000)
        clock.add(sentAt: 1_020_000, receivedAt: 1_021_300, hold: 300, arrival: 520_500)
        XCTAssertEqual(clock.value, -500_000)
        clock.add(sentAt: 1_100_000, receivedAt: 1_130_000, hold: 0, arrival: 625_000)
        XCTAssertEqual(clock.value, -500_000)
    }

    func testOffsetFollowsDriftAndARestartedGame() {
        var clock = ClockOffset()
        for i in 0..<1000 {
            let sent = 10_000_000 + UInt64(i) * 10_000
            clock.add(sentAt: sent, receivedAt: sent + 2_000, hold: 0, arrival: sent + 1_000 + UInt64(i) / 10)
        }
        XCTAssertEqual(Double(clock.value!), 75, accuracy: 26)
        clock.add(sentAt: 30_000_000, receivedAt: 30_020_000, hold: 0, arrival: 60_000)
        XCTAssertEqual(clock.value, 60_000 - 30_010_000)
    }

    func testPercentiles() {
        var window = LatencyWindow(capacity: 100)
        for i in 0..<250 { window.add(Double(i)) }
        XCTAssertEqual(window.percentiles([0, 0.5, 0.95, 0.99, 1]), [150, 200, 244, 248, 249])
        XCTAssertEqual(LatencyWindow().percentiles([0.5]), [0])
    }

    func testMeterCountsEachInputOnce() {
        var meter = LinkMeter()
        XCTAssertNil(meter.summary(.usb))
        XCTAssertTrue(meter.firstEcho(5))
        XCTAssertFalse(meter.firstEcho(5))
        meter.add(arrival: 5_000, eventAt: 1_002_000, offset: -1_000_000)
        XCTAssertEqual(meter.summary(.usb)?.p50Ms, 3)
    }

    func testOnlyTouchesCountForTheDelay() {
        var events = EventLog()
        events.note(InputPacket(seq: 1, eventAt: 1_000))
        events.note(InputPacket(seq: 2, eventAt: 2_000, fromTouch: true))
        XCTAssertNil(events.eventAt(1))
        XCTAssertEqual(events.eventAt(2), 2_000)
    }

    func testSampleTimesThatMakeNoSenseBecomeNow() {
        XCTAssertEqual(SampleTime.micros(10, now: 10_004_000), 10_000_000)
        XCTAssertEqual(SampleTime.micros(10.1, now: 10_004_000), 10_004_000)
        XCTAssertEqual(SampleTime.micros(2, now: 10_004_000), 10_004_000)
        XCTAssertEqual(SampleTime.micros(nil, now: 5), 5)
        XCTAssertEqual(SampleTime.micros(.nan, now: 5), 5)
    }

    func testPacerHoldsAFloodTo250ASecond() {
        var pacer = SendPacer()
        var sent = 0
        for us in stride(from: UInt64(0), to: 10_000_000, by: 500) {
            if us % 10_000 == 0 {
                pacer.spend(now: us)
                sent += 1
            }
            if pacer.allowMove(now: us) { sent += 1 }
            if pacer.allowRepeat(now: us) { sent += 1 }
        }
        XCTAssertLessThanOrEqual(sent, 2_510)
        XCTAssertGreaterThan(sent, 2_400)
    }

    func testPacerLetsANormalTouchThroughAtOnce() {
        var pacer = SendPacer()
        pacer.spend(now: 0)
        XCTAssertTrue(pacer.allowMove(now: 1_000))
        XCTAssertTrue(pacer.allowRepeat(now: 4_000))
    }

    func testOutboxKeepsOnlyTheNewestInput() {
        var box = StreamOutbox(window: 2)
        box.offer(input: Data([1]), seq: 1)
        XCTAssertEqual(box.next(now: 0), Data([1]))
        box.offer(input: Data([2]), seq: 2)
        XCTAssertEqual(box.next(now: 0), Data([2]))
        for seq in UInt32(3)...9 { box.offer(input: Data([UInt8(seq)]), seq: seq) }
        box.offer(input: Data([4]), seq: 4)
        XCTAssertNil(box.next(now: 1_000))
        box.answered(1)
        XCTAssertEqual(box.next(now: 2_000), Data([9]))
        XCTAssertNil(box.next(now: 2_000))
        box.offer(input: Data([10]), seq: 10)
        XCTAssertNil(box.next(now: 3_000))
        XCTAssertEqual(box.next(now: 300_000), Data([10]))
    }

    func testOutboxKeepsEveryCommandInOrder() {
        var box = StreamOutbox(window: 8)
        box.offer(command: Data([101]))
        box.offer(command: Data([102]))
        box.offer(input: Data([1]), seq: 1)
        XCTAssertEqual(box.next(now: 0), Data([1]))
        box.offer(input: Data([2]), seq: 2)
        XCTAssertEqual(box.next(now: 0), Data([101]))
        XCTAssertEqual(box.next(now: 0), Data([2]))
        XCTAssertEqual(box.next(now: 0), Data([102]))
        XCTAssertNil(box.next(now: 0))
    }
}
