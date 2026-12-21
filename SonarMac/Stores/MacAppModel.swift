import AppKit
import Observation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Process-owned services. Every window and the notch use this same player and store.
@MainActor @Observable
final class MacAppModel {
    static let defaultAccentHex = NCMDesignTokens.Palette.dark.accent
    static let defaultAccentColor = Color(red: 0xE8 / 255.0, green: 0xA7 / 255.0, blue: 0x7A / 255.0)
    static let lightBrandAccentColor = Color(red: 0xC8 / 255.0, green: 0x6D / 255.0, blue: 0x3B / 255.0)

    static func brandAccent(for colorScheme: ColorScheme) -> Color {
        if colorScheme == .dark {
            return Color(hex: NCMDesignTokens.Palette.dark.accent) ?? defaultAccentColor
        }
        return Color(hex: NCMDesignTokens.Palette.light.accent) ?? lightBrandAccentColor
    }

    let runtime: SourceRuntime
    let onlinePlaylistImporter: OnlinePlaylistImportService
    let playback: PlaybackService
    let sleepTimer = SleepTimer()
    let artworkService: ArtworkService?
    private(set) var library: LibraryStore?
    private(set) var libraryTracks: [Track] = []
    private(set) var recentTracks: [Track] = []
    private(set) var lyrics: LyricsDocument?
    private(set) var artwork: NSImage?
    private(set) var accentHex: String = MacAppModel.defaultAccentHex
    private(set) var libraryFailed = false
    var errorMessage: String?
    var notice: String?

    var accentColor: Color {
        Color(hex: accentHex) ?? Self.defaultAccentColor
    }
    var playbackActionTitle: String {
        if playback.state == .loading && playback.playbackRequested { return "取消加载" }
        if case .failed = playback.state { return "重试播放" }
        return playback.playbackRequested ? "暂停" : "播放"
    }
    var notchEnabled: Bool {
        didSet {
            UserDefaults.standard.set(notchEnabled, forKey: "macNotchEnabled")
            notchController?.setEnabled(notchEnabled)
        }
    }
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private var notchController: NotchWindowController?
    @ObservationIgnored private var detailTask: Task<Void, Never>?
    @ObservationIgnored private let detailRefresh: TrackDetailRefreshCoordinator
    @ObservationIgnored private var observedTrackID: String?
    @ObservationIgnored private var recordedTrackID: String?

    static var storeURL: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("cn.bobochang.sonar.mac", isDirectory: true)
            .appendingPathComponent("Sonar.store")
    }

    init() {
        let credentials = BuildCredentialStore()
        let breaker = ChkszCircuitBreaker()
        let api = ChkszAPIClient(credentials: credentials, breaker: breaker, requestTimeout: 15)
        let netease = ChkszNetEaseClient(api: api)
        let direct = NetEaseWebClient()
        let runtime = NetEaseRuntimeDecorator(
            base: ChkszSourceRuntime(netease: netease),
            client: direct
        )
        self.runtime = runtime
        onlinePlaylistImporter = OnlinePlaylistImportService(chkszAPI: api)
        playback = PlaybackService(resolver: PlaybackResolverPipeline.make(
            primary: PlaybackURLResolver(credentials: credentials, breaker: breaker, chkszAPI: api, netease: netease),
            direct: NetEasePlaybackResolver(client: direct)
        ))
        artworkService = try? ArtworkService(sourceRuntime: runtime,
            cacheDirectory: URL.cachesDirectory.appendingPathComponent("cn.bobochang.sonar.mac/Artwork"))
        detailRefresh = TrackDetailRefreshCoordinator(sourceRuntime: runtime)
        notchEnabled = UserDefaults.standard.object(forKey: "macNotchEnabled") as? Bool ?? true
        retryLibrary()
        observePlayback()
    }

    func start() {
        guard notchController == nil else { return }
        PerfLog.mark("mac_launch")
        notchController = NotchWindowController(model: self)
        notchController?.setEnabled(notchEnabled)
        // 冷启动沿用 iOS 的断点续播：恢复为暂停态，由用户决定是否继续。
        Task { [weak self] in
            await self?.playback.restoreLastSessionIfNeeded()
        }
    }

    func retryLibrary() {
        guard container == nil else { return }
        do {
            try FileManager.default.createDirectory(at: Self.storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let container = try SonarModelContainer.make(url: Self.storeURL)
            self.container = container
            library = LibraryStore(container: container)
            libraryFailed = false
            reloadLibrary()
        } catch {
            libraryFailed = true
        }
    }

    func reloadLibrary() {
        guard let library else { return }
        do {
            libraryTracks = try library.ensurePersonalPlaylist().orderedItems.compactMap { $0.track.track }
            recentTracks = try library.recentTracks()
        } catch { errorMessage = "无法读取资料库，请重试。原有资料仍然保留。" }
    }

    func play(_ tracks: [Track], at index: Int = 0) async {
        guard tracks.indices.contains(index) else { return }
        await playback.replaceQueue(tracks, startingAt: index)
    }

    func playFavorites(at index: Int = 0) async {
        guard let library, libraryTracks.indices.contains(index) else { return }
        do {
            let playlist = try library.ensurePersonalPlaylist()
            await playback.replaceQueue(libraryTracks, startingAt: index, activePlaylistID: playlist.id)
        } catch { errorMessage = "无法打开个人歌单，请重试。" }
    }

    func isFavorite(_ track: Track) -> Bool {
        libraryTracks.contains { $0.musicID == track.musicID }
    }

    func toggleFavorite(_ track: Track) {
        if isFavorite(track) {
            removeFavorite(track)
        } else {
            collect(track)
        }
    }

    func collect(_ track: Track) {
        guard let library else { return }
        do {
            let result = try library.collect(track)
            playback.onTrackAddedToPlaylist(track, playlistID: result.playlist.id)
            reloadLibrary()
            notice = result.inserted ? "已加入个人歌单" : "这首歌已在个人歌单中"
        } catch { errorMessage = "收藏未保存，请重试。" }
    }

    func removeFavorite(_ track: Track) {
        guard let library else { return }
        do {
            let playlist = try library.ensurePersonalPlaylist()
            guard let index = playlist.orderedItems.firstIndex(where: { $0.track.musicId == track.musicID }) else { return }
            try library.removeItem(at: index, from: playlist)
            playback.onTrackRemovedFromPlaylist(track, playlistID: playlist.id)
            reloadLibrary()
            notice = "已将「\(track.title)」移出歌单"
        } catch { errorMessage = "未能从歌单移除，请重试。" }
    }

    func importLocalMusic() {
        guard let library else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "选择音频文件或音乐文件夹 (支持 MP3, FLAC, M4A, WAV 等)"
        panel.prompt = "导入"
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            guard !urls.isEmpty else { return }
            Task { @MainActor in
                let tracks = await LocalAudioScanner.scan(urls: urls)
                guard !tracks.isEmpty else {
                    self?.errorMessage = "未在所选文件或目录中找到受支持的音频文件"
                    return
                }
                var inserted = 0
                for track in tracks {
                    do {
                        let res = try library.collect(track)
                        if res.inserted { inserted += 1 }
                    } catch {}
                }
                self?.reloadLibrary()
                self?.notice = "已导入 \(inserted) 首本地歌曲，重复项已跳过"
            }
        }
    }

    func importBackup() {
        guard let library else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "导入 Sonar 歌单备份，已有歌曲会自动去重。"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                do {
                    let result = try library.importPersonalPlaylist(from: Data(contentsOf: url))
                    self?.reloadLibrary()
                    self?.notice = "已导入 \(result.insertedCount) 首歌曲，跳过 \(result.skippedCount) 首重复歌曲"
                } catch { self?.errorMessage = "导入失败：\(error.localizedDescription)" }
            }
        }
    }

    func exportBackup() {
        do {
            guard let data = try library?.exportPersonalPlaylist() else { return }
            save(data, name: "Sonar-歌单.json", successMessage: "歌单备份已导出")
        } catch { errorMessage = "导出失败，请重试。" }
    }

    func exportRecovery() {
        do { save(try StoreRecoveryArchive.capture(storeURL: Self.storeURL), name: "Sonar-资料库恢复.json") }
        catch { errorMessage = error.localizedDescription }
    }

    private func save(_ data: Data, name: String, successMessage: String? = nil) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = name
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
                if let successMessage {
                    Task { @MainActor in self?.notice = successMessage }
                }
            } catch { Task { @MainActor in self?.errorMessage = "文件未能保存，请重试。" } }
        }
    }

    func showNotch() {
        notchEnabled = true
        start()
        notchController?.expand(keyboard: true)
    }

    func toggleNotch() {
        if !notchEnabled { showNotch() }
        else { notchController?.toggleExpanded() }
    }

    private func observePlayback() {
        withObservationTracking {
            _ = playback.queue.current?.musicID
            _ = playback.state
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.synchronizePlayback()
                self.observePlayback()
            }
        }
    }

    private func synchronizePlayback() {
        let track = playback.queue.current
        if track?.musicID != observedTrackID {
            observedTrackID = track?.musicID
            recordedTrackID = nil
            artwork = nil
            accentHex = Self.defaultAccentHex
            lyrics = nil
            playback.updateNowPlayingArtwork(nil)
            detailTask?.cancel()
            if let track {
                detailTask = Task { [weak self] in
                    guard let self else { return }
                    async let image = self.artworkService?.image(for: track)
                    async let info = self.runtime.lyric(track)
                    if let image = try? await image, !Task.isCancelled, self.observedTrackID == track.musicID {
                        self.artwork = image
                        self.accentHex = ArtworkPalette.accentHex(from: image) ?? Self.defaultAccentHex
                        self.playback.updateNowPlayingArtwork(image)
                    }
                    if let info = try? await info, !Task.isCancelled, self.observedTrackID == track.musicID {
                        self.lyrics = LRCParser.document(lyric: info.lyric, translated: info.tlyric)
                    }
                    if let library = self.library, !Task.isCancelled,
                       let outcome = try? await self.detailRefresh.refresh(track, store: library),
                       case let .refreshed(refreshed) = outcome,
                       !Task.isCancelled, self.playback.queue.current?.musicID == track.musicID {
                        self.playback.updateTrackMetadata(refreshed)
                        self.reloadLibrary()
                    }
                }
            }
        }
        if playback.state == .playing, let track, recordedTrackID != track.musicID, let library {
            do {
                try library.recordRecent(track)
                recordedTrackID = track.musicID
                reloadLibrary()
            } catch { errorMessage = "最近播放未能保存，播放仍可继续。" }
        }
    }
}
