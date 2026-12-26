/// Track list chunks are keyed by the offset of their first entry.
struct TrackListAssembly<Track> {
    private var revision: Int?
    private var parts: [Int: [Track]] = [:]
    private var nextOffset = 0

    mutating func receive(_ part: [Track], at offset: Int, total: Int, revision: Int) -> [Track]? {
        if self.revision != revision {
            self = Self()
            self.revision = revision
        }

        // Follow part lengths from zero, resuming at the first gap. Replacing an
        // earlier part with a different length can change which offsets we reach.
        let previous = parts.updateValue(part, forKey: offset)
        if offset < nextOffset, let previous, previous.count != part.count {
            nextOffset = 0
        }
        while let chunk = parts[nextOffset], !chunk.isEmpty {
            nextOffset += chunk.count
        }
        guard total > 0, nextOffset >= total else { return nil }

        // Copy the contiguous entries only once, sizing from the received data.
        var all: [Track] = []
        all.reserveCapacity(nextOffset)
        while let chunk = parts[all.count], !chunk.isEmpty {
            all += chunk
        }
        self = Self()
        return all
    }
}
