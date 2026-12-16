import Foundation
import Observation
import OSLog

@MainActor
@Observable
final class AudioCacheController: PlaybackAudioCaching {
    private static let autoCacheKey = "sonar.audioCache.autoCacheEnabled"
    private static let cellularOnlyKey = "sonar.audioCache.cellularOnlyCached"
    private static let logger = Logger(subsystem: "cn.bobochang.sonar", category: "AudioCache")

    var autoCacheEnabled: Bool {
        get { storedAutoCacheEnabled }
        set {
            guard !usesFixedDefaults else { return }
            storedAutoCacheEnabled = newValue
        }
    }

    var cellularOnlyCached: Bool {
        get { storedCellularOnlyCached }
        set {
            guard !usesFixedDefaults else { return }
            storedCellularOnlyCached = newValue
        }
    }

    private var storedAutoCacheEnabled: Bool {
        didSet {
            defaults.set(storedAutoCacheEnabled, forKey: Self.autoCacheKey)
            guard oldValue != storedAutoCacheEnabled else { return }
            replaceRequestToken()
            // 新开启的批次也等待此前关闭/清空完成，旧取消不能杀掉新任务。
            let previous = mutationTask
            let downloader = self.downloader
            mutationTask = Task {
                await previous?.value
                await downloader.cancelAll()
            }
            NotificationCenter.default.post(name: .sonarPlaybackDataPolicyDidChange, object: nil)
        }
    }

    private var storedCellularOnlyCached: Bool {
        didSet {
            defaults.set(storedCellularOnlyCached, forKey: Self.cellularOnlyKey)
            NotificationCenter.default.post(name: .sonarPlaybackDataPolicyDidChange, object: nil)
        }
    }

    private let store: AudioCacheStore
    private let downloader: AudioCacheDownloader
    private let network: NetworkStatusMonitor
    private let defaults: UserDefaults
    private let usesFixedDefaults: Bool
    private var mutationTask: Task<Void, Never>?
    private var requestToken = AudioCacheRequestToken()
    private var clearingCount = 0
    private var cacheRevision = 0

    init(
        store: AudioCacheStore,
        downloader: AudioCacheDownloader,
        network: NetworkStatusMonitor,
        defaults: UserDefaults = .standard,
        usesFixedDefaults: Bool = false
    ) {
        self.store = store
        self.downloader = downloader
        self.network = network
        self.defaults = defaults
        self.usesFixedDefaults = usesFixedDefaults
        storedAutoCacheEnabled = usesFixedDefaults || (defaults.object(forKey: Self.autoCacheKey) as? Bool ?? true)
        storedCellularOnlyCached = usesFixedDefaults || (defaults.object(forKey: Self.cellularOnlyKey) as? Bool ?? true)
        if !autoCacheEnabled { requestToken.cancel() }
    }

    deinit {
        MainActor.assumeIsolated {
            requestToken.cancel()
        }
    }

    // MARK: - PlaybackAudioCaching

    func cachedURL(for track: Track, preferred: Quality, allowLowerQuality: Bool) async -> (url: URL, quality: Quality)? {
        guard clearingCount == 0 else { return nil }
        let revision = cacheRevision
        let result = await store.cachedURL(for: track, preferred: preferred, allowLowerQuality: allowLowerQuality)
        guard revision == cacheRevision, clearingCount == 0 else { return nil }
        return result
    }

    func cachedMusicIDs(for tracks: [Track]) async -> Set<String> {
        guard clearingCount == 0 else { return [] }
        return await store.cachedMusicIDs(for: Set(tracks.map(\.musicID)))
    }

    func invalidateCachedAudio(for track: Track, url: URL) async {
        cacheRevision += 1
        do { try await store.invalidate(for: track, url: url) } catch {
            Self.logger.error("cache_invalidation_failed code=\((error as NSError).code, privacy: .public)")
        }
    }

    func cacheTracks(_ tracks: [Track], quality: Quality, priorityFirst: Bool) async {
        let token = requestToken
        await mutationTask?.value
        guard canEnqueue(token) else { return }
        for (index, track) in tracks.enumerated() {
            guard !Task.isCancelled, canEnqueue(token) else { return }
            await downloader.enqueue(
                track: track, quality: quality, priorityFirst: priorityFirst && index == 0,
                permission: token
            )
        }
    }

    func handleNetworkChange(isExpensive: Bool) async {
        await mutationTask?.value
        // 读取当前路径，延迟到达的旧通知不能恢复一个已经断开的网络。
        if autoCacheEnabled, clearingCount == 0, network.allowsDownloads {
            await downloader.resume()
        } else {
            await downloader.suspendForExpensiveNetwork()
        }
    }

    func clearCache() async {
        clearingCount += 1
        cacheRevision += 1
        replaceRequestToken()
        let previous = mutationTask
        let downloader = self.downloader
        let store = self.store
        let operation = Task {
            await previous?.value
            await downloader.cancelAll()
            do { try await store.clear() } catch {
                Self.logger.error("cache_clear_failed code=\((error as NSError).code, privacy: .public)")
            }
        }
        mutationTask = operation
        await operation.value
        clearingCount -= 1
        if clearingCount == 0 {
            replaceRequestToken()
            if autoCacheEnabled, network.allowsDownloads { await downloader.resume() }
        }
    }

    private func canEnqueue(_ token: AudioCacheRequestToken) -> Bool {
        token === requestToken && !token.isCancelled && autoCacheEnabled && clearingCount == 0 && network.allowsDownloads
    }

    private func replaceRequestToken() {
        requestToken.cancel()
        requestToken = AudioCacheRequestToken()
        if !autoCacheEnabled || clearingCount > 0 { requestToken.cancel() }
    }
}
