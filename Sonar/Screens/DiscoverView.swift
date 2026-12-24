import SwiftData
import SwiftUI
import UIKit

private struct LowfreqHomeMeter: View {
    let isPlaying: Bool
    let accent: Color
    @Environment(\.sonarReduceMotion) private var reduceMotion

    private let bars: [CGFloat] = [0.62, 1.0, 0.84, 0.70, 0.90, 0.58, 0.76, 0.50, 0.66]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let ph = (t * 112.0 / 60.0).truncatingRemainder(dividingBy: 1.0)
            let env = exp(-ph * 5.5)
            let off = exp(-((ph + 0.5).truncatingRemainder(dividingBy: 1.0)) * 7.0) * 0.35

            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<bars.count, id: \.self) { k in
                    let active = 0.28 + 0.72 * min(1.0, Double(bars[k]) * env + (k > 4 ? off : off * 0.3))
                    let v = (isPlaying && !reduceMotion) ? active : (0.20 + 0.65 * Double(bars[k]))
                    RoundedRectangle(cornerRadius: 0.5)
                        .fill(accent)
                        .frame(width: 2, height: max(2, 11 * v))
                }
            }
            .frame(height: 11, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

private struct LowfreqHomeScrubber: View {
    let value: TimeInterval
    let duration: TimeInterval
    let ink: Color
    let accent: Color
    let isEnabled: Bool
    let onEditing: (TimeInterval) -> Void
    let onCommit: (TimeInterval) -> Void

    @State private var isDragging = false

    private var canInteract: Bool {
        isEnabled && duration.isFinite && duration > 0
    }

    private var progress: CGFloat {
        guard duration.isFinite, duration > 0, value.isFinite else { return 0 }
        return min(max(value / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let knobSize: CGFloat = 10
            let fillWidth = max(0, width * progress)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(ink.opacity(0.12))
                    .frame(height: 2)
                Capsule()
                    .fill(accent)
                    .frame(width: fillWidth, height: 2)
                Circle()
                    .fill(accent)
                    .frame(width: knobSize, height: knobSize)
                    .scaleEffect(isDragging ? 1 : 0.01)
                    .opacity(isDragging ? 1 : 0)
                    .offset(x: min(max(fillWidth - knobSize / 2, 0), max(0, width - knobSize)))
                    .animation(.easeOut(duration: 0.14), value: isDragging)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard canInteract else { return }
                        if !isDragging {
                            isDragging = true
                            AppHaptics.light()
                        }
                        onEditing(targetTime(at: gesture.location.x, width: width))
                    }
                    .onEnded { gesture in
                        guard canInteract else {
                            isDragging = false
                            return
                        }
                        isDragging = false
                        onCommit(targetTime(at: gesture.location.x, width: width))
                    }
            )
        }
        .allowsHitTesting(canInteract)
        .accessibilityElement()
        .accessibilityLabel("播放进度")
        .accessibilityValue("\(Int(progress * 100))%")
        .accessibilityIdentifier("home-progress-slider")
        .accessibilityAdjustableAction { direction in
            guard canInteract else { return }
            let delta: TimeInterval = direction == .increment ? 5 : -5
            let base = value.isFinite ? value : 0
            onCommit(min(max(base + delta, 0), duration))
        }
    }

    private func targetTime(at x: CGFloat, width: CGFloat) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        return min(max(x / width, 0), 1) * duration
    }
}

struct DiscoverView: View {
    let showsSpotlight: Bool
    let onShowCollection: () -> Void
    let onOpenSearch: () -> Void
    let onOpenPlayer: () -> Void

    @Environment(PlaybackService.self) private var playbackService
    @Environment(ToastCenter.self) private var toastCenter
    @Environment(\.modelContext) private var modelContext
    @Environment(\.m3Scheme) private var scheme
    @Environment(\.sonarReduceMotion) private var reduceMotion
    @Environment(\.shellSafeAreaInsets) private var safeAreaInsets
    @Environment(\.trackDetailRefreshCoordinator) private var trackDetailRefreshCoordinator
    @Query(sort: \Playlist.sortIndex) private var libraryPlaylists: [Playlist]
    @State private var actionError: String?
    @State private var selectedTrackForActions: Track?
    @State private var scrubberDragValue: TimeInterval?

    init(
        showsSpotlight: Bool = true,
        onOpenSearch: @escaping () -> Void = {},
        onShowCollection: @escaping () -> Void = {},
        onOpenPlayer: @escaping () -> Void = {}
    ) {
        self.showsSpotlight = showsSpotlight
        self.onShowCollection = onShowCollection
        self.onOpenSearch = onOpenSearch
        self.onOpenPlayer = onOpenPlayer
    }

    private var personalPlaylist: Playlist? {
        libraryPlaylists.first {
            $0.isPrimaryPersonal && !$0.isArchived && !$0.isSystem && $0.kind == .music
        }
    }

    var body: some View {
        let playlist = personalPlaylist
        let tracks = playlist?.orderedItems.compactMap { $0.track.track } ?? []

        homeContent(playlist: playlist, tracks: tracks)
        .bottomChromeInset()
        .background(scheme.appSurface.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog(
            selectedTrackForActions?.title ?? "歌曲操作",
            isPresented: Binding(
                get: { selectedTrackForActions != nil },
                set: { if !$0 { selectedTrackForActions = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let track = selectedTrackForActions {
                Button("立即播放", systemImage: "play.fill") {
                    selectedTrackForActions = nil
                    Task { await playbackService.replaceQueue([track]) }
                }
                .disabled(!(selectedTrackForActions?.source.isEnabled ?? false))
                Button("下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward") {
                    selectedTrackForActions = nil
                    Task {
                        await playbackService.playNext(track)
                        toastCenter.show("已设为下一首播放")
                    }
                }
                .disabled(!(selectedTrackForActions?.source.isEnabled ?? false))
                Button("加入待播放", systemImage: "text.badge.plus") {
                    selectedTrackForActions = nil
                    Task {
                        let added = await playbackService.enqueue(track)
                        toastCenter.show(added ? "已加入待播放" : "歌曲已在待播放中")
                    }
                }
                .disabled(!(selectedTrackForActions?.source.isEnabled ?? false))
                Button("移出歌单", systemImage: "trash", role: .destructive) {
                    selectedTrackForActions = nil
                    removeTrack(track)
                }
                Button("取消", role: .cancel) { selectedTrackForActions = nil }
            }
        }
        .alert("操作失败", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("好", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "未知错误")
        }
        .task {
            do {
                _ = try LibraryStore(context: modelContext).ensurePersonalPlaylist()
            } catch {
                actionError = error.localizedDescription
            }
        }
        .onChange(of: playbackService.queue.current?.musicID) { _, _ in
            scrubberDragValue = nil
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(showsSpotlight ? "sonar" : "我的收藏")
                .font(.system(size: showsSpotlight ? 23 : 30, weight: .bold, design: .rounded))
            Spacer()
            Button(action: onOpenSearch) {
                Image(systemName: "magnifyingglass").font(.system(size: 20)).frame(width: 44, height: 44)
            }
            .buttonStyle(.circleIcon(diameter: 38))
            .accessibilityLabel("搜索")
            .accessibilityIdentifier("home-search-button")
        }
        .foregroundStyle(showsSpotlight ? .white : scheme.onSurface)
        .padding(.horizontal, 22)
        .padding(.top, showsSpotlight ? safeAreaInsets.top + 4 : 14)
    }

    private func homeContent(playlist: Playlist?, tracks: [Track]) -> some View {
        let featured = playbackService.queue.current ?? tracks.first(where: { $0.source.isEnabled })
        if showsSpotlight {
            return AnyView(
                lowfreqHomeStage(playlist: playlist, tracks: tracks, featured: featured)
            )
        }
        let displayed = tracks
        return AnyView(
            ScrollView {
                LazyVStack(spacing: 0) {
                    header.padding(.bottom, 20)
                    playlistHeader(playlist: playlist, tracks: tracks)
                    if !displayed.isEmpty {
                        ForEach(Array(displayed.enumerated()), id: \.element.musicID) { index, track in
                            SongRow(
                                track: track, leading: .cover, trailing: .more,
                                showAlbum: false, showDivider: false,
                                isCurrent: playbackService.queue.current?.musicID == track.musicID,
                                isPlaying: playbackService.state == .playing,
                                onPlay: { Task { await playbackService.replaceQueue(tracks, startingAt: index, activePlaylistID: playlist?.id) } },
                                onAction: { selectedTrackForActions = track }
                            )
                            .contextMenu {
                                Button("立即播放", systemImage: "play.fill") { Task { await playbackService.replaceQueue(tracks, startingAt: index, activePlaylistID: playlist?.id) } }
                                .disabled(!track.source.isEnabled)
                                Button("下一首播放", systemImage: "text.line.first.and.arrowtriangle.forward") {
                                    Task { await playbackService.playNext(track); toastCenter.show("已设为下一首播放") }
                                }
                                .disabled(!track.source.isEnabled)
                                Button("加入待播放", systemImage: "text.badge.plus") {
                                    Task { let added = await playbackService.enqueue(track); toastCenter.show(added ? "已加入待播放" : "歌曲已在待播放中") }
                                }
                                .disabled(!track.source.isEnabled)
                                Button("移出歌单", systemImage: "trash", role: .destructive) { removeTrack(track, from: playlist) }
                            }
                        }
                    } else {
                        VStack(spacing: 12) {
                            Text("从一首喜欢的歌开始").font(.system(size: 19, weight: .semibold))
                            Text("搜索歌曲，将它们留在你的收藏里")
                                .font(.system(size: 13)).foregroundStyle(scheme.onSurfaceVariant)
                            Button("搜索音乐", action: onOpenSearch)
                                .buttonStyle(.borderedProminent).padding(.top, 8)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 48)
                    }
                    Color.clear.frame(height: 20)
                }
            }
            .scrollIndicators(.hidden)
            .refreshable { await refreshTrackDetails(tracks, limit: 50, force: true) }
        )
    }

    @ViewBuilder
    private func lowfreqHomeStage(playlist: Playlist?, tracks: [Track], featured: Track?) -> some View {
        let upNext = lowfreqUpNextTracks(tracks: tracks, current: featured)
        let isPlaying = playbackService.state == .playing
        let accent = scheme.primary
        let ink = scheme.onSurface
        let mute = scheme.onSurfaceVariant
        let canSeek = playbackService.queue.current != nil
            && playbackService.duration.isFinite
            && playbackService.duration > 0
        let displayedElapsed = scrubberDragValue ?? playbackService.elapsed
        let remaining = max(0, playbackService.duration - displayedElapsed)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("SONAR")
                            .font(.system(size: 17, weight: .bold))
                            .tracking(-0.3)
                            .foregroundStyle(ink)
                        Text("DEEP WATER · \(playbackService.preferredQuality.shortBadge)")
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .tracking(0.5)
                            .foregroundStyle(mute)
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 3) {
                        Text(playlist?.name ?? PersonalPlaylistDefaults.name)
                            .font(.system(size: 13.5, weight: .semibold))
                            .tracking(-0.1)
                            .foregroundStyle(ink)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Text(isPlaying ? "On air" : "Standby")
                                .foregroundStyle(accent)
                            Text("· \(tracks.count)")
                                .foregroundStyle(mute)
                        }
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .tracking(0.4)
                    }

                    Button(action: onOpenSearch) {
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12.5, weight: .medium))
                            Text("SEARCH")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .tracking(0.6)
                        }
                        .foregroundStyle(ink.opacity(0.88))
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("搜索音乐")
                    .accessibilityIdentifier("home-search-button")
                }
                .padding(.top, 8)
                .padding(.bottom, 18)

                // 2. 正方形封套舞台（与页面同宽网格，无外层盒子）
                GeometryReader { proxy in
                    let side = proxy.size.width
                    Button {
                        handleFeaturedTap(playlist: playlist, tracks: tracks, featured: featured)
                    } label: {
                        ZStack {
                            if let featured {
                                PlayerArtwork(
                                    track: featured,
                                    size: side,
                                    cornerRadius: 6,
                                    animatesChanges: true,
                                    showsOutline: false
                                )
                            } else {
                                lowfreqPlaceholderSleeve(accent: accent)
                            }
                        }
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(ink.opacity(0.08), lineWidth: 0.75)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(featured == nil ? "搜索音乐" : "打开播放页")
                    .accessibilityIdentifier("home-open-player")
                }
                .aspectRatio(1, contentMode: .fit)

                // 3. Now Playing: 左 3 行信息 + 右圆形描边控制钮
                HStack(alignment: .bottom, spacing: 12) {
                    Button {
                        handleFeaturedTap(playlist: playlist, tracks: tracks, featured: featured)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(featured?.title ?? "暂无播放")
                                .font(.system(size: 24, weight: .semibold))
                                .tracking(-0.7)
                                .foregroundStyle(ink)
                                .lineLimit(1)
                                .id("home-title-\(featured?.musicID ?? "empty")")
                                .transition(.sonarTextSwap(reduceMotion: reduceMotion))
                            Text(featured?.artist.isEmpty == false ? featured!.artist : "搜索或选择歌曲开始聆听")
                                .font(.system(size: 15, weight: .regular))
                                .foregroundStyle(ink.opacity(0.86))
                                .lineLimit(1)
                                .id("home-artist-\(featured?.musicID ?? "empty")")
                                .transition(.sonarTextSwap(reduceMotion: reduceMotion))
                            Text(lowfreqMetaText(for: featured))
                                .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                                .tracking(0.4)
                                .foregroundStyle(mute)
                                .lineLimit(1)
                                .padding(.top, 2)
                                .id("home-meta-\(featured?.musicID ?? "empty")")
                                .transition(.sonarTextSwap(reduceMotion: reduceMotion))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(
                            AppMotion.smoothOut(duration: AppMotion.textSwap, reduceMotion: reduceMotion),
                            value: featured?.musicID
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(featured == nil ? "搜索音乐" : "打开播放页，\(featured!.title)")

                    HStack(spacing: 2) {
                        lowfreqCircleButton(systemName: "backward.end.fill", label: "上一首", ink: ink) {
                            Task { await playbackService.previous() }
                        }
                        lowfreqCircleButton(
                            systemName: isPlaying ? "pause.fill" : "play.fill",
                            label: isPlaying ? "暂停" : "播放",
                            ink: isPlaying ? scheme.onPrimary : ink,
                            fill: isPlaying ? accent : nil
                        ) {
                            Task {
                                if playbackService.queue.current != nil {
                                    await playbackService.togglePlayback()
                                } else if let firstIdx = tracks.firstIndex(where: { $0.source.isEnabled }) {
                                    await playbackService.replaceQueue(tracks, startingAt: firstIdx, activePlaylistID: playlist?.id)
                                } else {
                                    onOpenSearch()
                                }
                            }
                        }
                        lowfreqCircleButton(systemName: "forward.end.fill", label: "下一首", ink: ink) {
                            Task { await playbackService.next() }
                        }
                    }
                }
                .padding(.top, 20)

                // 4. Scrubber: 2pt 细轨（可拖拽 Seek） + 时间码 + 9 柱节拍表
                VStack(spacing: 4) {
                    LowfreqHomeScrubber(
                        value: displayedElapsed,
                        duration: playbackService.duration,
                        ink: ink,
                        accent: accent,
                        isEnabled: canSeek,
                        onEditing: { scrubberDragValue = $0 },
                        onCommit: { target in
                            scrubberDragValue = nil
                            Task { await playbackService.seek(to: target) }
                        }
                    )
                    .frame(height: 22)

                    HStack {
                        Text(lowfreqFormatTime(displayedElapsed))
                        Spacer()
                        HStack(spacing: 8) {
                            LowfreqHomeMeter(isPlaying: isPlaying, accent: accent)
                            Text(playbackService.preferredQuality.shortBadge)
                        }
                        Spacer()
                        Text("-" + lowfreqFormatTime(remaining))
                    }
                    .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(mute)
                }
                .padding(.top, 10)

                // 5. Up Next 内嵌 3 行队列（细分割线衔接）
                VStack(alignment: .leading, spacing: 10) {
                    Rectangle()
                        .fill(ink.opacity(0.10))
                        .frame(height: 1)

                    Button(action: onShowCollection) {
                        HStack {
                            Text("Up next")
                            Spacer()
                            Text("\(tracks.count) tracks in library")
                        }
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .tracking(0.4)
                        .foregroundStyle(mute)
                    }
                    .buttonStyle(.plain)

                    if upNext.isEmpty {
                        Button(action: onOpenSearch) {
                            HStack {
                                Text("搜索歌曲以填充待播队列")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(mute)
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 12))
                                    .foregroundStyle(accent)
                            }
                            .frame(height: 44)
                        }
                        .buttonStyle(.plain)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(upNext.prefix(3).enumerated()), id: \.offset) { position, item in
                                Button {
                                    if playbackService.queue.shuffleEnabled, playbackService.queue.current != nil {
                                        Task { await playbackService.selectQueueItem(at: position + 1) }
                                    } else if let idx = tracks.firstIndex(where: { $0.musicID == item.musicID }) {
                                        Task { await playbackService.replaceQueue(tracks, startingAt: idx, activePlaylistID: playlist?.id) }
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        PlayerArtwork(track: item, size: 32, cornerRadius: 3)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.system(size: 13.5, weight: .medium))
                                                .foregroundStyle(ink)
                                                .lineLimit(1)
                                            Text(item.artist.isEmpty ? "未知歌手" : item.artist)
                                                .font(.system(size: 12))
                                                .foregroundStyle(mute)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 8)
                                        Text(item.source == .local ? "LOCAL" : "PLAY")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(mute)
                                    }
                                    .frame(height: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.top, 20)

                Color.clear.frame(height: 24)
            }
            .padding(.horizontal, 20)
        }
        .background(scheme.surfaceContainer.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .refreshable { await refreshTrackDetails(tracks, limit: 50, force: true) }
    }

    private func handleFeaturedTap(playlist: Playlist?, tracks: [Track], featured: Track?) {
        guard let featured else {
            onOpenSearch()
            return
        }
        if playbackService.queue.current?.musicID == featured.musicID {
            onOpenPlayer()
            return
        }
        if playbackService.queue.current == nil {
            Task {
                if let idx = tracks.firstIndex(where: { $0.musicID == featured.musicID }) {
                    await playbackService.replaceQueue(tracks, startingAt: idx, activePlaylistID: playlist?.id)
                } else {
                    await playbackService.replaceQueue([featured], activePlaylistID: playlist?.id)
                }
            }
            onOpenPlayer()
        } else {
            onOpenPlayer()
        }
    }

    private func lowfreqCircleButton(
        systemName: String,
        label: String,
        ink: Color,
        fill: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            AppHaptics.light()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ink)
                .offset(x: systemName == "play.fill" ? 1 : 0)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .frame(width: 38, height: 38)
                .background {
                    if let fill {
                        Circle().fill(fill)
                    } else {
                        Circle().strokeBorder(ink.opacity(0.18), lineWidth: 1)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.bounce(scale: 0.95, opacity: 0.88, haptic: false))
        .accessibilityLabel(label)
    }

    private func lowfreqPlaceholderSleeve(accent: Color) -> some View {
        ZStack {
            VStack(spacing: 0) {
                Color(hex: "#EDE3D1")
                    .overlay(alignment: .bottom) {
                        Circle()
                            .fill(accent)
                            .frame(width: 148, height: 148)
                            .offset(y: 44)
                    }
                    .clipped()
                Color(hex: "#1F3A2E")
                    .overlay {
                        VStack(spacing: 6) {
                            ForEach(0..<6, id: \.self) { i in
                                Capsule()
                                    .fill(accent.opacity(0.75 - Double(i) * 0.1))
                                    .frame(width: CGFloat(120 - i * 14), height: 3)
                            }
                        }
                        .padding(.top, 10)
                    }
            }
            VStack {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sonar")
                            .font(.system(size: 15, weight: .bold))
                        Text("Deep Water Edition")
                            .font(.system(size: 14, weight: .regular))
                    }
                    Spacer()
                    Text("SN-01")
                        .font(.system(size: 11, design: .monospaced))
                }
                .foregroundStyle(Color(hex: "#1F3A2E") ?? .black)
                .padding(16)
                Spacer()
            }
        }
    }

    private func lowfreqUpNextTracks(tracks: [Track], current: Track?) -> [Track] {
        let queue = playbackService.queue
        if queue.shuffleEnabled, queue.current != nil {
            return queue.upcoming(limit: min(3, queue.shufflePreviewCount))
        }
        guard !tracks.isEmpty else { return [] }
        guard let current, let idx = tracks.firstIndex(where: { $0.musicID == current.musicID }) else {
            return Array(tracks.prefix(3))
        }
        let tail = tracks.dropFirst(idx + 1)
        let head = tracks.prefix(idx)
        return Array((Array(tail) + Array(head)).prefix(3))
    }

    private func lowfreqMetaText(for track: Track?) -> String {
        guard let track else { return "从一首喜欢的歌开始" }
        let album = track.album.isEmpty ? "Single" : track.album
        let source = track.source == .local ? "Local" : "Online"
        return "\(album) · \(source)"
    }

    private func lowfreqFormatTime(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0 else { return "0:00" }
        return String(format: "%d:%02d", Int(value) / 60, Int(value) % 60)
    }

    private func playlistHeader(playlist: Playlist?, tracks: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(showsSpotlight ? "收藏歌曲" : "全部歌曲")
                    .font(.system(size: 20, weight: .bold)).foregroundStyle(scheme.onSurface)
                Spacer()
                Text("\(tracks.count) 首歌曲")
                    .font(.system(size: 11)).foregroundStyle(scheme.onSurfaceVariant)
                    .accessibilityIdentifier("home-playlist-count")
            }
            HStack(spacing: 10) {
                playlistActionButton(
                    title: "播放全部", systemImage: "play.fill",
                    foreground: scheme.onPrimary, background: scheme.primary,
                    identifier: "home-play-all-button", isDisabled: !tracks.contains(where: { $0.source.isEnabled })
                ) {
                    playAll(playlist: playlist, tracks: tracks)
                }
                playlistActionButton(
                    title: "随机播放", systemImage: "shuffle",
                    foreground: scheme.onSurface, background: scheme.surfaceContainerHigh,
                    identifier: "home-shuffle-button", isDisabled: !tracks.contains(where: { $0.source.isEnabled })
                ) {
                    shuffleAll(playlist: playlist, tracks: tracks)
                }
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 10)
    }

    private func playlistActionButton(
        title: String, systemImage: String, foreground: Color, background: Color,
        identifier: String, isDisabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(foreground)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bounce)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1)
        .accessibilityIdentifier(identifier)
    }

    private func playAll(playlist: Playlist?, tracks: [Track]) {
        guard let playlist, !tracks.isEmpty else { return }
        Task {
            playbackService.setPlaybackMode(.sequence)
            await playbackService.replaceQueue(tracks, activePlaylistID: playlist.id)
            toastCenter.show("已开始播放 \(tracks.count) 首歌曲")
        }
    }

    private func shuffleAll(playlist: Playlist?, tracks: [Track]) {
        guard let playlist, !tracks.isEmpty else { return }
        Task {
            _ = await playbackService.shuffleAndPlay(tracks, activePlaylistID: playlist.id)
            toastCenter.show(tracks.count == 1 ? "已开始播放" : "已随机播放 \(tracks.count) 首歌曲")
        }
    }

    private func removeTrack(_ track: Track, from selectedPlaylist: Playlist? = nil) {
        guard let playlist = selectedPlaylist ?? personalPlaylist,
              let index = playlist.orderedItems.firstIndex(where: { $0.track.musicId == track.musicID }) else { return }
        do {
            try LibraryStore(context: modelContext).removeItem(at: index, from: playlist)
            playbackService.onTrackRemovedFromPlaylist(track, playlistID: playlist.id)
            toastCenter.show("已从歌单移出")
            AppHaptics.medium()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func refreshTrackDetails(_ candidates: [Track], limit: Int = 20, force: Bool = false) async {
        guard let trackDetailRefreshCoordinator else { return }
        let selected = candidates.filter { $0.source.isEnabled && (force || $0.highestKnownQuality == .standard) }
        guard !selected.isEmpty else { return }
        let store = LibraryStore(context: modelContext)

        for track in selected.prefix(limit) {
            if Task.isCancelled { return }
            do {
                let outcome = try await trackDetailRefreshCoordinator.refresh(track, store: store, force: force)
                if case let .refreshed(refreshed) = outcome {
                    try Task.checkCancellation()
                    playbackService.updateTrackMetadata(refreshed)
                }
            } catch is CancellationError {
                return
            } catch {
                // Existing metadata remains usable and the coordinator persists retry backoff.
            }
            do {
                try await Task.sleep(for: .milliseconds(80))
            } catch {
                return
            }
        }
    }
}

struct HomeSearchOverlay: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(PlaybackService.self) private var playbackService
    @Environment(ToastCenter.self) private var toastCenter
    @Environment(\.m3Scheme) private var scheme
    @Environment(\.sonarReduceMotion) private var reduceMotion

    @Bindable var model: SearchViewModel
    let focusOnAppear: Bool
    let onClose: () -> Void
    let onOpenArtist: (ArtistSummary) -> Void
    let onOpenAlbum: (AlbumSummary) -> Void
    let onOpenPlaylist: (PlaylistSummary) -> Void
    @State private var selectedTrackForActions: Track?
    @State private var searchFieldFocused = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Button(action: closeSearch) {
                    Color.black.opacity(0.38)
                        .ignoresSafeArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭搜索")
                .accessibilityIdentifier("search-backdrop")
                .accessibilitySortPriority(-1)

                VStack(spacing: 10) {
                    searchBar
                    if !trimmedQuery.isEmpty {
                        VStack(spacing: 0) {
                            if SearchScope.availableCases.count > 1 {
                                searchScopePicker.padding(.horizontal, 12).padding(.vertical, 6)
                                Divider().overlay(scheme.outlineVariant)
                            }
                            searchContent
                        }
                        .frame(maxHeight: min(max(proxy.size.height - 84, 0), 600))
                        .background(scheme.surfaceContainer, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(scheme.onSurface.opacity(0.08), lineWidth: 1)
                                .allowsHitTesting(false)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: .black.opacity(0.42), radius: 24, y: 10)
                        .foregroundStyle(scheme.onSurface)
                        .transition(.opacity)
                    } else {
                        searchLanding
                            .frame(maxHeight: min(max(proxy.size.height - 84, 0), 520))
                            .background(scheme.surfaceContainer, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(scheme.onSurface.opacity(0.08), lineWidth: 1)
                                    .allowsHitTesting(false)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .shadow(color: .black.opacity(0.42), radius: 24, y: 10)
                            .foregroundStyle(scheme.onSurface)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: 640)
                .padding(.horizontal, NCMDesignTokens.Layout.horizontalPadding)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
        }
        .animation(AppMotion.emphasized(duration: AppMotion.short, reduceMotion: reduceMotion), value: trimmedQuery.isEmpty)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, closeSearch)
        .onKeyPress(.escape) {
            closeSearch()
            return .handled
        }
        .onAppear {
            SearchStorageMigration.clearLegacyHistory()
            searchFieldFocused = focusOnAppear
        }
        .onDisappear {
            searchFieldFocused = false
            model.cancelLiveSearch()
        }
        .songActionsSheet(
            track: $selectedTrackForActions,
            onCollect: { value in
                selectedTrackForActions = nil
                PersonalPlaylistCollectionFeedback.collect(
                    value,
                    context: modelContext,
                    toastCenter: toastCenter,
                    playbackService: playbackService
                )
            }
        ) { value in
            SongActionBuilder.standard(
                track: value,
                playback: playbackService,
                toast: toastCenter
            ) {
                selectedTrackForActions = nil
                PersonalPlaylistCollectionFeedback.collect(
                    value,
                    context: modelContext,
                    toastCenter: toastCenter,
                    playbackService: playbackService
                )
            }
        }
    }

    private var searchLanding: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !model.history.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("搜索历史")
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Button("清空") {
                                model.clearHistory()
                            }
                            .font(.system(size: 12))
                            .foregroundStyle(scheme.onSurfaceVariant)
                            .accessibilityIdentifier("search-history-clear")
                        }
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(model.history, id: \.self) { keyword in
                                    Button {
                                        runSearch(keyword)
                                    } label: {
                                        Text(keyword)
                                            .font(.system(size: 13))
                                            .foregroundStyle(scheme.onSurface)
                                            .padding(.horizontal, 12)
                                            .frame(height: 32)
                                            .background(scheme.surfaceContainer, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("热门搜索")
                        .font(.system(size: 14, weight: .semibold))
                    if model.isLoadingHotSearches, model.hotSearches.isEmpty {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 80)
                    } else {
                        ForEach(Array(model.hotSearches.prefix(10).enumerated()), id: \.offset) { index, keyword in
                            Button {
                                runSearch(keyword)
                            } label: {
                                HStack(spacing: 10) {
                                    Text("\(index + 1)")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(index < 3 ? scheme.primary : scheme.onSurfaceVariant)
                                        .frame(width: 18, alignment: .leading)
                                    Text(keyword)
                                        .font(.system(size: 15))
                                        .foregroundStyle(scheme.onSurface)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .frame(height: 40)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
        .scrollIndicators(.hidden)
        .task { await model.loadHotSearchesIfNeeded() }
    }

    private func runSearch(_ keyword: String) {
        let value = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        model.query = value
        searchFieldFocused = false
        Task { await model.search() }
    }

    private var searchBar: some View {
        HStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                SearchTextField(
                    text: $model.query,
                    isFocused: $searchFieldFocused,
                    placeholder: "搜索歌曲或歌手",
                    textColor: UIColor(scheme.onSurface),
                    onSubmit: submitSearch,
                    onCommitText: { _ in model.liveSearch() }
                )
                .frame(height: 22)
                if !model.query.isEmpty {
                    Button(action: clearSearch) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 17))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空")
                    .accessibilityIdentifier("search-clear-button")
                }
            }
            .foregroundStyle(scheme.onSurfaceVariant)
            .padding(.leading, 16)
            .padding(.trailing, model.query.isEmpty ? 12 : 0)
            .frame(minHeight: 52)

            Button(action: closeSearch) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle(scheme.onSurfaceVariant)
            .buttonStyle(.plain)
            .accessibilityLabel("取消搜索")
            .accessibilityIdentifier("search-cancel-button")
        }
        .padding(.trailing, 4)
        .background(scheme.appSurface, in: Capsule())
        .overlay(Capsule().strokeBorder(scheme.outlineVariant, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.16), radius: 16, y: 4)
    }

    @ViewBuilder
    private var searchContent: some View {
        if model.hasSearched {
            searchResultsContent
        } else {
            ProgressView("正在搜索…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var searchScopePicker: some View {
        HStack(spacing: 0) {
            ForEach(SearchScope.availableCases) { scope in
                Button {
                    searchFieldFocused = false
                    model.selectedScope = scope
                    Task { await model.loadScopeIfNeeded(scope) }
                } label: {
                    Text(scope.rawValue)
                        .font(.system(size: 14, weight: model.selectedScope == scope ? .semibold : .regular))
                        .foregroundStyle(scheme.onSurface)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if model.selectedScope == scope {
                                Capsule().fill(scheme.appSurface)
                                    .padding(.vertical, 5)
                                    .padding(.horizontal, 3)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.selectedScope == scope ? .isSelected : [])
                .accessibilityIdentifier("search-scope-\(scope.id)")
            }
        }
        .background(scheme.appInputFill, in: Capsule())
    }

    private var searchResultsContent: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                switch model.selectedScope {
                case .songs:
                    songsResultSection
                case .artists:
                    artistsResultSection
                case .albums:
                    albumsResultSection
                case .playlists:
                    playlistsResultSection
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private var songsResultSection: some View {
        VStack(spacing: 0) {
            if model.isLoading || !model.hasLoadedSongs {
                SkeletonSongList(rows: 6)
                    .accessibilityIdentifier("search-song-loading")
            } else if let errorMessage = model.songSearchErrorMessage ?? model.errorMessage {
                VStack {
                    ContentUnavailableView("搜索不可用", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                    Button(model.isRetryingFailedSource ? "正在重试…" : "重试搜索") {
                        Task { await model.retryFailedSource() }
                    }
                    .disabled(model.isRetryingFailedSource)
                    .accessibilityIdentifier("search-song-retry")
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else if model.results.isEmpty {
                ContentUnavailableView("未找到歌曲", systemImage: "music.note.list")
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                ForEach(Array(model.results.enumerated()), id: \.element.musicID) { index, track in
                    SongRow(
                        track: track,
                        trailing: .more,
                        showDivider: index < model.results.count - 1,
                        isCurrent: playbackService.queue.current?.musicID == track.musicID,
                        isPlaying: playbackService.state == .playing,
                        onPlay: {
                            searchFieldFocused = false
                            Task { await playbackService.replaceQueue([track]) }
                        },
                        onAction: {
                            searchFieldFocused = false
                            selectedTrackForActions = track
                        }
                    )
                }
                ForEach(model.songSourceWarnings, id: \.self) { source in
                    HStack(spacing: 8) {
                        Text("\(source.displayName)暂不可用，已显示其他音源结果")
                            .font(.caption)
                            .foregroundStyle(scheme.onSurfaceVariant)
                        Spacer(minLength: 0)
                        Button("重试") { Task { await model.retryFailedSource(source) } }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(scheme.primary)
                            .disabled(model.isRetryingFailedSource)
                            .accessibilityLabel("重试\(source.displayName)搜索")
                    }
                    .padding(16)
                }
            }
        }
    }

    private var artistsResultSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.isLoadingArtists || !model.hasLoadedArtists {
                SkeletonSongList(rows: 4)
                    .accessibilityIdentifier("search-artist-loading")
            } else if model.artistResults.isEmpty && !model.failedArtistSources.isEmpty {
                ContentUnavailableView(
                    "歌手搜索暂不可用",
                    systemImage: "exclamationmark.triangle",
                    description: Text("请检查网络后重试")
                )
                .frame(maxWidth: .infinity, minHeight: 200)
            } else if model.artistResults.isEmpty {
                ContentUnavailableView("未找到歌手", systemImage: "person.crop.circle")
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                ForEach(model.visibleArtistResults, id: \.stableID) { artist in
                    Button {
                        searchFieldFocused = false
                        onOpenArtist(artist)
                    } label: {
                        HStack(spacing: 14) {
                            RemotePlaylistArtwork(urlString: artist.imageURL)
                                .frame(width: 56, height: 56)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                                .shadow(color: .black.opacity(0.18), radius: 5, y: 2)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(artist.name)
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(scheme.onSurface)
                                        .lineLimit(1)

                                    Text("歌手")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(scheme.primary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(scheme.primary.opacity(0.12), in: Capsule())
                                }

                                Text(artistMetadata(artist))
                                    .font(.caption)
                                    .foregroundStyle(scheme.onSurfaceVariant)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(scheme.outline)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 68)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.cellHighlight)
                    .accessibilityIdentifier("search-artist-\(artist.stableID)")
                }

                ForEach(model.artistSourceWarnings, id: \.self) { source in
                    artistWarning(source: source, isExpansion: false)
                }

                if model.isArtistResultsExpanded {
                    ForEach(model.artistExpansionWarnings, id: \.self) { source in
                        artistWarning(source: source, isExpansion: true)
                    }
                }

                artistExpansionFooter
            }
        }
    }

    private var albumsResultSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.isLoadingAlbums || !model.hasLoadedAlbums {
                SkeletonSongList(rows: 4)
                    .accessibilityIdentifier("search-album-loading")
            } else if let errorMessage = model.albumErrorMessage, model.albumResults.isEmpty {
                ContentUnavailableView(
                    "专辑搜索暂不可用",
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorMessage)
                )
                .frame(maxWidth: .infinity, minHeight: 200)
            } else if model.albumResults.isEmpty {
                ContentUnavailableView("未找到专辑", systemImage: "rectangle.stack")
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                ForEach(model.albumResults, id: \.stableID) { album in
                    Button {
                        searchFieldFocused = false
                        onOpenAlbum(album)
                    } label: {
                        HStack(spacing: 14) {
                            RemotePlaylistArtwork(urlString: album.imageURL)
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(album.name)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(scheme.onSurface)
                                    .lineLimit(2)
                                Text(albumMetadata(album))
                                    .font(.caption)
                                    .foregroundStyle(scheme.onSurfaceVariant)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(scheme.outline)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 76)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.cellHighlight)
                    .accessibilityIdentifier("search-album-\(album.stableID)")
                }
            }
        }
    }

    private func albumMetadata(_ album: AlbumSummary) -> String {
        var parts: [String] = []
        if !album.artist.isEmpty { parts.append(album.artist) }
        if let count = album.trackCount, count > 0 { parts.append("\(count) 首") }
        if let date = album.releaseDate { parts.append(date) }
        return parts.isEmpty ? "专辑" : parts.joined(separator: " · ")
    }

    private var playlistsResultSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.isLoadingPlaylists || !model.hasLoadedPlaylists {
                ProgressView("正在搜索歌单…")
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .accessibilityIdentifier("search-playlist-loading")
            } else if let errorMessage = model.playlistErrorMessage {
                VStack(spacing: 12) {
                    ContentUnavailableView(
                        "歌单搜索暂不可用",
                        systemImage: "exclamationmark.triangle",
                        description: Text(errorMessage)
                    )
                    Button {
                        Task { await model.retryPlaylistSearch() }
                    } label: {
                        Label("重试", systemImage: "arrow.clockwise")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .tint(scheme.primary)
                    .accessibilityLabel("重试QQ 音乐歌单搜索")
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else if model.playlistResults.isEmpty {
                ContentUnavailableView("未找到歌单", systemImage: "music.note.list")
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                ForEach(model.playlistResults, id: \.key) { playlist in
                    Button {
                        searchFieldFocused = false
                        onOpenPlaylist(playlist)
                    } label: {
                        HStack(spacing: 14) {
                            RemotePlaylistArtwork(urlString: playlist.img)
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(playlist.name)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(scheme.onSurface)
                                    .lineLimit(2)
                                Text(playlist.author.isEmpty ? "QQ 音乐歌单" : playlist.author)
                                    .font(.caption)
                                    .foregroundStyle(scheme.onSurfaceVariant)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(scheme.outline)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 76)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.cellHighlight)
                    .accessibilityIdentifier("search-playlist-\(playlist.key)")
                }
            }
        }
    }

    @ViewBuilder
    private var artistExpansionFooter: some View {
        if !model.isArtistResultsExpanded, model.canExpandArtistResults {
            Button {
                Task { await model.expandArtistResults() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                    Text(artistExpansionTitle)
                        .font(.system(size: 14, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(scheme.primary)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("展开后才会继续请求剩余歌手")
            .accessibilityIdentifier("search-artist-expand")
        } else if model.isArtistResultsExpanded {
            if model.isLoadingMoreArtists {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在加载更多歌手…")
                        .font(.caption)
                    Spacer()
                }
                .foregroundStyle(scheme.onSurfaceVariant)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .accessibilityIdentifier("search-artist-loading-more")
            } else if model.canExpandArtistResults, model.artistExpansionWarnings.isEmpty {
                Button {
                    Task { await model.loadMoreArtists() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 14, weight: .semibold))
                        Text("继续加载剩余 \(model.artistRemainingCount) 位歌手")
                            .font(.system(size: 14, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(scheme.primary)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search-artist-load-more")
            }

            Button {
                model.collapseArtistResults()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                    Text("收起歌手列表")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(scheme.onSurfaceVariant)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search-artist-collapse")
        }
    }

    private var artistExpansionTitle: String {
        let remaining = model.artistRemainingCount
        return remaining > 0 ? "查看剩余 \(remaining) 位歌手" : "查看更多歌手"
    }

    private func artistWarning(source: MusicSource, isExpansion: Bool) -> some View {
        let isRetrying = isExpansion
            ? model.retryingArtistExpansionSources.contains(source)
            : model.retryingArtistSources.contains(source)
        return HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(scheme.primary)
            Text(isExpansion ? "\(source.displayName) 更多歌手加载暂不可用" : "\(source.displayName)歌手搜索暂不可用")
                .font(.caption)
                .foregroundStyle(scheme.onSurfaceVariant)
                .lineLimit(2)
            Spacer()
            Button {
                Task {
                    if isExpansion {
                        await model.retryArtistExpansion(source)
                    } else {
                        await model.retryArtistSource(source)
                    }
                }
            } label: {
                if isRetrying {
                    ProgressView().controlSize(.small).frame(width: 44, height: 44)
                } else {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                }
            }
            .buttonStyle(.plain)
            .disabled(isRetrying)
            .accessibilityLabel(isExpansion ? "重试加载更多\(source.displayName)歌手" : "重试\(source.displayName)歌手搜索")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 48)
        .accessibilityIdentifier(
            isExpansion ? "search-artist-load-more-retry-\(source.rawValue)" : "search-artist-retry-\(source.rawValue)"
        )
    }

    private func artistMetadata(_ artist: ArtistSummary) -> String {
        var values: [String] = []
        if let count = artist.songCount, count > 0 { values.append("\(count) 首歌曲") }
        if let count = artist.albumCount, count > 0 { values.append("\(count) 张专辑") }
        return values.joined(separator: " · ")
    }

    private var trimmedQuery: String {
        model.query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func clearSearch() {
        model.cancelLiveSearch()
        model.query = ""
        model.selectedScope = .songs
        model.queryChanged()
        searchFieldFocused = true
    }

    private func closeSearch() {
        searchFieldFocused = false
        onClose()
    }

    private func submitSearch() {
        model.cancelLiveSearch()
        guard !trimmedQuery.isEmpty else { return }
        searchFieldFocused = false
        Task { await model.search() }
    }

}

struct RemotePlaylistArtwork: View {
    @Environment(\.m3Scheme) private var scheme
    let urlString: String?

    private var url: URL? {
        guard let urlString, !urlString.isEmpty else { return nil }
        if urlString.hasPrefix("//") { return URL(string: "https:\(urlString)") }
        guard var components = URLComponents(string: urlString) else { return nil }
        if components.scheme?.lowercased() == "http" { components.scheme = "https" }
        return components.url
    }

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case let .success(image): image.resizable().scaledToFill()
            case .failure: placeholder(systemImage: "exclamationmark.triangle")
            case .empty: placeholder(systemImage: "music.note")
            @unknown default: placeholder(systemImage: "music.note")
            }
        }
        .clipped()
    }

    private func placeholder(systemImage: String) -> some View {
        ZStack {
            scheme.surfaceContainerHigh
            Image(systemName: systemImage)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(scheme.onSurfaceVariant)
        }
    }
}

struct RemotePlaylistDetailView: View {
    let playlist: PlaylistSummary
    private let runtime: SourceRuntime

    @Environment(PlaybackService.self) private var playbackService
    @Environment(\.m3Scheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var model: HomeFreshFeedViewModel

    init(playlist: PlaylistSummary, runtime: SourceRuntime) {
        self.playlist = playlist
        self.runtime = runtime
        _model = State(initialValue: HomeFreshFeedViewModel(runtime: runtime))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
                Spacer()
                Text("QQ 音乐歌单")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .foregroundStyle(scheme.onSurface)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) {
                        RemotePlaylistArtwork(urlString: playlist.img)
                            .frame(width: 88, height: 88)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(playlist.name)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(scheme.onSurface)
                                .lineLimit(3)
                            Text(playlist.author.isEmpty ? "QQ 音乐" : playlist.author)
                                .font(.subheadline)
                                .foregroundStyle(scheme.onSurfaceVariant)
                                .lineLimit(1)
                            if let total = playlist.total, total > 0 {
                                Text("\(total) 首歌曲")
                                    .font(.caption)
                                    .foregroundStyle(scheme.onSurfaceVariant)
                            }
                        }
                    }
                    .padding(16)

                    if model.isLoading && model.tracks.isEmpty {
                        ProgressView("正在加载歌单…")
                            .frame(maxWidth: .infinity, minHeight: 120)
                    } else if let errorMessage = model.errorMessage, model.tracks.isEmpty {
                        ContentUnavailableView("歌单暂不可用", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                    } else if !model.tracks.isEmpty {
                        Button {
                            Task { await playbackService.replaceQueue(model.tracks) }
                        } label: {
                            Label("播放全部", systemImage: "play.fill")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)

                        ForEach(Array(model.tracks.enumerated()), id: \.element.musicID) { index, track in
                            SongRow(
                                track: track,
                                trailing: .more,
                                showDivider: index < model.tracks.count - 1,
                                isCurrent: playbackService.queue.current?.musicID == track.musicID,
                                isPlaying: playbackService.state == .playing,
                                onPlay: { Task { await playbackService.replaceQueue(model.tracks, startingAt: index) } },
                                onAction: {}
                            )
                            .onAppear {
                                if index == model.tracks.count - 1 {
                                    Task { await model.loadMoreIfNeeded() }
                                }
                            }
                        }

                        if model.isLoadingMore {
                            ProgressView("正在加载更多…")
                                .frame(maxWidth: .infinity, minHeight: 52)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .background(scheme.appSurface.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .task { await model.loadInitialIfNeeded(from: playlist) }
    }
}
