import SwiftData
import SwiftUI
import UIKit

private enum HomeTab {
    case home, library, profile
}

private enum ShellLayer: Hashable {
    case route
    case player
}

private enum HomeSearchDestination: Hashable {
    case artist(ArtistSummary)
    case album(AlbumSummary)
    case playlist(PlaylistSummary)

    func hash(into hasher: inout Hasher) {
        switch self {
        case let .artist(artist):
            hasher.combine("artist")
            hasher.combine(artist.stableID)
        case let .album(album):
            hasher.combine("album")
            hasher.combine(album.stableID)
        case let .playlist(playlist):
            hasher.combine("playlist")
            hasher.combine(playlist.key)
        }
    }
}

private struct ShellSafeAreaInsetsKey: EnvironmentKey {
    static let defaultValue = EdgeInsets()
}

private struct SourceRuntimeEnvironmentKey: EnvironmentKey {
    static let defaultValue: SourceRuntime? = nil
}

private struct TrackDetailRefreshCoordinatorEnvironmentKey: EnvironmentKey {
    static let defaultValue: TrackDetailRefreshCoordinator? = nil
}

private struct LyricsServiceEnvironmentKey: EnvironmentKey {
    static let defaultValue: LyricsService? = nil
}

extension EnvironmentValues {
    var shellSafeAreaInsets: EdgeInsets {
        get { self[ShellSafeAreaInsetsKey.self] }
        set { self[ShellSafeAreaInsetsKey.self] = newValue }
    }

    public var sourceRuntime: SourceRuntime? {
        get { self[SourceRuntimeEnvironmentKey.self] }
        set { self[SourceRuntimeEnvironmentKey.self] = newValue }
    }

    public var trackDetailRefreshCoordinator: TrackDetailRefreshCoordinator? {
        get { self[TrackDetailRefreshCoordinatorEnvironmentKey.self] }
        set { self[TrackDetailRefreshCoordinatorEnvironmentKey.self] = newValue }
    }

    public var lyricsService: LyricsService? {
        get { self[LyricsServiceEnvironmentKey.self] }
        set { self[LyricsServiceEnvironmentKey.self] = newValue }
    }
}

enum ShellBottomLayout {
    static func contentReservation(hasCurrentTrack: Bool = true, safeAreaBottom: CGFloat) -> CGFloat {
        SpotlightLayout.bottomReservation(hasTrack: hasCurrentTrack)
    }

    static func miniPlayerVerticalOffset(safeAreaBottom: CGFloat) -> CGFloat {
        max(safeAreaBottom, 0)
            + MiniPlayerDockPresentation.safeAreaCompaction(safeAreaBottom: safeAreaBottom)
    }
}

struct RootView: View {
    let sourceRuntime: SourceRuntime
    let cacheStore: AudioCacheStore

    @Environment(PlaybackService.self) private var playbackService
    @Environment(ConfirmationCenter.self) private var confirmationCenter
    @Environment(ToastCenter.self) private var toastCenter
    @Environment(SonarThemeState.self) private var themeState
    @Environment(\.artworkService) private var artworkService
    @Environment(\.trackDetailRefreshCoordinator) private var trackDetailRefreshCoordinator
    @Environment(\.modelContext) private var modelContext
    @Environment(\.m3Scheme) private var scheme
    @Environment(\.sonarReduceMotion) private var reduceMotion

    @Namespace private var navNamespace
    @State private var pullController = PlayerPullController()
    @State private var playerSurface: PlayerSurface = .artwork
    @State private var homeTab: HomeTab = .home
    @State private var homeResetToken = 0
    @State private var libraryResetToken = 0
    @State private var profileResetToken = 0
    @State private var introIsVisible = true
    @State private var artworkRequests = ArtworkRequestGate()
    @State private var searchModel: SearchViewModel
    @State private var searchIsPresented = false
    @State private var searchDestination: HomeSearchDestination?
    @State private var focusSearchOnAppear = false

    init(sourceRuntime: SourceRuntime, cacheStore: AudioCacheStore) {
        self.sourceRuntime = sourceRuntime
        self.cacheStore = cacheStore
        _searchModel = State(initialValue: SearchViewModel(runtime: sourceRuntime))
    }

    private var searchOverlayIsVisible: Bool {
        searchIsPresented && searchDestination == nil
    }

    private var hasCurrentTrack: Bool {
        playbackService.queue.current != nil
    }

    private var successfullyLoadedTrackID: String? {
        switch playbackService.state {
        case .playing, .paused:
            playbackService.queue.current?.musicID
        case .idle, .loading, .failed:
            nil
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let playerTravel = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom

            ZStack(alignment: .bottom) {
                routeContent
                    .id(ShellLayer.route)
                    .accessibilityHidden(introIsVisible || pullController.pull > 0 || searchOverlayIsVisible)
                    .environment(\.shellSafeAreaInsets, proxy.safeAreaInsets)
                    .allowsHitTesting(!introIsVisible && pullController.pull == 0 && !searchOverlayIsVisible)

                if pullController.playerMounted {
                    FlowingLightBackground(track: playbackService.queue.current)
                        .scaleEffect(pullController.scale)
                        .opacity(pullController.opacity)
                        .ignoresSafeArea()
                        .offset(y: CGFloat(1 - pullController.pull) * playerTravel + pullController.translationY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(NCMDesignTokens.Layer.player - 1)
                }

                ZStack {
                    if pullController.playerMounted {
                        PlayerPage(
                            pullController: pullController,
                            viewportHeight: proxy.size.height,
                            selectedSurface: $playerSurface,
                            onClose: { pullController.close(reduceMotion: reduceMotion) }
                        )
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .scaleEffect(pullController.scale)
                        .opacity(pullController.opacity)
                        .offset(y: CGFloat(1 - pullController.pull) * playerTravel + pullController.translationY)
                        .id(ShellLayer.player)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                // The player stays mounted after closing; clip this layer without clipping bottom chrome.
                .clipped()
                .allowsHitTesting(pullController.pull > 0)
                .accessibilityHidden(pullController.pull == 0)
                .zIndex(NCMDesignTokens.Layer.player)

                VStack(spacing: SpotlightLayout.chromeSpacing) {
                    if hasCurrentTrack && homeTab != .home {
                        NCMMiniPlayer(
                            safeAreaBottom: 0,
                            onOpenPlayer: { openPlayer(surface: .artwork) },
                            onOpenQueue: { openPlayer(surface: .queue) }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    bottomNavigation
                }
                .padding(.horizontal, 18)
                .padding(.bottom, SpotlightLayout.bottomPadding + 4)
                .opacity(pullController.toolbarReveal)
                .animation(AppMotion.emphasized(duration: AppMotion.medium, reduceMotion: reduceMotion), value: hasCurrentTrack)
                .allowsHitTesting(!introIsVisible && pullController.pull == 0 && !searchOverlayIsVisible)
                .accessibilityHidden(introIsVisible || pullController.pull > 0 || searchOverlayIsVisible)
                .zIndex(NCMDesignTokens.Layer.miniPlayer)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background {
            scheme.appSurface.ignoresSafeArea()
        }
        .preferredColorScheme(introIsVisible || pullController.pull > 0 ? .dark : themeState.appearanceMode.colorScheme)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .overlay {
            if searchOverlayIsVisible {
                HomeSearchOverlay(
                    model: searchModel,
                    focusOnAppear: focusSearchOnAppear,
                    onClose: closeSearch,
                    onOpenArtist: {
                        focusSearchOnAppear = false
                        searchDestination = .artist($0)
                    },
                    onOpenAlbum: {
                        focusSearchOnAppear = false
                        searchDestination = .album($0)
                    },
                    onOpenPlaylist: {
                        focusSearchOnAppear = false
                        searchDestination = .playlist($0)
                    }
                )
                .transition(.opacity)
            }
        }
        .overlay {
            if introIsVisible {
                SonarWelcomeView { introIsVisible = false }
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
            }
        }
        .task {
            PerfLog.mark("first_frame")
            KeyboardDiagnostics.shared.start()
            await playbackService.restoreLastSessionIfNeeded()
            await warmUpCaches()
        }
        .task(id: playbackService.queue.current?.musicID, updateArtworkAndTheme)
        .onChange(of: pullController.pull) { _, pull in
            if pull > 0 {
                closeSearch()
            }
        }
        .onChange(of: playbackService.notice?.id) { _, _ in
            if let notice = playbackService.notice {
                toastCenter.show(notice.message)
            }
        }
        .overlay(alignment: .bottom) {
            ToastOverlay()
                .padding(.bottom, 96)
                .zIndex(NCMDesignTokens.Layer.toast)
        }
        .alert(item: confirmationBinding) { confirmation in
            Alert(
                title: Text(confirmation.title),
                message: Text(confirmation.message),
                dismissButton: .default(Text(confirmation.acknowledgment)) {
                    confirmationCenter.acknowledge()
                }
            )
        }
        .task {
            let store = LibraryStore(context: modelContext)
            if let playlist = try? store.ensurePersonalPlaylist() {
                WidgetShareStore.shared.updateFavoritesCount(playlist.items.count)
            }
        }
        .onOpenURL { url in
            handleIncomingURL(url)
        }
    }

    private var routeContent: some View {
        ZStack {
            tabNavigationStack(for: .home, resetToken: homeResetToken, showsMiniPlayer: false) {
                DiscoverView(
                    showsSpotlight: true,
                    onOpenSearch: openSearch,
                    onShowCollection: { selectTab(.library) },
                    onOpenPlayer: { openPlayer(surface: .artwork) }
                )
            }
            tabNavigationStack(for: .library, resetToken: libraryResetToken, showsMiniPlayer: hasCurrentTrack) {
                LibraryPlaylistView()
            }
            tabNavigationStack(for: .profile, resetToken: profileResetToken, showsMiniPlayer: hasCurrentTrack) {
                ProfileView(cacheStore: cacheStore)
            }
        }
        .environment(
            \.bottomChromeHeight,
            BottomChromeLayout.height(hasCurrentTrack: hasCurrentTrack && homeTab != .home)
        )
    }

    private func tabNavigationStack<Content: View>(
        for tab: HomeTab,
        resetToken: Int,
        showsMiniPlayer: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isSelected = homeTab == tab
        return NavigationStack {
            content()
                .background(scheme.surfaceContainer.ignoresSafeArea())
                .navigationDestination(item: searchDestinationBinding(for: tab)) { destination in
                    switch destination {
                    case let .artist(artist):
                        ArtistDetailView(artist: artist, runtime: sourceRuntime)
                    case let .album(album):
                        AlbumDetailView(album: album, runtime: sourceRuntime)
                    case let .playlist(playlist):
                        RemotePlaylistDetailView(playlist: playlist, runtime: sourceRuntime)
                    }
                }
        }
        .id(resetToken)
        .environment(\.bottomChromeHeight, BottomChromeLayout.height(hasCurrentTrack: showsMiniPlayer))
        .opacity(isSelected ? 1 : 0)
        .allowsHitTesting(isSelected)
        .accessibilityHidden(!isSelected)
        .zIndex(isSelected ? 1 : 0)
    }

    private func searchDestinationBinding(for tab: HomeTab) -> Binding<HomeSearchDestination?> {
        Binding(
            get: { homeTab == tab ? searchDestination : nil },
            set: { newValue in
                guard homeTab == tab else { return }
                searchDestination = newValue
            }
        )
    }

    private func openPlayer(surface: PlayerSurface = .artwork) {
        closeSearch()
        playerSurface = surface
        pullController.open(reduceMotion: reduceMotion)
    }

    private var bottomNavigation: some View {
        HStack(spacing: 4) {
            navigationButton("dot.radiowaves.left.and.right", title: "ON AIR", label: "首页", identifier: "tab-home", selected: homeTab == .home) {
                selectTab(.home)
            }
            navigationButton("square.stack", title: "LIBRARY", label: "资料库", identifier: "tab-library", selected: homeTab == .library) {
                selectTab(.library)
            }
            navigationButton("person.crop.circle", title: "ME", label: "我的", identifier: "tab-profile", selected: homeTab == .profile) {
                selectTab(.profile)
            }
        }
        .padding(4)
        .frame(maxWidth: 332)
        .frame(height: SpotlightLayout.navigationHeight)
        .background {
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(
                    LinearGradient(
                        colors: [
                            scheme.onSurface.opacity(scheme.isDark ? 0.10 : 0.16),
                            scheme.surfaceContainer.opacity(scheme.isDark ? 0.42 : 0.35),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(scheme.isDark ? 0.30 : 0.55),
                            Color.white.opacity(0.06),
                            Color.white.opacity(scheme.isDark ? 0.14 : 0.28),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.36), radius: 22, y: 10)
    }

    private func selectTab(_ tab: HomeTab) {
        closeSearch()
        searchDestination = nil
        if tab == homeTab {
            switch tab {
            case .home: homeResetToken += 1
            case .library: libraryResetToken += 1
            case .profile: profileResetToken += 1
            }
            return
        }
        withAnimation(AppMotion.emphasized(duration: 0.26, reduceMotion: reduceMotion)) {
            homeTab = tab
        }
    }

    private func navigationButton(
        _ symbol: String,
        title: String,
        label: String,
        identifier: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            AppHaptics.light()
            action()
        } label: {
            HStack(spacing: 6) {
                if selected {
                    Circle()
                        .fill(scheme.primary)
                        .frame(width: 5, height: 5)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 11.5, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .monospaced))
                    .tracking(0.8)
            }
            .foregroundStyle(selected ? scheme.onSurface : scheme.onSurfaceVariant)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if selected {
                    Capsule()
                        .fill(Color.white.opacity(scheme.isDark ? 0.13 : 0.42))
                        .overlay {
                            Capsule()
                                .strokeBorder(Color.white.opacity(scheme.isDark ? 0.22 : 0.5), lineWidth: 0.6)
                        }
                        .matchedGeometryEffect(id: "active-nav-pill", in: navNamespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func openSearch() {
        focusSearchOnAppear = true
        withAnimation(AppMotion.emphasized(duration: AppMotion.short, reduceMotion: reduceMotion)) {
            searchIsPresented = true
        }
    }

    private func closeSearch() {
        guard searchIsPresented else { return }
        searchModel.cancelLiveSearch()
        searchModel.query = ""
        searchModel.queryChanged()
        focusSearchOnAppear = false
        withAnimation(AppMotion.emphasized(duration: AppMotion.short, reduceMotion: reduceMotion)) {
            searchIsPresented = false
        }
    }

    private var confirmationBinding: Binding<AppConfirmation?> {
        Binding(
            get: { confirmationCenter.confirmation },
            set: { value in
                if value == nil { confirmationCenter.acknowledge() }
            }
        )
    }

    private func updateArtworkAndTheme() async {
        guard !Task.isCancelled else { return }
        let request = artworkRequests.begin(trackID: playbackService.queue.current?.musicID)
        guard let track = playbackService.queue.current else {
            playbackService.updateNowPlayingArtwork(nil)
            withAnimation(AppMotion.emphasized(duration: AppMotion.long, reduceMotion: reduceMotion)) {
                themeState.update(accentHex: nil)
            }
            return
        }

        let store = LibraryStore(context: modelContext)
        playbackService.updateNowPlayingArtwork(nil)
        let image: UIImage?
        if let artworkService {
            image = try? await artworkService.image(for: track)
        } else {
            image = nil
        }
        let committed = artworkRequests.commit(request, currentTrackID: playbackService.queue.current?.musicID) {
            playbackService.updateNowPlayingArtwork(image)
            let accentHex = image.flatMap(ArtworkPalette.accentHex(from:))
            try? store.cacheAccentHex(accentHex, for: track)
            withAnimation(AppMotion.emphasized(duration: AppMotion.long, reduceMotion: reduceMotion)) {
                themeState.update(accentHex: accentHex)
            }
        }
        guard committed else { return }

        await refreshCurrentTrackMetadataIfNeeded(track, store: store, request: request)
    }

    private func refreshCurrentTrackMetadataIfNeeded(
        _ track: Track,
        store: LibraryStore,
        request: ArtworkRequestGate.Request
    ) async {
        guard let trackDetailRefreshCoordinator else { return }
        do {
            let outcome = try await trackDetailRefreshCoordinator.refresh(track, store: store)
            guard case let .refreshed(refreshed) = outcome else { return }
            try Task.checkCancellation()
            artworkRequests.commit(request, currentTrackID: playbackService.queue.current?.musicID) {
                playbackService.updateTrackMetadata(refreshed)
            }
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    /// 冷启动预热：当前曲目与收藏前 3 首的封面，减少首屏空图。
    private func warmUpCaches() async {
        guard let artworkService else { return }
        if let current = playbackService.queue.current {
            _ = try? await artworkService.image(for: current)
        }
        let store = LibraryStore(context: modelContext)
        if let playlist = try? store.ensurePersonalPlaylist() {
            for item in playlist.orderedItems.prefix(3) {
                guard let track = item.track.track else { continue }
                _ = try? await artworkService.image(for: track)
            }
        }
        PerfLog.mark("warm_done")
    }

    private func recordRecentTrack() async {
        guard let successfullyLoadedTrackID,
              let track = playbackService.queue.current,
              track.musicID == successfullyLoadedTrackID else { return }
        _ = try? LibraryStore(context: modelContext).recordRecent(track)
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme == "sonar" else { return }
        switch url.host {
        case "nowplaying":
            if playbackService.queue.current != nil {
                playerSurface = .artwork
                pullController.open(reduceMotion: reduceMotion)
            } else {
                toastCenter.show("暂无播放中的歌曲")
            }
        case "play-favorites":
            Task { @MainActor in
                let store = LibraryStore(context: modelContext)
                do {
                    let playlist = try store.ensurePersonalPlaylist()
                    let tracks = playlist.orderedItems.compactMap { $0.track.track }
                    guard !tracks.isEmpty else {
                        toastCenter.show("\(playlist.name) 暂无歌曲")
                        return
                    }
                    await playbackService.shuffleAndPlay(tracks, activePlaylistID: playlist.id)
                    playerSurface = .artwork
                    pullController.open(reduceMotion: reduceMotion)
                } catch {
                    toastCenter.show("无法获取收藏歌单")
                }
            }
        default:
            break
        }
    }
}
