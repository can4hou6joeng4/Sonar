import Combine
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ProfileView: View {
    private enum CacheState {
        case loading
        case loaded(AudioCacheCatalog)
        case unavailable
    }

    private enum PresentedSheet: Identifiable {
        case onlinePlaylist(OnlinePlaylistImporting)
        case credentials

        var id: String {
            switch self {
            case .onlinePlaylist: "onlinePlaylist"
            case .credentials: "credentials"
            }
        }
    }

    let cacheStore: AudioCacheStore

    @Environment(SonarThemeState.self) private var themeState
    @Environment(UIPlaybackPreferences.self) private var preferences
    @Environment(PlaybackService.self) private var playbackService
    @Environment(AudioCacheController.self) private var audioCache
    @Environment(\.m3Scheme) private var scheme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.onlinePlaylistImporter) private var onlinePlaylistImporter
    @Environment(\.artworkService) private var artworkService
    @Environment(\.scenePhase) private var scenePhase

    @State private var cacheState: CacheState = .loading
    @State private var refreshRevision = 0
    @State private var showAllCachedTracks = false
    @State private var showQualityDialog = false
    @State private var showClearCacheConfirmation = false
    @State private var isClearingCache = false

    @State private var presentedSheet: PresentedSheet?
    @State private var backupDocument: BackupDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var isReadingBackup = false
    @State private var backupMessage: String?

    @State private var missingCredentials: Set<FirstLaunchCredentialStore.Field> = []

    private let credentialStore = FirstLaunchCredentialStore()

    var body: some View {
        @Bindable var themeState = themeState
        @Bindable var preferences = preferences
        @Bindable var audioCache = audioCache

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                appearanceSection(themeState: $themeState, preferences: $preferences)
                playbackSection
                cacheSection(audioCache: $audioCache)
                librarySection
                credentialsSection
                aboutSection
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(scheme.onSurface)
        .background(scheme.surfaceContainer.ignoresSafeArea())
        .bottomChromeInset()
        .toolbar(.hidden, for: .navigationBar)
        .accessibilityIdentifier("profile-scroll")
        .task(id: refreshRevision) { await loadCatalog() }
        .onAppear { reloadCredentialStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshRevision += 1
                reloadCredentialStatus()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .sonarAudioCacheDidChange)
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)) { _ in
            if scenePhase == .active { refreshRevision += 1 }
        }
        .confirmationDialog("默认音质", isPresented: $showQualityDialog, titleVisibility: .visible) {
            ForEach(Quality.descendingOrder, id: \.rawValue) { quality in
                Button(quality == playbackService.preferredQuality ? "\(quality.title)（当前）" : quality.title) {
                    Task { _ = await playbackService.setPreferredQuality(quality) }
                }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("清除全部离线缓存？", isPresented: $showClearCacheConfirmation, titleVisibility: .visible) {
            Button("清除缓存", role: .destructive) { clearAllCache() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除所有已缓存的音频文件，个人歌单和收藏记录不会受到影响。")
        }
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case let .onlinePlaylist(service):
                OnlinePlaylistImportView(
                    service: service,
                    library: LibraryStore(context: modelContext),
                    artworkService: artworkService
                )
                .presentationDragIndicator(.visible)
            case .credentials:
                CredentialEditorSheet(
                    credentialStore: credentialStore,
                    missingFields: missingCredentials
                ) {
                    reloadCredentialStatus()
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .fileExporter(
            isPresented: $isExporting,
            document: backupDocument,
            contentType: .json,
            defaultFilename: "Sonar-歌单备份"
        ) { result in
            if case .failure = result {
                backupMessage = "导出未完成，请重试并选择可写入的位置。"
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                importBackup(at: url)
            case .failure:
                backupMessage = "暂时无法打开所选文件，请重试。"
            }
        }
        .alert("歌单备份", isPresented: Binding(
            get: { backupMessage != nil },
            set: { if !$0 { backupMessage = nil } }
        )) {
            Button("好", role: .cancel) { backupMessage = nil }
        } message: {
            Text(backupMessage ?? "")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("ME")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(scheme.primary)
                Text("我的")
                    .font(.system(size: 28, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("profile-title")
            }
            Spacer()
            Text(AppVersion.display())
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(scheme.onSurfaceVariant)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(scheme.surfaceContainerHigh, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(scheme.outlineVariant, lineWidth: 0.8)
                }
                .accessibilityIdentifier("profile-version")
        }
    }

    // MARK: - Sections

    private func appearanceSection(
        themeState: Bindable<SonarThemeState>,
        preferences: Bindable<UIPlaybackPreferences>
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("APPEARANCE", subtitle: "外观与主题")
            cardContainer {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("外观模式", selection: themeState.appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("profile-appearance-picker")

                    Divider().overlay(scheme.outlineVariant)

                    Toggle(isOn: preferences.coverAccentEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("播放页封面取色")
                                .font(.subheadline.weight(.medium))
                            Text("开启后主题强调色将随当前播放封面动态变化")
                                .font(.caption)
                                .foregroundStyle(scheme.onSurfaceVariant)
                        }
                    }
                    .tint(scheme.primary)
                    .accessibilityIdentifier("profile-cover-accent-toggle")

                    VStack(alignment: .leading, spacing: 8) {
                        Text("预设强调色")
                            .font(.caption)
                            .foregroundStyle(scheme.onSurfaceVariant)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(ThemeSeedPreset.allCases) { preset in
                                    presetSwatch(preset)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    Divider().overlay(scheme.outlineVariant)

                    Toggle(isOn: preferences.motionEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("界面动效")
                                .font(.subheadline.weight(.medium))
                            Text("关闭后将减少转场与律动动画")
                                .font(.caption)
                                .foregroundStyle(scheme.onSurfaceVariant)
                        }
                    }
                    .tint(scheme.primary)
                    .accessibilityIdentifier("profile-motion-toggle")
                }
            }
        }
    }

    private func presetSwatch(_ preset: ThemeSeedPreset) -> some View {
        let isSelected = !preferences.coverAccentEnabled && themeState.selectedPreset == preset
        let swatchColor = Color(hex: preset.hex) ?? scheme.primary
        return Button {
            AppHaptics.light()
            preferences.coverAccentEnabled = false
            themeState.usePreset(preset)
        } label: {
            ZStack {
                Circle()
                    .fill(swatchColor)
                    .frame(width: 28, height: 28)
                if isSelected {
                    Circle()
                        .strokeBorder(scheme.onSurface, lineWidth: 2)
                        .frame(width: 34, height: 34)
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 36, height: 36)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("profile-preset-\(preset.rawValue)")
    }

    private var playbackSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("PLAYBACK", subtitle: "播放")
            cardContainer {
                actionRow(
                    icon: "waveform",
                    title: "默认音质",
                    subtitle: "在线播放与自动缓存优先使用的音质档位",
                    trailingText: playbackService.preferredQuality.title,
                    identifier: "profile-quality-row"
                ) {
                    showQualityDialog = true
                }
            }
        }
    }

    private func cacheSection(audioCache: Bindable<AudioCacheController>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("OFFLINE CACHE", subtitle: "离线缓存")
            cardContainer {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: audioCache.autoCacheEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("自动缓存")
                                .font(.subheadline.weight(.medium))
                            Text("在 Wi-Fi 下播放时自动缓存当前和后续歌曲")
                                .font(.caption)
                                .foregroundStyle(scheme.onSurfaceVariant)
                        }
                    }
                    .tint(scheme.primary)
                    .accessibilityIdentifier("profile-autocache-toggle")

                    Divider().overlay(scheme.outlineVariant)

                    Toggle(isOn: audioCache.cellularOnlyCached) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("蜂窝网络仅播已缓存")
                                .font(.subheadline.weight(.medium))
                            Text("使用移动数据时跳过未缓存歌曲，节省流量")
                                .font(.caption)
                                .foregroundStyle(scheme.onSurfaceVariant)
                        }
                    }
                    .tint(scheme.primary)
                    .accessibilityIdentifier("profile-cellular-cached-toggle")

                    Divider().overlay(scheme.outlineVariant)

                    cacheContent
                }
            }
        }
    }

    @ViewBuilder
    private var cacheContent: some View {
        switch cacheState {
        case .loading:
            HStack(spacing: 10) {
                ProgressView().tint(scheme.primary)
                Text("正在读取缓存…")
                    .font(.subheadline)
                    .foregroundStyle(scheme.onSurfaceVariant)
            }
            .padding(.vertical, 4)
        case .loaded(let catalog):
            cacheSummary(catalog)
            if catalog.tracks.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("暂无已缓存歌曲")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityIdentifier("profile-cache-empty")
                    Text("在 Wi-Fi 下播放在线歌曲时，Sonar 会自动缓存正在播放和接下来播放的歌曲。")
                        .font(.footnote)
                        .foregroundStyle(scheme.onSurfaceVariant)
                }
                .padding(.top, 2)
            } else {
                let visibleTracks = showAllCachedTracks ? catalog.tracks : Array(catalog.tracks.prefix(5))
                LazyVStack(spacing: 0) {
                    ForEach(visibleTracks) { track in
                        cacheRow(track)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("profile-cache-list")

                if catalog.tracks.count > 5 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showAllCachedTracks.toggle()
                        }
                    } label: {
                        Text(showAllCachedTracks ? "收起列表" : "展开全部 \(catalog.tracks.count) 首")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(scheme.primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("profile-cache-expand-toggle")
                }
            }
        case .unavailable:
            VStack(alignment: .leading, spacing: 8) {
                Text("暂时无法读取缓存目录")
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("profile-cache-error")
                Text("读取失败不会清除已缓存的歌曲。")
                    .font(.footnote)
                    .foregroundStyle(scheme.onSurfaceVariant)
                Button("重试") { refreshRevision += 1 }
                    .buttonStyle(.bordered)
                    .tint(scheme.primary)
            }
        }
    }

    private func cacheSummary(_ catalog: AudioCacheCatalog) -> some View {
        HStack(alignment: .center, spacing: 12) {
            summaryMetric("缓存歌曲", value: "\(catalog.tracks.count) 首", identifier: "profile-cache-count")
            summaryMetric("音频占用", value: formatBytes(catalog.totalBytes), identifier: "profile-cache-size")
            if !catalog.tracks.isEmpty || catalog.totalBytes > 0 {
                Button(role: .destructive) {
                    showClearCacheConfirmation = true
                } label: {
                    if isClearingCache {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("清除")
                            .font(.caption.weight(.semibold))
                    }
                }
                .buttonStyle(.bordered)
                .tint(scheme.error)
                .disabled(isClearingCache)
                .accessibilityIdentifier("profile-clear-cache")
            }
        }
        .padding(12)
        .background(scheme.surfaceContainer, in: RoundedRectangle(cornerRadius: 10))
    }

    private func summaryMetric(_ title: String, value: String, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(scheme.onSurfaceVariant)
            Text(value)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
                .accessibilityIdentifier(identifier)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cacheRow(_ track: AudioCacheCatalog.TrackEntry) -> some View {
        let title = track.title.isEmpty ? "未知曲目" : track.title
        let artist = track.artist.isEmpty ? "未知歌手" : track.artist
        let metadata = track.album.isEmpty ? artist : "\(artist) · \(track.album)"
        let qualities = track.qualities.map(\.badgeTitle).joined(separator: " · ")

        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: "music.note")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(scheme.primary)
                .frame(width: 36, height: 36)
                .background(scheme.primaryContainer, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(metadata)
                    .font(.caption)
                    .foregroundStyle(scheme.onSurfaceVariant)
                    .lineLimit(1)
                Text("\(qualities) · \(formatBytes(track.byteCount))")
                    .font(.caption2)
                    .foregroundStyle(scheme.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("profile-cache-row-\(track.id)")
    }

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("LIBRARY", subtitle: "歌单与备份")
            cardContainer {
                VStack(spacing: 12) {
                    actionRow(
                        icon: "music.note.list",
                        title: "从其他播放器导入",
                        subtitle: "粘贴网易云公开歌单链接",
                        identifier: "profile-import-online-playlist"
                    ) {
                        if let onlinePlaylistImporter {
                            presentedSheet = .onlinePlaylist(onlinePlaylistImporter)
                        }
                    }
                    .disabled(onlinePlaylistImporter == nil)

                    Divider().overlay(scheme.outlineVariant)

                    actionRow(
                        icon: "square.and.arrow.up",
                        title: "导出歌单备份",
                        subtitle: "将个人歌单保存为 JSON 文件",
                        identifier: "profile-export-playlist"
                    ) {
                        do {
                            backupDocument = BackupDocument(
                                data: try LibraryStore(context: modelContext).exportPersonalPlaylist()
                            )
                            isExporting = true
                        } catch {
                            backupMessage = "导出未完成，请稍后重试。"
                        }
                    }

                    Divider().overlay(scheme.outlineVariant)

                    actionRow(
                        icon: "square.and.arrow.down",
                        title: "导入歌单备份",
                        subtitle: "合并备份中的歌曲，保留现有歌单",
                        identifier: "profile-import-playlist"
                    ) {
                        isImporting = true
                    }

                    if isReadingBackup {
                        ProgressView("正在读取备份…")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                }
                .disabled(isReadingBackup)
            }
        }
    }

    private var credentialsSection: some View {
        let chkszReady = !missingCredentials.contains(.chkszKey)
        let cookieReady = !missingCredentials.contains(.netEaseCookie)
        let statusText = (chkszReady && cookieReady) ? "已就绪" : "待完善"

        return VStack(alignment: .leading, spacing: 10) {
            sectionLabel("CREDENTIALS", subtitle: "音源凭据")
            cardContainer {
                actionRow(
                    icon: "key.horizontal",
                    title: "管理音源凭据",
                    subtitle: "ChKSz Key \(chkszReady ? "已配置" : "未配置") · 网易云 Cookie \(cookieReady ? "已配置" : "未配置")",
                    trailingText: statusText,
                    identifier: "profile-credentials-row"
                ) {
                    presentedSheet = .credentials
                }
            }
        }
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("ABOUT", subtitle: "关于")
            cardContainer {
                HStack(spacing: 12) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(scheme.primary)
                        .frame(width: 36, height: 36)
                        .background(scheme.primaryContainer, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sonar")
                            .font(.subheadline.weight(.semibold))
                        Text(AppVersion.display())
                            .font(.caption)
                            .foregroundStyle(scheme.onSurfaceVariant)
                    }
                    Spacer()
                }
            }
        }
    }

    // MARK: - Helpers

    private func sectionLabel(_ code: String, subtitle: String) -> some View {
        HStack(spacing: 8) {
            Text(code)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(scheme.primary)
            Text(subtitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(scheme.onSurfaceVariant)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(scheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(scheme.outlineVariant, lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
    }

    private func actionRow(
        icon: String,
        title: String,
        subtitle: String,
        trailingText: String? = nil,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            AppHaptics.light()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(scheme.primary)
                    .frame(width: 32, height: 32)
                    .background(scheme.primaryContainer, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(scheme.onSurface)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(scheme.onSurfaceVariant)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                if let trailingText {
                    Text(trailingText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(scheme.onSurfaceVariant)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(scheme.onSurfaceVariant)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        if bytes == 0 { return "0 KB" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func loadCatalog() async {
        let revision = refreshRevision
        let updatedState: CacheState
        do {
            updatedState = .loaded(try await cacheStore.catalog())
        } catch is CancellationError {
            return
        } catch {
            updatedState = .unavailable
        }
        guard !Task.isCancelled, refreshRevision == revision else { return }
        cacheState = updatedState
    }

    private func clearAllCache() {
        isClearingCache = true
        Task {
            await audioCache.clearCache()
            isClearingCache = false
            refreshRevision += 1
        }
    }

    private func reloadCredentialStatus() {
        missingCredentials = (try? credentialStore.missingFields()) ?? [.chkszKey, .netEaseCookie]
    }

    private func importBackup(at url: URL) {
        isReadingBackup = true
        Task {
            let result: Result<PlaylistImportResult, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url)
                    return await MainActor.run {
                        Result { try LibraryStore(context: modelContext).importPersonalPlaylist(from: data) }
                    }
                } catch {
                    return .failure(error)
                }
            }.value
            isReadingBackup = false
            switch result {
            case .success(let summary):
                backupMessage = "已导入 \(summary.insertedCount) 首歌曲到「\(summary.playlistName)」（跳过 \(summary.skippedCount) 首重复歌曲）。"
            case .failure(let error):
                backupMessage = (error as? LocalizedError)?.errorDescription ?? "备份文件无法读取或格式不受支持。"
            }
        }
    }
}

private struct CredentialEditorSheet: View {
    let credentialStore: FirstLaunchCredentialStore
    let missingFields: Set<FirstLaunchCredentialStore.Field>
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.m3Scheme) private var scheme

    @State private var chkszKey = ""
    @State private var netEaseCookie = ""
    @State private var statusMessage: String?
    @State private var isError = false

    private let cookieStore = NetEaseCookieStore()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("凭据仅保存在本机钥匙串中，用于歌曲搜索与播放解析。留空表示保持当前已保存的值不变。")
                        .font(.footnote)
                        .foregroundStyle(scheme.onSurfaceVariant)

                    fieldBlock(
                        title: "ChKSz API Key",
                        status: missingFields.contains(.chkszKey) ? "未配置" : "已配置",
                        placeholder: "输入新的 ChKSz Key（留空则不修改）",
                        text: $chkszKey,
                        identifier: "profile-credential-chksz"
                    )

                    fieldBlock(
                        title: "网易云登录 Cookie",
                        status: missingFields.contains(.netEaseCookie) ? "未配置" : "已配置",
                        placeholder: "粘贴 MUSIC_U 或完整 Cookie（留空则不修改）",
                        text: $netEaseCookie,
                        identifier: "profile-credential-cookie"
                    )

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(isError ? scheme.error : scheme.primary)
                            .accessibilityIdentifier("profile-credential-status")
                    }

                    Button("保存更改", action: save)
                        .buttonStyle(.borderedProminent)
                        .tint(scheme.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("profile-credential-save")

                    Button("清除本机保存的网易云 Cookie", role: .destructive) {
                        clearNetEaseCookie()
                    }
                    .font(.footnote.weight(.medium))
                    .accessibilityIdentifier("profile-credential-clear-cookie")
                }
                .padding(20)
            }
            .background(scheme.surfaceContainer.ignoresSafeArea())
            .navigationTitle("音源凭据")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func fieldBlock(
        title: String,
        status: String,
        placeholder: String,
        text: Binding<String>,
        identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(status)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(scheme.onSurfaceVariant)
            }
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .background(scheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(scheme.outlineVariant, lineWidth: 0.8)
                }
                .accessibilityIdentifier(identifier)
        }
    }

    private func save() {
        let trimmedKey = chkszKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCookie = netEaseCookie.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty || !trimmedCookie.isEmpty else {
            isError = true
            statusMessage = "请至少填写一项需要更新的凭据。"
            return
        }
        do {
            try credentialStore.update(
                chkszKey: trimmedKey.isEmpty ? nil : trimmedKey,
                netEaseCookie: trimmedCookie.isEmpty ? nil : trimmedCookie
            )
            isError = false
            statusMessage = "凭据已保存到本机钥匙串。"
            chkszKey = ""
            netEaseCookie = ""
            onSaved()
        } catch {
            isError = true
            statusMessage = (error as? LocalizedError)?.errorDescription ?? "凭据保存失败，请重试。"
        }
    }

    private func clearNetEaseCookie() {
        do {
            try cookieStore.save(nil)
            isError = false
            statusMessage = "已清除本机保存的网易云 Cookie。"
            onSaved()
        } catch {
            isError = true
            statusMessage = "清除失败，请稍后重试。"
        }
    }
}
