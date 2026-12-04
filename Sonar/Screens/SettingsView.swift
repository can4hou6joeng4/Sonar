import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    let onClose: () -> Void

    private enum PresentedSheet: Identifiable {
        case quality
        case onlinePlaylist(OnlinePlaylistImporting)

        var id: String {
            switch self {
            case .quality: "quality"
            case .onlinePlaylist: "onlinePlaylist"
            }
        }
    }

    @Environment(SonarThemeState.self) private var themeState
    @Environment(UIPlaybackPreferences.self) private var preferences
    @Environment(PlaybackService.self) private var playbackService
    @Environment(AudioCacheController.self) private var audioCache
    @Environment(\.m3Scheme) private var scheme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.onlinePlaylistImporter) private var onlinePlaylistImporter

    @State private var presentedSheet: PresentedSheet?
    @State private var backupDocument: BackupDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var isReadingBackup = false
    @State private var backupMessage: String?
    @State private var cookieInput = ""
    @State private var cookieStatus: String?
    @State private var showClearCacheConfirmation = false
    @AppStorage(NetEaseCookieStore.preferBundledKey) private var preferBundledCookie = false
    @State private var isValidatingCookie = false
    private let cookieStore = NetEaseCookieStore()

    var body: some View {
        @Bindable var themeState = themeState
        @Bindable var preferences = preferences
        @Bindable var audioCache = audioCache

        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(spacing: 0) {
                    sectionTitle("外观")
                    VStack(spacing: 14) {
                        Picker("外观", selection: $themeState.appearanceMode) {
                            Text("浅色").tag(AppearanceMode.light)
                            Text("深色").tag(AppearanceMode.dark)
                            Text("跟随").tag(AppearanceMode.system)
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("settings-appearance-mode")

                        settingRow(
                            icon: "photo.on.rectangle.angled",
                            title: "播放页封面取色",
                            subtitle: "用当前封面动态更新强调色"
                        ) {
                            Toggle("播放页封面取色", isOn: $preferences.coverAccentEnabled)
                                .labelsHidden()
                                .accessibilityIdentifier("settings-cover-accent-toggle")
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("主题强调色")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(scheme.onSurface)
                                Spacer()
                                Text(themeState.selectedPreset.name)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(scheme.onSurfaceVariant)
                            }

                            HStack(spacing: 12) {
                                ForEach(ThemeSeedPreset.featured) { preset in
                                    let isSelected = themeState.selectedPreset == preset && !preferences.coverAccentEnabled
                                    let swatchColor = Color(hex: preset.hex) ?? scheme.primary
                                    Button {
                                        AppHaptics.light()
                                        preferences.coverAccentEnabled = false
                                        themeState.usePreset(preset)
                                    } label: {
                                        Circle()
                                            .fill(swatchColor)
                                            .frame(width: 28, height: 28)
                                            .overlay {
                                                if isSelected {
                                                    Circle()
                                                        .strokeBorder(scheme.onSurface, lineWidth: 2)
                                                        .padding(-4)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("强调色 \(preset.name)")
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)

                    sectionTitle("网易云账号")
                    VStack(spacing: 10) {
                        SecureField("粘贴 Cookie（MUSIC_U=…）", text: $cookieInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 13, design: .monospaced))
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .background(scheme.appInputFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityIdentifier("settings-netease-cookie-field")

                        HStack(spacing: 10) {
                            Button(isValidatingCookie ? "验证中…" : "保存并验证") { saveCookie() }
                                .buttonStyle(.borderedProminent)
                                .tint(scheme.primary)
                                .disabled(isValidatingCookie || cookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .accessibilityIdentifier("settings-netease-cookie-save")
                            Button("清除") { clearCookie() }
                                .buttonStyle(.bordered)
                                .tint(scheme.onSurfaceVariant)
                                .accessibilityIdentifier("settings-netease-cookie-clear")
                            Spacer(minLength: 0)
                        }

                        settingRow(
                            icon: "crown",
                            title: "优先使用内置 SVIP 凭证",
                            subtitle: "包内长期凭证优先于手动 Cookie，适合账号只有体验期时使用"
                        ) {
                            Toggle("优先使用内置 SVIP 凭证", isOn: $preferBundledCookie)
                                .labelsHidden()
                                .accessibilityIdentifier("settings-netease-prefer-bundled")
                        }

                        if let cookieStatus {
                            Text(cookieStatus)
                                .font(.system(size: 12))
                                .foregroundStyle(scheme.onSurfaceVariant)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("歌手 / 专辑 / 分类搜索与更高音质需要登录态；Cookie 只保存在本机钥匙串。")
                                .font(.system(size: 12))
                                .foregroundStyle(scheme.onSurfaceVariant)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)

                    sectionTitle("播放")
                    Button {
                        presentedSheet = .quality
                    } label: {
                        settingRow(
                            icon: "waveform",
                            title: "播放音质",
                            subtitle: playbackService.preferredQuality.title
                        ) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(scheme.outline)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
                    .accessibilityIdentifier("settings-quality-button")

                    sectionTitle("离线缓存")
                    VStack(spacing: 0) {
                        settingRow(
                            icon: "arrow.down.circle",
                            title: "自动缓存",
                            subtitle: audioCache.downloadsText
                        ) {
                            Toggle("自动缓存", isOn: $audioCache.autoCacheEnabled)
                                .labelsHidden()
                                .accessibilityIdentifier("settings-audio-cache-auto")
                        }

                        settingRow(
                            icon: "antenna.radiowaves.left.and.right.slash",
                            title: "蜂窝网络下仅播放已缓存歌曲",
                            subtitle: "当前网络：\(audioCache.networkDescription)"
                        ) {
                            Toggle(
                                "蜂窝网络下仅播放已缓存歌曲",
                                isOn: $audioCache.cellularOnlyCached
                            )
                            .labelsHidden()
                            .accessibilityIdentifier("settings-audio-cache-cellular-only")
                        }

                        Button {
                            showClearCacheConfirmation = true
                        } label: {
                            settingRow(
                                icon: "trash",
                                title: "清除缓存",
                                subtitle: audioCache.usageText
                            ) {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(scheme.outline)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings-audio-cache-clear")
                        // 抽屉内 confirmationDialog 的取消失败，用 alert 做删除确认。
                        .alert(
                            "清除全部缓存？",
                            isPresented: $showClearCacheConfirmation
                        ) {
                            Button("清除缓存", role: .destructive) {
                                Task { await audioCache.clearCache() }
                            }
                            Button("取消", role: .cancel) {}
                        } message: {
                            Text("已缓存的歌曲会从本机删除，再次播放时需要重新下载。")
                        }
                    }
                    .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
                    Text("按所选音质缓存，不设容量上限。空间不足时暂停新增下载，已缓存歌曲保留。")
                        .font(.system(size: 12))
                        .foregroundStyle(scheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
                        .padding(.top, 8)

                    sectionTitle("歌单")
                    VStack(spacing: 0) {
                        backupButton(icon: "music.note.list", title: "从其他播放器导入",
                                     subtitle: "粘贴网易云公开歌单链接", id: "settings-import-online-playlist") {
                            if let onlinePlaylistImporter { presentedSheet = .onlinePlaylist(onlinePlaylistImporter) }
                        }.disabled(onlinePlaylistImporter == nil)
                        backupButton(icon: "square.and.arrow.up", title: "导出备份",
                                     subtitle: "将个人歌单保存到文件", id: "settings-export-playlist") {
                            do {
                                backupDocument = BackupDocument(data: try LibraryStore(context: modelContext).exportPersonalPlaylist())
                                isExporting = true
                            } catch {
                                backupMessage = "导出未完成，请稍后重试。"
                            }
                        }
                        backupButton(icon: "square.and.arrow.down", title: "导入备份",
                                     subtitle: "合并备份中的歌曲，保留现有歌单", id: "settings-import-playlist") {
                            isImporting = true
                        }
                        if isReadingBackup {
                            ProgressView("正在读取备份…")
                                .padding(.vertical, 10)
                        }
                    }
                    .disabled(isReadingBackup)
                    .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)

                    sectionTitle("关于")
                    settingRow(
                        icon: "music.note",
                        title: "Sonar",
                        subtitle: AppVersion.display()
                    ) {
                        EmptyView()
                    }
                    .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
                    .padding(.bottom, 30)
                }
            }
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("settings-scroll")
        }
        .background(scheme.appSurface.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .quality:
                QualitySheet(track: playbackService.queue.current)
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            case let .onlinePlaylist(service):
                OnlinePlaylistImportView(service: service, library: LibraryStore(context: modelContext))
                    .presentationDragIndicator(.visible)
            }
        }
        .fileExporter(isPresented: $isExporting, document: backupDocument,
                      contentType: .json, defaultFilename: "Sonar-歌单备份") { result in
            if case .failure = result { backupMessage = "导出未完成，请重试并选择可写入的位置。" }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { importBackup(at: url) }
            if case .failure = result { backupMessage = "暂时无法打开所选文件，请重试。" }
        }
        .alert("歌单备份", isPresented: Binding(
            get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } }
        )) {
            Button("好", role: .cancel) { backupMessage = nil }
        } message: { Text(backupMessage ?? "") }
    }

    private func backupButton(icon: String, title: String, subtitle: String, id: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            settingRow(icon: icon, title: title, subtitle: subtitle) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(scheme.outline)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func importBackup(at url: URL) {
        isReadingBackup = true
        Task {
            do {
                let data = try await Task.detached(priority: .userInitiated) {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    let data = try handle.read(upToCount: PlaylistBackup.maximumFileSize + 1) ?? Data()
                    guard data.count <= PlaylistBackup.maximumFileSize else {
                        throw CocoaError(.fileReadTooLarge)
                    }
                    return data
                }.value
                let result = try LibraryStore(context: modelContext).importPersonalPlaylist(from: data)
                backupMessage = "已添加 \(result.insertedCount) 首歌曲，跳过 \(result.skippedCount) 首重复歌曲。歌单现有 \(result.totalCount) 首。"
            } catch let error as PlaylistBackupError {
                backupMessage = error.localizedDescription
            } catch {
                backupMessage = "导入未完成。请选择有效的 Sonar 歌单备份（不超过 10 MB），现有歌单会保留。"
            }
            isReadingBackup = false
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("SONAR")
                        .font(.system(size: 16, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(scheme.onSurface)
                    Text("SYSTEM · PREFERENCES")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(scheme.primary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(scheme.onSurface)
                        .frame(width: 34, height: 34)
                        .background(Circle().strokeBorder(scheme.onSurface.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭设置")
                .accessibilityHint("返回当前页面")
                .accessibilityIdentifier("settings-drawer-close")
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 14)

            Rectangle()
                .fill(scheme.onSurface.opacity(0.08))
                .frame(height: 1)
        }
    }

    private func saveCookie() {
        let raw = cookieInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        isValidatingCookie = true
        cookieStatus = nil
        Task {
            do {
                try cookieStore.save(raw)
                let account = try await NetEaseWebClient(cookieStore: cookieStore).account()
                let tier = account.vipType == 0 ? "普通账号" : "会员档位 \(account.vipType)"
                cookieStatus = "已保存：\(account.nickname.isEmpty ? "当前账号" : account.nickname) · \(tier)"
                cookieInput = ""
            } catch {
                cookieStatus = "验证失败：\(error.localizedDescription)"
            }
            isValidatingCookie = false
        }
    }

    private func clearCookie() {
        do {
            try cookieStore.save(nil)
            cookieStatus = "已清除网易云登录态"
        } catch {
            cookieStatus = "清除失败：\(error.localizedDescription)"
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(scheme.onSurfaceVariant)
            Rectangle()
                .fill(scheme.onSurface.opacity(0.08))
                .frame(height: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
        .padding(.top, 22)
        .padding(.bottom, 10)
    }

    private func settingRow<Trailing: View>(
        icon: String,
        title: String,
        subtitle: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(scheme.primary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(scheme.primaryContainer.opacity(0.55))
                )
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(scheme.onSurface)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(scheme.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .frame(minHeight: 56)
        // 整行可点：否则命中区域只覆盖文字，行内空白（尤其元素 frame 中心）点击会落空。
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(scheme.outlineVariant.opacity(0.7))
                .frame(height: 0.5)
                .padding(.leading, 40)
        }
    }
}
