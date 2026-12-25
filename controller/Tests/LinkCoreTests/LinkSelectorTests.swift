import XCTest
@testable import LinkCore

final class LinkSelectorTests: XCTestCase {
    private typealias Sim = SimulatedLinks

    func testFirstAnswerIsPickedAtOnce() {
        let sim = Sim()
        sim.add(1, .lan, Sim.steady(20))
        sim.add(2, .lan, Sim.steady(3))
        sim.run(ms: 12)
        XCTAssertEqual(sim.selector.active, 2)
        XCTAssertLessThan(Double(sim.switches[0].at - sim.start) / 1000, 7)
    }

    func testDeadFirstAddressCostsNothing() {
        let sim = Sim()
        sim.add(1, .lan, Sim.steady(3), alive: { _ in false })
        sim.add(2, .lan, Sim.steady(3))
        sim.run(ms: 3_000)
        XCTAssertEqual(sim.switches.map(\.to), [2])
        XCTAssertLessThan(Double(sim.switches[0].at - sim.start) / 1000, 7)
        XCTAssertGreaterThan(sim.standbyPerLink[1, default: 0], 0)
    }

    func testBusyAnswerWaitsForANormalOne() {
        let sim = Sim()
        sim.add(1, .lan, Sim.steady(2), busy: true)
        sim.add(2, .lan, Sim.steady(6))
        sim.run(ms: 100)
        XCTAssertEqual(sim.switches.map(\.to), [2])
        let alone = Sim()
        alone.add(1, .lan, Sim.steady(2), busy: true)
        alone.run(ms: 500)
        XCTAssertEqual(alone.selector.active, 1)
    }

    func testMovesToAClearlyFasterLinkAfterAboutASecond() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(0.6), alive: { $0 >= 10_000_000 + 2_000_000 })
        sim.add(2, .lan, Sim.steady(3))
        sim.run(ms: 5_000)
        XCTAssertEqual(sim.switches.map(\.to), [2, 1])
        let took = Double(sim.switches[1].at - sim.at(2_000)) / 1000
        XCTAssertGreaterThan(took, 1_000)
        XCTAssertLessThan(took, 2_200)
        XCTAssertTrue(sim.sentTimes.allSatisfy { $0.value + 10_000 > sim.now || sim.arrivals[$0.key] != nil })
    }

    func testStandbyLinksGetTenProbesASecond() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(0.6))
        sim.add(2, .lan, Sim.steady(3))
        sim.add(3, .ble, Sim.steady(12, jitter: 4))
        sim.run(ms: 10_000)
        XCTAssertEqual(sim.selector.active, 1)
        XCTAssertEqual(Double(sim.standbyPerLink[2, default: 0]), 100, accuracy: 3)
        XCTAssertEqual(Double(sim.standbyPerLink[3, default: 0]), 100, accuracy: 3)
        XCTAssertNil(sim.standbyPerLink[1])
    }

    func testFailsOverFastAndLosesNoInput() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(0.6), alive: { $0 < 10_000_000 + 4_003_000 })
        sim.add(2, .lan, Sim.steady(3))
        sim.run(ms: 6_000)
        XCTAssertEqual(sim.switches.map(\.to), [1, 2])
        let took = Double(sim.switches[1].at - sim.at(4_003)) / 1000
        XCTAssertGreaterThan(took, 100)
        XCTAssertLessThan(took, 175)
        let death = sim.at(4_003)
        let missing = sim.sentTimes.filter { $0.value > death && $0.value < sim.at(5_900) && sim.arrivals[$0.key] == nil }
        XCTAssertLessThanOrEqual(missing.count, 8)
        let firstHedged = sim.sentTimes.filter { $0.value > death && sim.arrivals[$0.key] != nil }.map(\.value).min()!
        XCTAssertLessThan(Double(firstHedged - death) / 1000, 101)
        let afterHedge = sim.sentTimes.filter { $0.value >= death + 75_000 && $0.value < sim.at(5_900) }
        XCTAssertTrue(afterHedge.allSatisfy { sim.arrivals[$0.key] != nil })
    }

    func testShortStallHedgesWithoutSwitching() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(0.6), alive: { !(14_000_000..<14_100_000).contains($0) })
        sim.add(2, .lan, Sim.steady(3))
        sim.run(ms: 8_000)
        XCTAssertEqual(sim.switches.map(\.to), [1])
        let standbyDuringCalm = 80
        XCTAssertGreaterThan(sim.standbyPerLink[2, default: 0], standbyDuringCalm)
    }

    func testClosedStreamIsLeftAtOnce() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(0.6))
        sim.add(2, .lan, Sim.steady(3))
        sim.run(ms: 3_000)
        XCTAssertEqual(sim.selector.active, 1)
        sim.selector.setReady(1, false, now: sim.now)
        sim.run(ms: 25)
        XCTAssertEqual(sim.selector.active, 2)
    }

    private func checkNoFlapping(_ seeds: ClosedRange<UInt64>, line: UInt = #line) {
        let noisy: (inout Dice, UInt64) -> Double = { dice, _ in
            2 + dice.between(0, 3) + (dice.next() < 0.05 ? dice.between(0, 25) : 0)
        }
        for seed in seeds {
            let sim = Sim(seed: seed * 7_919)
            sim.add(1, .lan, noisy, loss: 0.01)
            sim.add(2, .lan, noisy, loss: 0.01)
            sim.run(ms: 60_000)
            XCTAssertLessThanOrEqual(sim.switches.count, 2, "seed \(seed): \(sim.switches)", line: line)
        }
    }

    func testNoisyTimesDoNotFlapA() { checkNoFlapping(1...5) }
    func testNoisyTimesDoNotFlapB() { checkNoFlapping(6...10) }
    func testNoisyTimesDoNotFlapC() { checkNoFlapping(11...15) }
    func testNoisyTimesDoNotFlapD() { checkNoFlapping(16...20) }

    func testAlmostEqualLinksStayPut() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(3))
        sim.add(2, .lan, Sim.steady(2.8))
        sim.run(ms: 20_000)
        XCTAssertEqual(sim.switches.count, 1)
    }

    func testNearTieAfterAFailurePrefersTheStartingOrder() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(0.5), alive: { $0 < 14_000_000 })
        sim.add(2, .lan, Sim.steady(5.1))
        sim.add(3, .ble, Sim.steady(5))
        sim.run(ms: 6_000)
        XCTAssertEqual(sim.switches.map(\.to), [1, 2])
    }

    func testJitterAndLossCountAgainstALink() {
        let sim = Sim()
        let jittery: (inout Dice, UInt64) -> Double = { dice, _ in dice.next() < 0.3 ? 30 : 4 }
        sim.add(1, .lan, jittery, loss: 0.1)
        sim.add(2, .ble, Sim.steady(9))
        sim.run(ms: 8_000)
        XCTAssertEqual(sim.selector.active, 2)
    }

    func testReturnsToABetterLinkOnceItHasProvedItself() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(0.6), alive: { !(14_000_000..<16_000_000).contains($0) })
        sim.add(2, .lan, Sim.steady(3))
        sim.run(ms: 10_000)
        XCTAssertEqual(sim.switches.map(\.to), [1, 2, 1])
        let took = Double(sim.switches[2].at - 16_000_000) / 1000
        XCTAssertGreaterThan(took, 2_000)
        XCTAssertLessThan(took, 3_000)
    }

    func testALinkThatKeepsDroppingIsNotTakenBack() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(0.6), alive: { $0 < 13_000_000 || $0 % 1_500_000 < 1_000_000 })
        sim.add(2, .lan, Sim.steady(3))
        sim.run(ms: 20_000)
        XCTAssertEqual(sim.switches.map(\.to), [1, 2])
    }

    func testDirectStaysColdWhileAnythingAnswers() {
        let sim = Sim()
        sim.add(1, .ble, Sim.steady(15, jitter: 5))
        sim.add(2, .p2p, Sim.steady(3))
        sim.run(ms: 20_000)
        XCTAssertEqual(sim.directStarts, 0)
        XCTAssertEqual(sim.selector.active, 1)
    }

    func testDirectStartsAfterASecondAndStopsOnceWifiIsSteady() {
        let sim = Sim()
        sim.add(1, .lan, Sim.steady(3), alive: { $0 >= 16_000_000 })
        sim.add(2, .p2p, Sim.steady(4))
        sim.run(ms: 950)
        XCTAssertEqual(sim.directStarts, 0)
        sim.run(ms: 250)
        XCTAssertEqual(sim.directStarts, 1)
        XCTAssertEqual(sim.selector.active, 2)
        sim.run(ms: 10_800)
        XCTAssertEqual(sim.selector.active, 1)
        XCTAssertEqual(sim.directStops, 1)
        XCTAssertFalse(sim.selector.wantsDirect)
    }

    func testOldGameUsesOneLinkOnly() {
        let sim = Sim()
        sim.add(1, .lan, Sim.steady(3), full: false, alive: { $0 < 14_000_000 })
        sim.add(2, .lan, Sim.steady(8), full: false)
        sim.run(ms: 50)
        XCTAssertEqual(sim.selector.active, 1)
        XCTAssertTrue(sim.selector.legacy)
        let before = sim.sentPerLink[2, default: 0]
        sim.run(ms: 3_900)
        XCTAssertEqual(sim.sentPerLink[2, default: 0], before)
        XCTAssertEqual(sim.standbyPerLink, [:])
        sim.run(ms: 1_300)
        XCTAssertEqual(sim.selector.active, 1)
        sim.run(ms: 400)
        XCTAssertEqual(sim.selector.active, 2)
        XCTAssertTrue(sim.selector.legacy)
    }

    func testEverythingDeadThenBack() {
        let sim = Sim()
        let alive: (UInt64) -> Bool = { !(13_000_000..<23_000_000).contains($0) }
        sim.add(1, .usb, Sim.steady(0.6), alive: alive)
        sim.add(2, .lan, Sim.steady(3), alive: alive)
        sim.run(ms: 12_900)
        XCTAssertNil(sim.selector.active)
        XCTAssertGreaterThanOrEqual(sim.redials[2, default: 0], 4)
        sim.run(ms: 200)
        XCTAssertNotNil(sim.selector.active)
        sim.run(ms: 4_000)
        XCTAssertEqual(sim.selector.active, 1)
    }

    func testAPauseInSendingIsNotAFailure() {
        let sim = Sim()
        sim.add(1, .usb, Sim.steady(0.6))
        sim.add(2, .lan, Sim.steady(3))
        sim.run(ms: 3_000)
        sim.now += 4_000_000
        sim.run(ms: 2_000)
        XCTAssertEqual(sim.switches.map(\.to), [1])
        XCTAssertEqual(sim.redials, [:])
    }

    func testAGameThatStallsKeepsItsLink() {
        let sim = Sim()
        let alive: (UInt64) -> Bool = { !(13_000_000..<13_500_000).contains($0) }
        sim.add(1, .usb, Sim.steady(0.6), alive: alive)
        sim.add(2, .lan, Sim.steady(3), alive: alive)
        sim.run(ms: 5_000)
        XCTAssertEqual(sim.switches.map(\.to), [1])
    }
}
