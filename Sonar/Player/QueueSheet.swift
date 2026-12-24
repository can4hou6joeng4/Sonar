import SwiftUI

enum QueueDragMetrics {
    static let rowHeight = NCMDesignTokens.Layout.queueRowHeight

    static func destination(from index: Int, translation: CGFloat, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(index + Int((translation / rowHeight).rounded()), 0), count - 1)
    }

    static func insertionOffset(from source: Int, to destination: Int) -> Int {
        source < destination ? destination + 1 : destination
    }

    static func rowOffset(index: Int, source: Int, destination: Int, translation: CGFloat) -> CGFloat {
        if index == source { return translation }
        if source < destination, index > source, index <= destination { return -rowHeight }
        if source > destination, index >= destination, index < source { return rowHeight }
        return 0
    }
}

struct QueueDisplayItem: Identifiable {
    let index: Int
    let track: Track
    let stableKey: String

    var id: String { stableKey }
}

struct QueueProjection {
    let current: QueueDisplayItem?
    let upcoming: [QueueDisplayItem]

    init(tracks: [Track], currentIndex: Int?, entryIDs: [UUID]? = nil) {
        let items = tracks.enumerated().map { offset, track -> QueueDisplayItem in
            let key: String
            if let entryIDs, entryIDs.indices.contains(offset) {
                key = entryIDs[offset].uuidString
            } else {
                key = "\(track.musicID)#\(offset)"
            }
            return QueueDisplayItem(index: offset, track: track, stableKey: key)
        }
        guard let currentIndex, items.indices.contains(currentIndex) else {
            current = nil
            upcoming = items
            return
        }
        current = items[currentIndex]
        upcoming = Array(items.dropFirst(currentIndex + 1))
    }
}

struct QueueSheet: View {
    @Environment(\.playerPalette) private var palette

    var body: some View {
        QueueFace(presentation: .sheet)
            .padding(.top, 8)
            .background(palette.queueBackground.ignoresSafeArea())
    }
}

enum QueuePresentationStyle {
    case sheet
    case player

    var hasExternalTransportBar: Bool {
        self == .player
    }

    func title(trackCount: Int) -> String {
        let count = max(trackCount, 0)
        switch self {
        case .sheet:
            return "待播放 (\(count))"
        case .player:
            return "待播放 \(count) 首"
        }
    }

    func accessibilityCount(trackCount: Int) -> String {
        "\(max(trackCount, 0)) 首歌曲"
    }
}

enum QueueCurrentItemPresentation {
    static func accessibilityStatus(for state: PlaybackService.State) -> String {
        guard case let .failed(message) = state else {
            return PlaybackStatusPresentation.text(for: state)
        }
        let reason = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return reason.isEmpty ? "播放失败" : "播放失败：\(reason)"
    }

    static func playbackControlLabel(
        for state: PlaybackService.State,
        playbackRequested: Bool
    ) -> String {
        switch state {
        case .playing:
            return "暂停"
        case .loading:
            return playbackRequested ? "暂停加载" : "播放"
        case .failed:
            return "重试播放"
        case .idle, .paused:
            return "播放"
        }
    }

    static func playbackControlIcon(
        for state: PlaybackService.State,
        playbackRequested: Bool
    ) -> String {
        switch state {
        case .playing:
            return "pause.circle.fill"
        case .loading where playbackRequested:
            return "pause.circle.fill"
        case .failed:
            return "arrow.clockwise.circle.fill"
        case .idle, .loading, .paused:
            return "play.circle.fill"
        }
    }
}

struct QueueFace: View {
    let presentation: QueuePresentationStyle

    @Environment(PlaybackService.self) private var playbackService
    @Environment(\.sonarReduceMotion) private var reduceMotion
    @State private var drag: DragState?

    private var projection: QueueProjection {
        let queue = playbackService.queue
        let count = queue.shuffleEnabled ? queue.shufflePreviewCount + 1 : queue.tracks.count
        return QueueProjection(
            tracks: Array(queue.tracks.prefix(count)),
            currentIndex: queue.currentIndex,
            entryIDs: Array(queue.entryIDs.prefix(count))
        )
    }

    private var hasClearableUpcoming: Bool {
        if playbackService.queue.shuffleEnabled { return playbackService.queue.shufflePreviewCount > 0 }
        guard let currentIndex = playbackService.queue.currentIndex else { return false }
        return currentIndex < playbackService.queue.tracks.count - 1
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if playbackService.queue.tracks.isEmpty {
                emptyState
            } else {
                queueList
                if !presentation.hasExternalTransportBar {
                    modeFooter
                }
            }
        }
        .foregroundStyle(NCMDesignTokens.Player.primaryInk)
        .accessibilityIdentifier("playback-queue-list")
    }

    private var header: some View {
        HStack(spacing: 10) {
            if presentation == .player {
                Label(
                    presentation.title(trackCount: playbackService.queue.tracks.count),
                    systemImage: "music.note.list"
                )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("queue-summary")
            } else {
                Text(presentation.title(trackCount: playbackService.queue.tracks.count))
                    .font(.headline)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                playbackService.clearUpcoming()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
            .disabled(!hasClearableUpcoming)
            .accessibilityLabel("清空待播")
            .accessibilityIdentifier("queue-clear-upcoming")
        }
        .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
        .frame(height: presentation == .player ? 52 : 44)
    }

    private var modeFooter: some View {
        PlaybackModeMenu(identifierPrefix: "queue-playback-mode") {
            Label(playbackService.playbackMode.title, systemImage: playbackService.playbackMode.systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(.white.opacity(0.10))
                .frame(height: 0.5)
        }
        .accessibilityLabel("播放模式，\(playbackService.playbackMode.title)")
        .accessibilityHint("单击选择播放模式")
        .accessibilityIdentifier("queue-playback-mode")
    }

    private var queueList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let current = projection.current {
                    currentPlaybackContext(current)
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("接下来播放")
                        .font(.headline)
                    Text("\(projection.upcoming.count) 首")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
                .padding(.top, 16)
                .padding(.bottom, 8)
                .accessibilityElement(children: .combine)

                if projection.upcoming.isEmpty {
                    Text("接下来没有歌曲")
                        .font(.subheadline)
                        .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
                        .frame(maxWidth: .infinity, minHeight: 76)
                } else {
                    ForEach(Array(projection.upcoming.enumerated()), id: \.element.id) { position, item in
                        queueRow(
                            item: item,
                            displayPosition: position,
                            displayCount: projection.upcoming.count
                        )
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: -8)),
                                    removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
                                )
                        )
                    }
                }
            }
            .animation(
                AppMotion.smoothOut(duration: 0.24, reduceMotion: reduceMotion),
                value: projection.upcoming.map(\.id)
            )
        }
        .scrollIndicators(.visible)
        .coordinateSpace(name: "ncm-player-queue")
    }

    private func currentPlaybackContext(_ item: QueueDisplayItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                PlayerArtwork(track: item.track, size: 58, cornerRadius: 7)
                PlayingEqualizer(
                    isAnimating: playbackService.state == .playing,
                    color: .white
                )
                .padding(4)
                .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 4))
            }
            .frame(width: 58, height: 58)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("当前播放")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
                Text(item.track.title)
                    .font(.headline)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(item.track.artist)
                    .font(.caption)
                    .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("当前播放，\(item.track.title)，\(item.track.artist)")
            .accessibilityValue(QueueCurrentItemPresentation.accessibilityStatus(for: playbackService.state))
            .accessibilityIdentifier("queue-current-track")

            if !presentation.hasExternalTransportBar {
                Button {
                    Task { await playbackService.togglePlayback() }
                } label: {
                    Image(
                        systemName: QueueCurrentItemPresentation.playbackControlIcon(
                            for: playbackService.state,
                            playbackRequested: playbackService.playbackRequested
                        )
                    )
                        .font(.system(size: 34, weight: .regular))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    QueueCurrentItemPresentation.playbackControlLabel(
                        for: playbackService.state,
                        playbackRequested: playbackService.playbackRequested
                    )
                )
                .accessibilityIdentifier("queue-current-play-pause")
            }

            Menu {
                Button("移出待播放", systemImage: "text.badge.minus", role: .destructive) {
                    Task { await playbackService.removeQueueItem(at: item.index) }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
            .accessibilityLabel("管理当前歌曲")
            .accessibilityIdentifier("queue-current-menu")
        }
        .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
        .padding(.vertical, 11)
        .frame(minHeight: 80)
        .dynamicTypeSize(.xSmall ... .accessibility3)
        .background(.white.opacity(0.045))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(.white.opacity(0.08))
                .frame(height: 0.5)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(.white.opacity(0.08))
                .frame(height: 0.5)
        }
    }

    private func queueRow(
        item: QueueDisplayItem,
        displayPosition: Int,
        displayCount: Int
    ) -> some View {
        let track = item.track
        let index = item.index
        let isDraggingRow = drag?.entryID == item.id
        let activeSourcePosition = drag.flatMap { activeDrag in
            projection.upcoming.firstIndex { $0.id == activeDrag.entryID }
        }
        let destination = (drag != nil && activeSourcePosition != nil)
            ? QueueDragMetrics.destination(
                from: activeSourcePosition!,
                translation: drag!.translation,
                count: displayCount
            )
            : displayPosition
        let offset: CGFloat = {
            guard let drag, let sourcePos = activeSourcePosition else { return 0 }
            return QueueDragMetrics.rowOffset(
                index: displayPosition,
                source: sourcePos,
                destination: destination,
                translation: drag.translation
            )
        }()

        return HStack(spacing: 10) {
            Button {
                Task { await playbackService.selectQueueItem(at: index) }
            } label: {
                HStack(spacing: 10) {
                    PlayerArtwork(track: track, size: 44, cornerRadius: 6)
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.subheadline)
                            .foregroundStyle(NCMDesignTokens.Player.primaryInk)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(NCMDesignTokens.Player.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(track.title)，\(track.artist)")
            .accessibilityIdentifier("playback-queue-row-\(index)")

            Image(systemName: "line.3.horizontal")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(NCMDesignTokens.Player.tertiaryInk)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .gesture(reorderGesture(item: item, displayPosition: displayPosition))
                .accessibilityLabel("拖动排序")

            Menu {
                Button("移出待播放", systemImage: "text.badge.minus", role: .destructive) {
                    Task {
                        await playbackService.removeQueueItem(at: index)
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle(NCMDesignTokens.Player.tertiaryInk)
            .accessibilityLabel("管理 \(track.title)")
        }
        .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
        .padding(.vertical, 5)
        .frame(minHeight: QueueDragMetrics.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: isDraggingRow ? 12 : 0, style: .continuous)
                .fill(.white.opacity(isDraggingRow ? 0.11 : 0))
                .padding(.horizontal, isDraggingRow ? 6 : 0)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(.white.opacity(isDraggingRow ? 0 : 0.10))
                .frame(height: 0.5)
                .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
        }
        .scaleEffect(isDraggingRow && !reduceMotion ? 1.018 : 1.0)
        .shadow(
            color: .black.opacity(isDraggingRow ? 0.32 : 0),
            radius: isDraggingRow ? 14 : 0,
            y: isDraggingRow ? 8 : 0
        )
        .animation(
            AppMotion.smoothOut(duration: 0.16, reduceMotion: reduceMotion),
            value: isDraggingRow
        )
        .offset(y: offset)
        .zIndex(isDraggingRow ? 2 : 1)
        .animation(
            drag == nil || isDraggingRow || reduceMotion
                ? nil
                : AppMotion.smoothOut(duration: AppMotion.queueReorder, reduceMotion: false),
            value: offset
        )
    }

    private func reorderGesture(item: QueueDisplayItem, displayPosition: Int) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("ncm-player-queue"))
            .onChanged { value in
                let upcoming = projection.upcoming
                guard let currentSourcePos = upcoming.firstIndex(where: { $0.id == item.id }) else {
                    drag = nil
                    return
                }
                if drag == nil {
                    AppHaptics.light()
                    drag = DragState(entryID: item.id, translation: 0)
                }
                guard drag?.entryID == item.id else { return }
                let previousDest = QueueDragMetrics.destination(
                    from: currentSourcePos,
                    translation: drag?.translation ?? 0,
                    count: upcoming.count
                )
                let nextDest = QueueDragMetrics.destination(
                    from: currentSourcePos,
                    translation: value.translation.height,
                    count: upcoming.count
                )
                if previousDest != nextDest {
                    AppHaptics.selection()
                }
                drag?.translation = value.translation.height
            }
            .onEnded { value in
                guard let activeDrag = drag, activeDrag.entryID == item.id else {
                    self.drag = nil
                    return
                }
                let upcoming = projection.upcoming
                guard let currentSourcePos = upcoming.firstIndex(where: { $0.id == item.id }) else {
                    self.drag = nil
                    return
                }
                let destinationPosition = QueueDragMetrics.destination(
                    from: currentSourcePos,
                    translation: value.translation.height,
                    count: upcoming.count
                )
                guard destinationPosition != currentSourcePos,
                      upcoming.indices.contains(destinationPosition)
                else {
                    withAnimation(AppMotion.smoothOut(duration: 0.18, reduceMotion: reduceMotion)) {
                        self.drag = nil
                    }
                    return
                }
                let sourceIndex = upcoming[currentSourcePos].index
                let destinationIndex = upcoming[destinationPosition].index
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    self.drag = nil
                    playbackService.moveQueueItems(
                        fromOffsets: IndexSet(integer: sourceIndex),
                        toOffset: QueueDragMetrics.insertionOffset(from: sourceIndex, to: destinationIndex)
                    )
                }
            }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "music.note.list")
                .font(.system(size: 34, weight: .regular))
            Text("待播放为空")
                .font(.system(size: 14, weight: .medium))
        }
        .foregroundStyle(NCMDesignTokens.Player.tertiaryInk)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension QueueFace {
    struct DragState {
        let entryID: String
        var translation: CGFloat
    }
}
