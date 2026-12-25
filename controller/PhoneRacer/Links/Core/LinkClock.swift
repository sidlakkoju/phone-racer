import Foundation

func elapsed(from earlier: UInt64, to later: UInt64) -> UInt64 {
    later > earlier ? later - earlier : 0
}

enum SampleTime {
    static let oldest: UInt64 = 250_000

    static func micros(_ seconds: TimeInterval?, now: UInt64) -> UInt64 {
        guard let seconds, seconds.isFinite, seconds > 0, seconds < 1e12 else { return now }
        let at = UInt64(seconds * 1e6)
        return at <= now && now - at <= oldest ? at : now
    }
}

struct ClockOffset {
    static let window: UInt64 = 5_000_000
    static let slack: UInt64 = 2_000

    private struct Sample {
        let at: UInt64
        let trip: UInt64
        let offset: Int64
    }

    private var samples: [Sample] = []

    var value: Int64? { samples.first?.offset }

    mutating func add(sentAt: UInt64, receivedAt: UInt64, hold: UInt64, arrival: UInt64) {
        guard receivedAt >= sentAt, arrival < UInt64(Int64.max) else { return }
        let hold = min(hold, receivedAt - sentAt)
        let trip = receivedAt - sentAt - hold
        let middle = sentAt + trip / 2
        let sample = Sample(at: receivedAt, trip: trip, offset: Int64(arrival) - Int64(middle))
        if let best = samples.first,
           (sample.offset - best.offset).magnitude > (sample.trip + best.trip) / 2 + Self.slack {
            samples.removeAll(keepingCapacity: true)
        }
        while let last = samples.last, last.trip >= sample.trip { samples.removeLast() }
        samples.append(sample)
        while samples.count > 1, elapsed(from: samples[0].at, to: receivedAt) > Self.window { samples.removeFirst() }
    }

    mutating func reset() {
        samples.removeAll()
    }
}

struct LatencyWindow {
    private let capacity: Int
    private var values: [Double] = []
    private var next = 0

    init(capacity: Int = 512) {
        self.capacity = capacity
    }

    var isEmpty: Bool { values.isEmpty }

    mutating func add(_ value: Double) {
        if values.count < capacity {
            values.append(value)
        } else {
            values[next] = value
        }
        next = (next + 1) % capacity
    }

    func percentiles(_ wanted: [Double]) -> [Double] {
        let sorted = values.sorted()
        return wanted.map { Self.pick($0, from: sorted) }
    }

    static func pick(_ p: Double, from sorted: [Double]) -> Double {
        guard !sorted.isEmpty else { return 0 }
        return sorted[min(sorted.count - 1, Int((p * Double(sorted.count - 1)).rounded()))]
    }
}

struct LatencySummary: Equatable {
    let link: LinkKind
    let p50Ms: Double
    let p95Ms: Double
    let p99Ms: Double
}

struct EventLog {
    private static let size = 1024
    private var slots = [(seq: UInt32, eventAt: UInt64)?](repeating: nil, count: EventLog.size)

    /// Tilt goes out 100 times a second and would hide the delay of the touches.
    mutating func note(_ input: InputPacket) {
        if input.fromTouch { note(seq: input.seq, eventAt: input.eventAt) }
    }

    mutating func note(seq: UInt32, eventAt: UInt64) {
        slots[Int(seq) % Self.size] = (seq, eventAt)
    }

    func eventAt(_ seq: UInt32) -> UInt64? {
        guard let slot = slots[Int(seq) % Self.size], slot.seq == seq else { return nil }
        return slot.eventAt
    }
}

struct LinkMeter {
    private var events = EventLog()
    private var latency = LatencyWindow()

    mutating func firstEcho(_ seq: UInt32) -> Bool {
        guard events.eventAt(seq) == nil else { return false }
        events.note(seq: seq, eventAt: 0)
        return true
    }

    mutating func add(arrival: UInt64, eventAt: UInt64, offset: Int64) {
        let delay = Int64(bitPattern: arrival &- eventAt) &- offset
        latency.add(max(0, Double(delay) / 1000))
    }

    func summary(_ link: LinkKind) -> LatencySummary? {
        guard !latency.isEmpty else { return nil }
        let p = latency.percentiles([0.5, 0.95, 0.99])
        return LatencySummary(link: link, p50Ms: p[0], p95Ms: p[1], p99Ms: p[2])
    }
}
