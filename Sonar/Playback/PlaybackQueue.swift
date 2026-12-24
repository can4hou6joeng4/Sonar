import Foundation

public struct PlaybackQueue: Sendable, Equatable {
    static func playableSelection(_ tracks: [Track], startingAt index: Int?) -> (tracks: [Track], index: Int?)? {
        let enabled = tracks.enumerated().filter { $0.element.source.isEnabled && $0.element.isPlayable }
        guard !enabled.isEmpty else { return nil }
        let mappedIndex: Int?
        if let index {
            guard let value = enabled.firstIndex(where: { $0.offset == index }) else { return nil }
            mappedIndex = value
        } else {
            mappedIndex = nil
        }
        return (enabled.map(\.element), mappedIndex)
    }

    private struct Entry: Sendable, Equatable, Identifiable {
        let id: UUID
        var track: Track

        init(id: UUID = UUID(), track: Track) {
            self.id = id
            self.track = track
        }
    }

    private var canonicalEntries: [Entry]
    private var effectiveEntries: [Entry]
    private var currentEntryID: UUID?
    private var history: [UUID] = []
    private var forwardHistory: [UUID] = []
    private var playedMusicIDs: Set<String> = []
    private var isShuffled = false
    #if os(iOS)
    private struct Pick: Equatable, Sendable {
        let id: UUID
        var manual = false
    }

    private var plan: [Pick] = []
    private var recentIDs: [String] = []
    private(set) var shuffleMemory = ShuffleMemory()
    private var availableIDs: Set<String>?
    private(set) var shufflePreviewCount = 0
    private(set) var playRevision = 0
    #else
    // Reserve the next cycle before it is needed, so peeking never draws a
    // different random song from the one advance will actually consume.
    private var nextShuffleCycle: [Entry]?
    #endif
    private let randomIndex: @Sendable (Range<Int>) -> Int

    public init(
        tracks: [Track] = [],
        currentIndex: Int? = nil,
        randomIndex: @escaping @Sendable (Range<Int>) -> Int = { Int.random(in: $0) }
    ) {
        let entries = tracks.map { Entry(track: $0) }
        canonicalEntries = entries
        effectiveEntries = entries
        currentEntryID = currentIndex.flatMap { entries.indices.contains($0) ? entries[$0].id : nil }
        self.randomIndex = randomIndex
    }

    public static func == (lhs: PlaybackQueue, rhs: PlaybackQueue) -> Bool {
        #if os(iOS)
        guard lhs.plan == rhs.plan, lhs.recentIDs == rhs.recentIDs,
              lhs.shuffleMemory == rhs.shuffleMemory, lhs.availableIDs == rhs.availableIDs,
              lhs.playRevision == rhs.playRevision else { return false }
        #else
        guard lhs.nextShuffleCycle == rhs.nextShuffleCycle else { return false }
        #endif
        return lhs.canonicalEntries == rhs.canonicalEntries
            && lhs.effectiveEntries == rhs.effectiveEntries
            && lhs.currentEntryID == rhs.currentEntryID
            && lhs.history == rhs.history
            && lhs.forwardHistory == rhs.forwardHistory
            && lhs.playedMusicIDs == rhs.playedMusicIDs
            && lhs.isShuffled == rhs.isShuffled
    }

    public var tracks: [Track] { effectiveEntries.map(\.track) }

    public var entryIDs: [UUID] { effectiveEntries.map(\.id) }

    public var currentIndex: Int? {
        guard let currentEntryID else { return nil }
        return effectiveEntries.firstIndex { $0.id == currentEntryID }
    }

    public var current: Track? {
        guard let currentEntryID else { return nil }
        return effectiveEntries.first { $0.id == currentEntryID }?.track
    }

    public func peekNext(wrapping: Bool = true) -> Track? {
        guard let currentEntryID,
              let currentIndex = effectiveEntries.firstIndex(where: { $0.id == currentEntryID }) else {
            return effectiveEntries.first?.track
        }
        // Advancing after a previous action follows navigation history before
        // shuffle order; prefetch must choose that same entry without consuming it.
        for forwardID in forwardHistory.reversed() {
            if let entry = effectiveEntries.first(where: { $0.id == forwardID }) {
                return entry.track
            }
        }
        if isShuffled {
            #if os(iOS)
            return plan.first.flatMap { pick in effectiveEntries.first { $0.id == pick.id }?.track }
            #else
            if let nextID = nextUnplayedID(after: currentIndex) {
                return effectiveEntries.first(where: { $0.id == nextID })?.track
            }
            return nextShuffleCycle?.dropFirst().first?.track
            #endif
        }
        let nextIndex = currentIndex + 1
        if effectiveEntries.indices.contains(nextIndex) {
            return effectiveEntries[nextIndex].track
        }
        return wrapping ? effectiveEntries.first?.track : nil
    }

    public var shuffleEnabled: Bool { isShuffled }

    /// 用队列副本预测后续歌曲，不改变真实播放进度或历史。
    public func upcoming(limit: Int, wrapping: Bool = false) -> [Track] {
        guard limit > 0, let current else { return [] }
        #if os(iOS)
        if isShuffled {
            return plan.prefix(limit).compactMap { pick in
                effectiveEntries.first { $0.id == pick.id }?.track
            }
        }
        #endif
        var probe = self
        var result: [Track] = []
        var seen: Set<String> = [current.musicID]
        for _ in 0..<limit {
            guard let next = probe.advance(wrapping: wrapping) else { break }
            guard seen.insert(next.musicID).inserted else { break }
            result.append(next)
        }
        return result
    }

    public var shuffledPlayedMusicIDs: Set<String> { playedMusicIDs }

    public func hasSameTracks(as tracks: [Track]) -> Bool {
        Set(canonicalEntries.map { $0.track.musicID }) == Set(tracks.map(\.musicID))
    }

    public mutating func replace(
        with tracks: [Track],
        startingAt index: Int = 0,
        preservingPlayedMusicIDs preservedIDs: Set<String> = []
    ) {
        let entries = tracks.map { Entry(track: $0) }
        canonicalEntries = entries
        history.removeAll()
        forwardHistory.removeAll()
        currentEntryID = entries.indices.contains(index) ? entries[index].id : nil
        let validMusicIDs = Set(entries.map { $0.track.musicID })
        playedMusicIDs = preservedIDs.intersection(validMusicIDs)
        if let currentEntryID,
           let current = entries.first(where: { $0.id == currentEntryID }) {
            playedMusicIDs.insert(current.track.musicID)
        }
        #if os(iOS)
        effectiveEntries = entries
        plan.removeAll()
        noteSelection()
        #else
        effectiveEntries = isShuffled ? shuffledCycle(anchoredAt: currentEntryID) : entries
        #endif
        refreshShufflePlan()
    }

    public mutating func setShuffled(_ shuffled: Bool) {
        guard shuffled != isShuffled else { return }
        isShuffled = shuffled
        if let currentEntryID,
           let current = canonicalEntries.first(where: { $0.id == currentEntryID }) {
            playedMusicIDs.insert(current.track.musicID)
        }
        #if os(iOS)
        plan.removeAll()
        if !shuffled { availableIDs = nil }
        effectiveEntries = canonicalEntries
        if let current, recentIDs.last != current.musicID { remember(current.musicID) }
        #else
        effectiveEntries = shuffled ? shuffledCycle(anchoredAt: currentEntryID) : canonicalEntries
        #endif
        forwardHistory.removeAll()
        pruneNavigationState()
        refreshShufflePlan()
    }

    public mutating func move(fromOffsets: IndexSet, toOffset: Int) {
        let validOffsets = IndexSet(fromOffsets.filter { effectiveEntries.indices.contains($0) })
        guard !validOffsets.isEmpty else { return }
        let moving = validOffsets.sorted().map { effectiveEntries[$0] }
        for index in validOffsets.sorted(by: >) { effectiveEntries.remove(at: index) }
        let removedBeforeDestination = validOffsets.filter { $0 < toOffset }.count
        let destination = min(max(toOffset - removedBeforeDestination, 0), effectiveEntries.count)
        effectiveEntries.insert(contentsOf: moving, at: destination)
        if !isShuffled { canonicalEntries = effectiveEntries }
        #if os(iOS)
        if isShuffled, let currentIndex {
            let end = max(destination + moving.count, (validOffsets.last ?? 0) + 1)
            let prefix = effectiveEntries.prefix(end).dropFirst(currentIndex + 1)
            plan = prefix.map { Pick(id: $0.id, manual: true) } + plan.dropFirst(prefix.count)
        }
        #endif
        forwardHistory.removeAll()
        refreshShufflePlan()
    }

    public mutating func insert(_ track: Track, at index: Int) {
        insert(track, at: index, clearingForwardHistory: true)
    }

    public mutating func append(_ track: Track) {
        insert(track, at: effectiveEntries.endIndex, clearingForwardHistory: false)
    }

    public mutating func updateTrack(_ track: Track) {
        for index in canonicalEntries.indices where canonicalEntries[index].track.musicID == track.musicID {
            canonicalEntries[index].track = track
        }
        for index in effectiveEntries.indices where effectiveEntries[index].track.musicID == track.musicID {
            effectiveEntries[index].track = track
        }
        #if !os(iOS)
        if var planned = nextShuffleCycle {
            for index in planned.indices where planned[index].track.musicID == track.musicID {
                planned[index].track = track
            }
            nextShuffleCycle = planned
        }
        #endif
    }

    private mutating func insert(
        _ track: Track,
        at index: Int,
        clearingForwardHistory: Bool
    ) {
        let entry = Entry(track: track)
        let destination = min(max(index, 0), effectiveEntries.count)
        if isShuffled {
            #if os(iOS)
            let offset = destination - (currentIndex ?? -1) - 1
            if offset >= 0 {
                let position = clearingForwardHistory ? min(offset, plan.count) : plan.count
                plan.insert(Pick(id: entry.id, manual: true), at: position)
            }
            #endif
            effectiveEntries.insert(entry, at: destination)
            let canonicalDestination = canonicalInsertionIndex(forEffectiveIndex: destination)
            canonicalEntries.insert(entry, at: canonicalDestination)
        } else {
            canonicalEntries.insert(entry, at: destination)
            effectiveEntries = canonicalEntries
        }
        if clearingForwardHistory { forwardHistory.removeAll() }
        refreshShufflePlan()
    }

    @discardableResult
    public mutating func remove(at index: Int) -> Track? {
        guard effectiveEntries.indices.contains(index) else { return nil }
        let removed = effectiveEntries.remove(at: index)
        canonicalEntries.removeAll { $0.id == removed.id }

        if currentEntryID == removed.id {
            currentEntryID = effectiveEntries.isEmpty
                ? nil
                : effectiveEntries[min(index, effectiveEntries.count - 1)].id
            #if os(iOS)
            if currentEntryID == plan.first?.id, !plan.isEmpty { plan.removeFirst() }
            noteSelection()
            #endif
        }
        forwardHistory.removeAll()
        pruneNavigationState()
        refreshShufflePlan()
        return removed.track
    }

    public mutating func clearUpcoming() {
        guard let currentIndex, effectiveEntries.indices.contains(currentIndex) else { return }
        let upcoming = effectiveEntries.index(after: currentIndex)..<effectiveEntries.endIndex
        let removedIDs = Set(effectiveEntries[upcoming].map(\.id))
        effectiveEntries.removeSubrange(upcoming)
        canonicalEntries.removeAll { removedIDs.contains($0.id) }
        forwardHistory.removeAll()
        pruneNavigationState()
        refreshShufflePlan()
    }

    public mutating func select(index: Int) {
        guard effectiveEntries.indices.contains(index) else { return }
        transition(to: effectiveEntries[index].id, clearForward: true)
    }

    @discardableResult
    public mutating func advance(wrapping: Bool = false) -> Track? {
        guard let currentEntryID, let currentIndex else { return nil }

        if let forwardID = popLastValid(from: &forwardHistory) {
            transition(to: forwardID, clearForward: false)
            return current
        }

        let targetID: UUID?
        if isShuffled {
            #if os(iOS)
            targetID = plan.first?.id
            #else
            targetID = nextUnplayedID(after: currentIndex)
                ?? startNextShuffleCycle(from: currentEntryID)
            #endif
        } else if effectiveEntries.indices.contains(currentIndex + 1) {
            targetID = effectiveEntries[currentIndex + 1].id
        } else if wrapping {
            targetID = effectiveEntries.first?.id
        } else {
            targetID = nil
        }

        guard let targetID else { return nil }
        transition(to: targetID, clearForward: true)
        return current
    }

    @discardableResult
    public mutating func retreat(wrapping: Bool = false) -> Track? {
        guard let currentEntryID, let currentIndex else { return nil }

        if let previousID = popLastValid(from: &history) {
            #if os(iOS)
            if isShuffled {
                plan.insert(Pick(id: currentEntryID, manual: true), at: 0)
            } else {
                forwardHistory.append(currentEntryID)
            }
            #else
            forwardHistory.append(currentEntryID)
            #endif
            self.currentEntryID = previousID
            #if os(iOS)
            noteSelection()
            #endif
            refreshShufflePlan()
            return current
        }

        guard !isShuffled, wrapping else { return nil }
        let targetIndex = currentIndex > 0 ? currentIndex - 1 : effectiveEntries.count - 1
        guard effectiveEntries.indices.contains(targetIndex) else { return nil }
        let targetID = effectiveEntries[targetIndex].id
        guard targetID != currentEntryID else { return current }
        forwardHistory.append(currentEntryID)
        self.currentEntryID = targetID
        #if os(iOS)
        noteSelection()
        #endif
        refreshShufflePlan()
        return current
    }

    private mutating func transition(to targetID: UUID, clearForward: Bool) {
        guard effectiveEntries.contains(where: { $0.id == targetID }) else { return }
        if let currentEntryID, currentEntryID != targetID {
            history.append(currentEntryID)
        }
        currentEntryID = targetID
        if let target = effectiveEntries.first(where: { $0.id == targetID }) {
            playedMusicIDs.insert(target.track.musicID)
        }
        #if os(iOS)
        if isShuffled, let index = plan.firstIndex(where: { $0.id == targetID }) {
            plan.removeFirst(index + 1)
        }
        noteSelection()
        #endif
        if clearForward { forwardHistory.removeAll() }
        refreshShufflePlan()
    }

    #if os(iOS)
    mutating func restoreShuffleMemory(_ memory: ShuffleMemory) {
        shuffleMemory = memory
        recentIDs = memory.recent
    }

    mutating func recordPlaybackStart() {
        guard let current else { return }
        shuffleMemory.record(current.musicID)
    }

    private mutating func remember(_ id: String) {
        recentIDs.append(id)
        if recentIDs.count > 100 { recentIDs.removeFirst() }
    }

    private mutating func noteSelection() {
        playRevision &+= 1
        if let current, current.musicID != recentIDs.last { remember(current.musicID) }
    }

    func shuffleStart(in candidates: [Track]) -> Int {
        let planner = ShufflePlanner(candidates, recent: recentIDs, memory: shuffleMemory)
        return planner.draw(using: randomIndex) ?? 0
    }

    mutating func setShuffleAvailability(_ ids: Set<String>?) {
        guard availableIDs != ids else { return }
        availableIDs = ids
        refreshShufflePlan()
    }

    /// Keep ten predictions, including returns to a song after its cooldown.
    /// Manual picks and forward navigation take precedence over automatic choices.
    private mutating func refreshShufflePlan() {
        shufflePreviewCount = 0
        guard isShuffled, let currentEntryID,
              let anchor = canonicalEntries.first(where: { $0.id == currentEntryID }) else {
            plan.removeAll()
            return
        }
        let pool = canonicalEntries.filter {
            $0.track.source == .local || availableIDs?.contains($0.track.musicID) != false
        }
        var planner = ShufflePlanner(pool.map(\.track), recent: recentIDs, memory: shuffleMemory)
        let entries = Dictionary(uniqueKeysWithValues: canonicalEntries.map { ($0.id, $0) })
        var next: [Pick] = []
        for pick in plan {
            guard let song = entries[pick.id]?.track else { continue }
            if !pick.manual {
                guard song.source == .local || availableIDs?.contains(song.musicID) != false,
                      planner.allows(song.musicID) else { continue }
            }
            next.append(pick)
            planner.include(song.musicID)
        }
        while next.count < 10, let index = planner.draw(using: randomIndex) {
            let entry = pool[index]
            next.append(Pick(id: entry.id))
            planner.include(entry.track.musicID)
        }
        plan = next

        // Keep one editable row per entry. The rest of the library remains available
        // for future draws and for restoring the original order on exit.
        var seen: Set<UUID> = [anchor.id]
        var ordered = [anchor]
        for pick in plan {
            guard seen.insert(pick.id).inserted, let entry = entries[pick.id] else { break }
            ordered.append(entry)
        }
        shufflePreviewCount = ordered.count - 1
        ordered += canonicalEntries.filter { !seen.contains($0.id) }
        effectiveEntries = ordered
    }
    #else
    private func nextUnplayedID(after currentIndex: Int) -> UUID? {
        guard !effectiveEntries.isEmpty else { return nil }
        for offset in 1...effectiveEntries.count {
            let index = (currentIndex + offset) % effectiveEntries.count
            let entry = effectiveEntries[index]
            if !playedMusicIDs.contains(entry.track.musicID) {
                return entry.id
            }
        }
        return nil
    }

    private mutating func startNextShuffleCycle(from currentID: UUID) -> UUID? {
        guard effectiveEntries.count > 1 else { return nil }
        if let current = effectiveEntries.first(where: { $0.id == currentID }) {
            playedMusicIDs = [current.track.musicID]
        } else {
            playedMusicIDs.removeAll()
        }
        effectiveEntries = nextShuffleCycle ?? shuffledCycle(anchoredAt: currentID)
        nextShuffleCycle = nil
        return effectiveEntries.dropFirst().first?.id
    }

    private mutating func refreshShufflePlan() {
        nextShuffleCycle = nil
        guard isShuffled, effectiveEntries.count > 1,
              let currentEntryID, let currentIndex,
              nextUnplayedID(after: currentIndex) == nil,
              let current else { return }
        nextShuffleCycle = shuffledCycle(anchoredAt: currentEntryID, played: [current.musicID])
    }

    private func shuffledCycle(anchoredAt currentID: UUID?, played: Set<String>? = nil) -> [Entry] {
        let playedMusicIDs = played ?? self.playedMusicIDs
        guard let currentID,
              let currentIndex = canonicalEntries.firstIndex(where: { $0.id == currentID }) else {
            return shuffled(canonicalEntries)
        }
        let current = canonicalEntries[currentIndex]
        let remaining = canonicalEntries.filter {
            $0.id != currentID && !playedMusicIDs.contains($0.track.musicID)
        }
        let naturalContinuation = Array(canonicalEntries.dropFirst(currentIndex + 1))
            + Array(canonicalEntries.prefix(currentIndex))
        let played = canonicalEntries.filter {
            $0.id != currentID && playedMusicIDs.contains($0.track.musicID)
        }
        return [current] + shuffled(remaining, avoiding: naturalContinuation) + played
    }

    private func shuffled(_ entries: [Entry], avoiding naturalOrder: [Entry]? = nil) -> [Entry] {
        guard entries.count > 1 else { return entries }
        var result = entries
        for upperBound in stride(from: result.count, through: 2, by: -1) {
            let range = 0..<upperBound
            let proposed = randomIndex(range)
            let selected = range.contains(proposed) ? proposed : range.lowerBound
            result.swapAt(upperBound - 1, selected)
        }
        let orderToAvoid = naturalOrder ?? entries
        if result == orderToAvoid {
            result.swapAt(0, 1)
        }
        return result
    }

    #endif

    private func canonicalInsertionIndex(forEffectiveIndex index: Int) -> Int {
        if index > 0 {
            let previousID = effectiveEntries[index - 1].id
            if let previous = canonicalEntries.firstIndex(where: { $0.id == previousID }) {
                return previous + 1
            }
        }
        if effectiveEntries.indices.contains(index + 1) {
            let nextID = effectiveEntries[index + 1].id
            if let next = canonicalEntries.firstIndex(where: { $0.id == nextID }) {
                return next
            }
        }
        return canonicalEntries.count
    }

    private mutating func pruneNavigationState() {
        let validIDs = Set(canonicalEntries.map(\.id))
        history.removeAll { !validIDs.contains($0) }
        forwardHistory.removeAll { !validIDs.contains($0) }
        playedMusicIDs = Set(canonicalEntries.map { $0.track.musicID }).intersection(playedMusicIDs)
        if let currentEntryID, !validIDs.contains(currentEntryID) {
            self.currentEntryID = effectiveEntries.first?.id
        }
    }

    private func popLastValid(from values: inout [UUID]) -> UUID? {
        let validIDs = Set(canonicalEntries.map(\.id))
        while let candidate = values.popLast() {
            if validIDs.contains(candidate) { return candidate }
        }
        return nil
    }
}
