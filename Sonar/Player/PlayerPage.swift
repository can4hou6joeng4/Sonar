import CryptoKit
import Foundation
import Observation
import SwiftData
import SwiftUI

public struct LyricsCachePolicy: Sendable {
    public static let currentVersion = 1
    public static let production = LyricsCachePolicy()

    public let ttl: TimeInterval
    public let diskBytes: Int

    public init(
        ttl: TimeInterval = 30 * 24 * 60 * 60,
        diskBytes: Int = 32 * 1024 * 1024
    ) {
        self.ttl = max(0, ttl)
        self.diskBytes = max(0, diskBytes)
    }
}

private struct LyricsCacheEnvelope: Codable {
    let version: Int
    let musicID: String
    let fetchedAt: Date
    let info: LyricInfo
}

public actor LyricsService {
    private struct Pending {
        let id: UUID
        let task: Task<Void, Never>
        let stale: LyricInfo?
        var waiters: [UUID: CheckedContinuation<LyricInfo, Error>]
    }

    private let sourceRuntime: SourceRuntime
    private let cacheDirectory: URL?
    private let policy: LyricsCachePolicy
    private var pending: [String: Pending] = [:]

    public init(
        sourceRuntime: SourceRuntime,
        cacheDirectory: URL? = nil,
        policy: LyricsCachePolicy = .production
    ) {
        self.sourceRuntime = sourceRuntime
        self.policy = policy
        let resolvedDirectory: URL?
        if let cacheDirectory {
            resolvedDirectory = cacheDirectory
        } else {
            resolvedDirectory = try? FileManager.default.url(
                for: .cachesDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ).appendingPathComponent("Lyrics", isDirectory: true)
        }
        if let resolvedDirectory {
            do {
                try FileManager.default.createDirectory(
                    at: resolvedDirectory,
                    withIntermediateDirectories: true
                )
                self.cacheDirectory = resolvedDirectory
                Self.trimDisk(directory: resolvedDirectory, limit: policy.diskBytes)
            } catch {
                self.cacheDirectory = nil
            }
        } else {
            self.cacheDirectory = nil
        }
    }

    public func lyrics(for track: Track, now: Date = Date()) async throws -> LyricInfo {
        try Task.checkCancellation()
        let key = track.musicID
        let cached = readEntry(for: key)
        if let cached, cached.fetchedAt.addingTimeInterval(policy.ttl) > now {
            touchEntry(for: key, at: now)
            return cached.info
        }

        let waiterID = UUID()
        let value: LyricInfo = try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                if pending[key] != nil {
                    pending[key]?.waiters[waiterID] = continuation
                    return
                }
                let requestID = UUID()
                let runtime = sourceRuntime
                let task = Task {
                    do {
                        let info = try await runtime.lyric(track)
                        try Task.checkCancellation()
                        self.finish(
                            key: key,
                            requestID: requestID,
                            result: .success(info),
                            fetchedAt: now
                        )
                    } catch {
                        self.finish(
                            key: key,
                            requestID: requestID,
                            result: .failure(error),
                            fetchedAt: now
                        )
                    }
                }
                pending[key] = Pending(
                    id: requestID,
                    task: task,
                    stale: cached?.info,
                    waiters: [waiterID: continuation]
                )
            }
        } onCancel: {
            Task { await self.cancelWaiter(key: key, waiterID: waiterID) }
        }
        try Task.checkCancellation()
        return value
    }

    func cacheUsage() -> (diskBytes: Int, entries: Int, pendingConsumers: Int) {
        guard let cacheDirectory else {
            return (0, 0, pending.values.reduce(0) { $0 + $1.waiters.count })
        }
        let files = Self.cacheFiles(in: cacheDirectory)
        return (
            files.reduce(0) { $0 + $1.size },
            files.count,
            pending.values.reduce(0) { $0 + $1.waiters.count }
        )
    }

    private func cancelWaiter(key: String, waiterID: UUID) {
        guard let continuation = pending[key]?.waiters.removeValue(forKey: waiterID) else { return }
        continuation.resume(throwing: CancellationError())
        if pending[key]?.waiters.isEmpty == true {
            pending.removeValue(forKey: key)?.task.cancel()
        }
    }

    private func finish(
        key: String,
        requestID: UUID,
        result: Result<LyricInfo, Error>,
        fetchedAt: Date
    ) {
        guard let request = pending[key], request.id == requestID else { return }
        pending[key] = nil

        let delivered: Result<LyricInfo, Error>
        switch result {
        case let .success(info):
            write(info, for: key, fetchedAt: fetchedAt)
            delivered = .success(info)
        case let .failure(error):
            if Self.isCancellation(error) {
                delivered = .failure(CancellationError())
            } else if let stale = request.stale {
                delivered = .success(stale)
            } else {
                delivered = .failure(error)
            }
        }
        for waiter in request.waiters.values { waiter.resume(with: delivered) }
    }

    private func readEntry(for key: String) -> LyricsCacheEnvelope? {
        guard let url = cacheURL(for: key),
              let data = try? Data(contentsOf: url),
              let envelope = try? JSONDecoder().decode(LyricsCacheEnvelope.self, from: data),
              envelope.version == LyricsCachePolicy.currentVersion,
              envelope.musicID == key else {
            if let url = cacheURL(for: key) { try? FileManager.default.removeItem(at: url) }
            return nil
        }
        return envelope
    }

    private func write(_ info: LyricInfo, for key: String, fetchedAt: Date) {
        guard policy.diskBytes > 0,
              let cacheDirectory,
              let url = cacheURL(for: key),
              let data = try? JSONEncoder().encode(LyricsCacheEnvelope(
                version: LyricsCachePolicy.currentVersion,
                musicID: key,
                fetchedAt: fetchedAt,
                info: info
              )),
              data.count <= policy.diskBytes else { return }
        do {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.modificationDate: fetchedAt], ofItemAtPath: url.path)
            Self.trimDisk(directory: cacheDirectory, limit: policy.diskBytes)
        } catch {
            // Fresh lyrics remain usable when the disposable disk cache is unavailable.
        }
    }

    private func touchEntry(for key: String, at date: Date) {
        guard let url = cacheURL(for: key) else { return }
        try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    private func cacheURL(for key: String) -> URL? {
        guard let cacheDirectory else { return nil }
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(digest).lyrics")
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        return (error as? URLError)?.code == .cancelled
    }

    private static func cacheFiles(in directory: URL) -> [(url: URL, size: Int, modified: Date)] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        return ((try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys)
        )) ?? []).compactMap { url in
            guard url.pathExtension == "lyrics",
                  let values = try? url.resourceValues(forKeys: keys),
                  values.isRegularFile == true else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
    }

    private static func trimDisk(directory: URL, limit: Int) {
        var files = cacheFiles(in: directory)
        if limit == 0 {
            for file in files { try? FileManager.default.removeItem(at: file.url) }
            return
        }
        for file in files where file.size > limit {
            try? FileManager.default.removeItem(at: file.url)
        }
        files = cacheFiles(in: directory)
        var total = files.reduce(0) { $0 + $1.size }
        for file in files.sorted(by: {
            $0.modified == $1.modified ? $0.url.path < $1.url.path : $0.modified < $1.modified
        }) where total > limit {
            do {
                try FileManager.default.removeItem(at: file.url)
                total -= file.size
            } catch { continue }
        }
    }
}

@MainActor
@Observable
final class PlayerLyricsModel {
    private(set) var info: LyricInfo?
    private(set) var document = LyricsDocument(lines: [])
    private(set) var karaoke = KaraokeLyrics()
    private(set) var errorMessage: String?

    func load(track: Track?, service: LyricsService?) async {
        info = nil
        document = LyricsDocument(lines: [])
        karaoke = KaraokeLyrics()
        errorMessage = nil
        guard let track, let service else { return }
        do {
            let value = try await service.lyrics(for: track)
            guard !Task.isCancelled else { return }
            info = value
            document = LRCParser.document(lyric: value.lyric, translated: value.tlyric)
            karaoke = KaraokeLyrics(info: value)
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

enum PlayerSurface: String, CaseIterable, Identifiable {
    case artwork
    case lyrics
    case queue

    var id: String { rawValue }

    var title: String {
        switch self {
        case .artwork: "封面"
        case .lyrics: "歌词"
        case .queue: "待播放"
        }
    }

    var systemImage: String {
        switch self {
        case .artwork: "square.stack"
        case .lyrics: "quote.bubble"
        case .queue: "list.bullet"
        }
    }

    var order: Int {
        switch self {
        case .artwork: 0
        case .lyrics: 1
        case .queue: 2
        }
    }

    func direction(to destination: Self) -> PlayerSurfaceTransitionDirection {
        if destination.order > order { return .forward }
        if destination.order < order { return .backward }
        return .stationary
    }
}

enum PlayerSurfaceTransitionDirection: Int, Equatable {
    case backward = -1
    case stationary = 0
    case forward = 1
}

struct PlayerPage: View {
    private enum PresentedSheet: Identifiable {
        case cover(Track)
        case quality(Track)

        var id: String {
            switch self {
            case .cover: "cover"
            case .quality: "quality"
            }
        }
    }

    let pullController: PlayerPullController
    let viewportHeight: CGFloat
    @Binding var selectedSurface: PlayerSurface
    let onClose: () -> Void

    @Environment(PlaybackService.self) private var playbackService
    @Environment(ToastCenter.self) private var toastCenter
    @Environment(\.modelContext) private var modelContext
    @Environment(\.sonarReduceMotion) private var reduceMotion
    @Environment(\.lyricsService) private var lyricsService
    @Query(
        filter: #Predicate<Playlist> {
            !$0.isSystem && $0.kindRaw == "music" && $0.isPrimaryPersonal && !$0.isArchived
        },
        sort: \Playlist.sortIndex
    )
    private var personalPlaylists: [Playlist]
    @State private var lyricsModel = PlayerLyricsModel()
    @State private var shareCardImage: UIImage?
    @Environment(\.artworkService) private var artworkService
    @State private var presentedSheet: PresentedSheet?

    private var personalPlaylist: Playlist? { personalPlaylists.first }

    var body: some View {
        ZStack {
            FlowingLightBackground(track: playbackService.queue.current)

            VStack(spacing: 0) {
                PlayerTopBar(
                    selectedSurface: selectedSurface,
                    onClose: closePlayer,
                    isCollected: isCurrentTrackCollected,
                    onToggleCollection: {
                        guard let track = playbackService.queue.current else { return }
                        toggleCollection(of: track)
                    }
                )

                PlayerSurfaceContent(
                    selectedSurface: selectedSurface,
                    lyricsModel: lyricsModel,
                    pullController: pullController,
                    onShowLyrics: { selectedSurface = .lyrics },
                    onShowArtwork: { selectedSurface = .artwork }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                TransportBar()

                playerFooter
                    .padding(.top, 8)
                    .padding(.bottom, 8)
            }
        }
        .foregroundStyle(NCMDesignTokens.Player.primaryInk)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .task(id: playbackService.queue.current?.musicID) {
            await lyricsModel.load(track: playbackService.queue.current, service: lyricsService)
        }
        .onChange(of: pullController.pull) { _, pull in
            if pull == 0 { selectedSurface = .artwork }
        }
        .sheet(isPresented: Binding(
            get: { shareCardImage != nil },
            set: { if !$0 { shareCardImage = nil } }
        )) {
            if let image = shareCardImage {
                ActivityShareSheet(image: image)
                    .presentationDetents([.medium, .large])
            }
        }
        .sheet(item: $presentedSheet) { destination in
            switch destination {
            case let .cover(track):
                CoverActionsSheet(
                    track: track,
                    playlistAction: PersonalPlaylistActionPresentation(
                        isCollected: personalPlaylist?.items.contains {
                            $0.track.musicId == track.musicID
                        } == true,
                        playlistName: personalPlaylist?.name ?? PersonalPlaylistDefaults.name
                    ),
                    onAddToQueue: {
                        presentedSheet = nil
                        Task {
                            let added = await playbackService.enqueue(track)
                            toastCenter.show(added ? "已加入待播放" : "歌曲已在待播放中")
                        }
                    },
                    onToggleCollection: {
                        presentedSheet = nil
                        toggleCollection(of: track)
                    },
                    onSelectQuality: { transitionSheet(to: .quality(track)) },
                    onShareLyricsCard: {
                        presentedSheet = nil
                        Task { @MainActor in
                            let artwork = try? await artworkService?.image(for: track)
                            shareCardImage = LyricsShareCardRenderer.render(
                                track: track,
                                artwork: artwork,
                                lyrics: lyricsModel.karaoke,
                                elapsed: playbackService.elapsed
                            )
                        }
                    }
                )
                .presentationDetents([.fraction(0.62)])
                .presentationDragIndicator(.visible)
            case let .quality(track):
                QualitySheet(track: track)
                    .presentationDetents([.fraction(0.72)])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private func closePlayer() {
        selectedSurface = .artwork
        onClose()
    }

    private var isCurrentTrackCollected: Bool {
        guard let track = playbackService.queue.current else { return false }
        return personalPlaylist?.items.contains { $0.track.musicId == track.musicID } == true
    }

    private var playerFooter: some View {
        HStack(spacing: 0) {
            footerButton("quote.bubble", title: "歌词", identifier: "player-lyrics-button", selected: selectedSurface == .lyrics) {
                selectedSurface = selectedSurface == .lyrics ? .artwork : .lyrics
            }
            footerButton("list.bullet", title: "待播放", identifier: "player-queue-button", selected: selectedSurface == .queue) {
                selectedSurface = selectedSurface == .queue ? .artwork : .queue
            }
            footerButton("ellipsis", title: "更多", identifier: "player-cover-menu-button", selected: false, action: showMore)
        }
        .padding(.horizontal, 36)
    }

    private func footerButton(_ symbol: String, title: String, identifier: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.light()
            action()
        } label: {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(selected ? 1 : 0.64))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bounce(haptic: false))
        .disabled(playbackService.queue.current == nil)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func showMore() {
        guard let track = playbackService.queue.current else { return }
        presentedSheet = .cover(track)
    }

    private func toggleCollection(of track: Track) {
        if let playlist = personalPlaylist,
           let index = playlist.orderedItems.firstIndex(where: { $0.track.musicId == track.musicID }) {
            do {
                try LibraryStore(context: modelContext).removeItem(at: index, from: playlist)
                playbackService.onTrackRemovedFromPlaylist(track, playlistID: playlist.id)
                toastCenter.show("已从 \(playlist.name) 移出")
                AppHaptics.medium()
            } catch {
                toastCenter.show("移除失败：\(error.localizedDescription)")
            }
            return
        }

        PersonalPlaylistCollectionFeedback.collect(
            track,
            context: modelContext,
            toastCenter: toastCenter,
            playbackService: playbackService
        )
    }

    private func transitionSheet(to destination: PresentedSheet) {
        presentedSheet = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 180))
            guard !Task.isCancelled else { return }
            presentedSheet = destination
        }
    }
}

private struct PlayerSurfaceContent: View {
    let selectedSurface: PlayerSurface
    let lyricsModel: PlayerLyricsModel
    let pullController: PlayerPullController
    let onShowLyrics: () -> Void
    let onShowArtwork: () -> Void

    @Environment(\.sonarReduceMotion) private var reduceMotion
    @Environment(PlaybackService.self) private var playbackService
    @Environment(\.m3Scheme) private var scheme
    @State private var lyricsOffset: TimeInterval = 0

    private var currentMusicID: String? { playbackService.queue.current?.musicID }

    var body: some View {
        GeometryReader { _ in
            ZStack {
                if selectedSurface == .artwork {
                    VStack(spacing: 0) {
                        AlbumFace(
                            expansionProgress: pullController.pull,
                            onCoverAction: onShowLyrics
                        )
                        .playerDismissGesture(controller: pullController)
                        PlayerMetadata(compact: false)
                    }
                    .transition(.opacity)
                }

                if selectedSurface == .lyrics {
                    VStack(spacing: 0) {
                        PlayerMetadata(compact: true)
                        KaraokeLyricsView(
                            lyrics: lyricsModel.karaoke,
                            errorMessage: lyricsModel.errorMessage,
                            edgeFadeEnabled: true,
                            isVisible: pullController.pull > 0,
                            timeOffset: lyricsOffset
                        )
                        .contentShape(Rectangle())
                        .onTapGesture { onShowArtwork() }
                    }
                    .transition(.opacity)
                }

                if selectedSurface == .queue {
                    QueueFace(presentation: .player)
                        .transition(.opacity)
                }
            }
            .animation(
                reduceMotion ? .easeOut(duration: AppMotion.short) : AppMotion.emphasized(duration: AppMotion.medium, reduceMotion: false),
                value: selectedSurface
            )
        }
        .task(id: currentMusicID) {
            lyricsOffset = LyricsOffsetStore.offset(for: currentMusicID)
        }
    }
}

private struct PlayerTopBar: View {
    let selectedSurface: PlayerSurface
    let onClose: () -> Void
    let isCollected: Bool
    let onToggleCollection: () -> Void

    @Environment(PlaybackService.self) private var playbackService
    @Environment(\.m3Scheme) private var scheme
    @Environment(\.sonarReduceMotion) private var reduceMotion

    private var inkColor: Color { Color(hex: "#F1EEE8") ?? .white }
    private var muteColor: Color { Color(hex: "#9A968F") ?? .white.opacity(0.6) }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button(action: onClose) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(inkColor)
                    .frame(width: 38, height: 38)
                    .background(Circle().strokeBorder(inkColor.opacity(0.16), lineWidth: 1))
            }
            .buttonStyle(.bounce(scale: 0.90, opacity: 0.85, haptic: false))
            .accessibilityLabel("收起播放页")
            .accessibilityHint("返回当前页面")
            .accessibilityIdentifier("player-close-button")

            VStack(alignment: .leading, spacing: 2) {
                Text("SONAR")
                    .font(.system(size: 14, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(inkColor)
                HStack(spacing: 4) {
                    Text(playbackService.state == .playing ? "ON AIR" : "STANDBY")
                        .foregroundStyle(scheme.primary)
                    Text("·")
                        .foregroundStyle(muteColor)
                    Text(selectedSurface == .artwork ? "NOW PLAYING" : selectedSurface.title.uppercased())
                        .foregroundStyle(muteColor)
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(0.6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button(action: onToggleCollection) {
                Image(systemName: isCollected ? "heart.fill" : "heart")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isCollected ? scheme.primary : inkColor)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .frame(width: 38, height: 38)
                    .background(Circle().strokeBorder(inkColor.opacity(0.16), lineWidth: 1))
            }
            .buttonStyle(.bounce(scale: 0.90, opacity: 0.85, haptic: false))
            .disabled(playbackService.queue.current == nil)
            .accessibilityLabel(isCollected ? "取消收藏" : "收藏歌曲")
            .accessibilityIdentifier("player-favorite-button")
        }
        .padding(.horizontal, 20)
        .frame(height: 52)
    }
}

private struct PlayerMetadata: View {
    let compact: Bool

    @Environment(PlaybackService.self) private var playbackService
    @Environment(\.sonarReduceMotion) private var reduceMotion

    private var inkColor: Color { Color(hex: "#F1EEE8") ?? .white }
    private var muteColor: Color { Color(hex: "#9A968F") ?? .white.opacity(0.6) }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if compact {
                PlayerArtwork(
                    track: playbackService.queue.current,
                    size: 46,
                    cornerRadius: 6
                )
                .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: compact ? 3 : 5) {
                Text(playbackService.queue.current?.title ?? "暂无播放")
                    .font(.system(size: compact ? 16 : 24, weight: .semibold))
                    .tracking(compact ? -0.2 : -0.6)
                    .foregroundStyle(inkColor)
                    .lineLimit(1)
                    .id(playbackService.queue.current?.musicID ?? "empty-title")
                    .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                    .clipped()

                Text(playbackService.queue.current?.artist ?? "选择歌曲开始播放")
                    .font(.system(size: compact ? 13 : 15, weight: .regular))
                    .foregroundStyle(inkColor.opacity(0.84))
                    .lineLimit(1)

                if !compact {
                    Text(metaLine)
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .tracking(0.4)
                        .foregroundStyle(muteColor)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(AppMotion.emphasized(duration: 0.42, reduceMotion: reduceMotion), value: playbackService.queue.current?.musicID)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, compact ? 8 : 16)
        .frame(minHeight: compact ? 58 : 84)
    }

    private var metaLine: String {
        guard let track = playbackService.queue.current else { return "SONAR · READY" }
        let album = track.album.isEmpty ? "SINGLE" : track.album
        let source = track.source == .local ? "LOCAL" : "ONLINE"
        return "\(album) · \(source)"
    }
}
