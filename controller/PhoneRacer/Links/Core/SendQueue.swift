import Foundation

struct SendPacer {
    static let perSecond = 250.0
    static let burst = 4.0
    static let repeatReserve = 2.0

    private var tokens = SendPacer.burst
    private var last: UInt64?

    mutating func spend(now: UInt64) {
        refill(now)
        tokens = max(tokens - 1, -Self.burst)
    }

    mutating func allowMove(now: UInt64) -> Bool {
        take(now, reserve: 1)
    }

    mutating func allowRepeat(now: UInt64) -> Bool {
        take(now, reserve: Self.repeatReserve)
    }

    private mutating func take(_ now: UInt64, reserve: Double) -> Bool {
        refill(now)
        guard tokens >= reserve else { return false }
        tokens -= 1
        return true
    }

    private mutating func refill(_ now: UInt64) {
        if let last { tokens = min(Self.burst, tokens + Double(elapsed(from: last, to: now)) * Self.perSecond / 1e6) }
        last = max(last ?? now, now)
    }
}

struct StreamOutbox {
    static let stuckAfter: UInt64 = 250_000
    static let maxCommands = 256

    let window: Int
    private var input: (seq: UInt32, data: Data)?
    private var commands: [Data] = []
    private var unanswered: [(seq: UInt32, at: UInt64)] = []
    private var commandTurn = false

    init(window: Int) {
        self.window = window
    }

    mutating func offer(input data: Data, seq: UInt32) {
        if let waiting = input, Int32(bitPattern: seq &- waiting.seq) < 0 { return }
        input = (seq, data)
    }

    mutating func offer(command data: Data) {
        guard commands.count < Self.maxCommands else { return }
        commands.append(data)
    }

    mutating func answered(_ seq: UInt32) {
        unanswered.removeAll { Int32(bitPattern: seq &- $0.seq) >= 0 }
    }

    mutating func next(now: UInt64) -> Data? {
        if commandTurn, !commands.isEmpty {
            commandTurn = false
            return commands.removeFirst()
        }
        if let waiting = input, hasRoom(now) {
            input = nil
            commandTurn = true
            unanswered.append((waiting.seq, now))
            if unanswered.count > window { unanswered.removeFirst() }
            return waiting.data
        }
        return commands.isEmpty ? nil : commands.removeFirst()
    }

    private func hasRoom(_ now: UInt64) -> Bool {
        guard unanswered.count >= window, let newest = unanswered.last else { return true }
        return elapsed(from: newest.at, to: now) >= Self.stuckAfter
    }
}
