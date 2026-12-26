import XCTest
@testable import LinkCore

final class TrackListAssemblyTests: XCTestCase {
    func testOrderedListWaitsForTheLastTrack() {
        var list = TrackListAssembly<Int>()
        XCTAssertNil(list.receive([0, 1], at: 0, total: 1002, revision: 1))
        for i in 2..<1001 {
            XCTAssertNil(list.receive([i], at: i, total: 1002, revision: 1))
        }
        XCTAssertEqual(list.receive([1001], at: 1001, total: 1002, revision: 1), Array(0..<1002))
    }

    func testFirstChunkLastAndDuplicateTail() {
        var list = TrackListAssembly<Int>()
        XCTAssertNil(list.receive([4], at: 4, total: 5, revision: 2))
        XCTAssertNil(list.receive([2, 3], at: 2, total: 5, revision: 2))
        XCTAssertNil(list.receive([4], at: 4, total: 5, revision: 2))
        XCTAssertEqual(list.receive([0, 1], at: 0, total: 5, revision: 2), [0, 1, 2, 3, 4])
    }

    func testRetryReplacesThePrefixAndFillsTheGapOnlyOnce() {
        var list = TrackListAssembly<String>()
        XCTAssertNil(list.receive(["old"], at: 0, total: 3, revision: 3))
        XCTAssertNil(list.receive(["c"], at: 2, total: 3, revision: 3))
        XCTAssertNil(list.receive(["a"], at: 0, total: 3, revision: 3))
        XCTAssertEqual(list.receive(["b"], at: 1, total: 3, revision: 3), ["a", "b", "c"])
        XCTAssertNil(list.receive(["c"], at: 2, total: 3, revision: 3))
    }

    func testRevisionChangeDiscardsPendingParts() {
        var list = TrackListAssembly<Int>()
        XCTAssertNil(list.receive([0], at: 0, total: 2, revision: 7))
        XCTAssertNil(list.receive([2], at: 1, total: 2, revision: 4))
        XCTAssertEqual(list.receive([1], at: 0, total: 2, revision: 4), [1, 2])
    }

    func testEmptyAndShorterReplacementsReopenTheGap() {
        var list = TrackListAssembly<Int>()
        XCTAssertNil(list.receive([0, 1], at: 0, total: 4, revision: 1))
        XCTAssertNil(list.receive([2], at: 2, total: 4, revision: 1))
        XCTAssertNil(list.receive([], at: 0, total: 4, revision: 1))
        XCTAssertNil(list.receive([3], at: 3, total: 4, revision: 1))
        XCTAssertNil(list.receive([0], at: 0, total: 4, revision: 1))
        XCTAssertEqual(list.receive([1], at: 1, total: 4, revision: 1), [0, 1, 2, 3])
    }

    func testLongerReplacementCanSkipAnOldChunkBoundary() {
        var list = TrackListAssembly<Int>()
        XCTAssertNil(list.receive([0], at: 0, total: 4, revision: 1))
        XCTAssertNil(list.receive([1, 2], at: 1, total: 4, revision: 1))
        XCTAssertNil(list.receive([4, 5], at: 0, total: 4, revision: 1))
        XCTAssertNil(list.receive([3], at: 3, total: 4, revision: 1))
        XCTAssertEqual(list.receive([6], at: 2, total: 4, revision: 1), [4, 5, 6, 3])
    }

    func testOnlyReachableOffsetsCountEvenWhenTheTotalChanges() {
        var list = TrackListAssembly<Int>()
        XCTAssertNil(list.receive([0, 1], at: 0, total: 0, revision: 1))
        XCTAssertNil(list.receive([9, 9], at: 1, total: 3, revision: 1))
        XCTAssertNil(list.receive([2, 3], at: 2, total: Int.max, revision: 1))
        XCTAssertEqual(list.receive([9], at: -1, total: 3, revision: 1), [0, 1, 2, 3])
    }
}
