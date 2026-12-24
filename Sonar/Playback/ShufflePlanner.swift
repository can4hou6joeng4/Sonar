import Foundation

/// Only confirmed starts are persisted. Speculative picks live in PlaybackQueue.
struct ShuffleMemory: Codable, Equatable, Sendable {
    static let defaultsKey = "sonar.shuffle.history.v1"

    struct Play: Codable, Equatable, Sendable {
        let date: Date
        let count: Int
    }

    private(set) var recent: [String] = []
    private(set) var plays: [String: Play] = [:]

    mutating func record(_ id: String, at date: Date = Date()) {
        recent.append(id)
        recent = Array(recent.suffix(100))
        plays[id] = Play(date: date, count: min(1_000_000, plays[id]?.count ?? 0) + 1)
        if plays.count > 2048 {
            let oldest = plays.sorted { $0.value.date < $1.value.date }.prefix(128)
            for entry in oldest { plays.removeValue(forKey: entry.key) }
        }
    }
}

struct ShufflePlanner {
    struct Candidate {
        let index: Int
        let id: String
        let artist: String
        let album: String

        init(_ track: Track, index: Int) {
            self.index = index
            id = track.musicID
            artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            album = track.album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
    }

    private let candidates: [Candidate]
    private let byID: [String: Candidate]
    private let memory: ShuffleMemory
    private let now = Date()
    private var recent: [String]
    private let cooldown: Int

    init(_ tracks: [Track], recent: [String], memory: ShuffleMemory) {
        var unique: [String: Candidate] = [:]
        var pool: [Candidate] = []
        for (index, track) in tracks.enumerated() where unique[track.musicID] == nil {
            let candidate = Candidate(track, index: index)
            unique[candidate.id] = candidate
            pool.append(candidate)
        }
        byID = unique
        candidates = pool
        self.memory = memory
        self.recent = recent
        cooldown = min(100, max(1, pool.count * 2 / 5))
    }

    func allows(_ id: String) -> Bool {
        !recent.suffix(cooldown).contains(id)
    }

    mutating func include(_ id: String) {
        recent.append(id)
    }

    /// The returned index refers to the original array, even with duplicate songs.
    func draw(using randomIndex: (Range<Int>) -> Int) -> Int? {
        let blocked = Set(recent.suffix(cooldown))
        let last = recent.last.flatMap { byID[$0] }
        let artists = Set(recent.suffix(3).compactMap { byID[$0]?.artist })
        let warm = Set(recent.suffix(cooldown + max(1, cooldown / 2)))
        var cumulative: [(index: Int, end: Int)] = []
        var total = 0
        var uniform = true
        for song in candidates where !blocked.contains(song.id) {
            var weight: Double
            if warm.contains(song.id) {
                weight = 0.5
            } else if let play = memory.plays[song.id] {
                let age = now.timeIntervalSince(play.date)
                weight = age >= 7 * 86400 ? 1.5 : (age < 3600 ? 0.75 : 1)
                weight /= 1 + 0.1 * log2(Double(max(1, play.count)))
            } else {
                weight = 2
            }
            if !song.artist.isEmpty, artists.contains(song.artist) {
                weight *= song.artist == last?.artist ? 0.2 : 0.5
            }
            if !song.album.isEmpty, song.album == last?.album { weight *= 0.3 }
            let tickets = max(1, Int((weight * 1000).rounded()))
            if let first = cumulative.first, tickets != first.end { uniform = false }
            total += tickets
            cumulative.append((song.index, total))
        }
        guard !cumulative.isEmpty else { return nil }
        if cumulative.count == 1 { return cumulative[0].index }
        if uniform {
            let offset = randomIndex(cumulative.indices)
            return cumulative[cumulative.indices.contains(offset) ? offset : 0].index
        }
        let ticket = randomIndex(0..<total)
        return cumulative.first { ticket < $0.end }?.index ?? cumulative[0].index
    }
}
