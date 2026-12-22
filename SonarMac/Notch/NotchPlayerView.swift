import SwiftUI

struct NotchPlayerView: View {
    let model: MacAppModel
    let controller: NotchWindowController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let warmInk = Color(hex: NCMDesignTokens.Palette.dark.ink)
        ?? Color(red: 0xF1 / 255.0, green: 0xEE / 255.0, blue: 0xE8 / 255.0)
    private static let coverTop = Color(hex: "#1C1B1A")
        ?? Color(red: 0x1C / 255.0, green: 0x1B / 255.0, blue: 0x1A / 255.0)
    private static let coverBottom = Color(hex: "#0E0E0E")
        ?? Color(red: 0x0E / 255.0, green: 0x0E / 255.0, blue: 0x0E / 255.0)

    private var playback: PlaybackService { model.playback }
    private var track: Track? { playback.queue.current }
    private var accent: Color { model.accentColor }

    private var containerShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: controller.geometry.hasNotch ? 8 : 18,
            bottomLeadingRadius: controller.expanded ? 28 : 18,
            bottomTrailingRadius: controller.expanded ? 28 : 18,
            topTrailingRadius: controller.geometry.hasNotch ? 8 : 18
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            compactHeader
            if controller.expanded { expandedContent }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            ZStack {
                Color.black
                if controller.expanded {
                    RadialGradient(
                        colors: [accent.opacity(0.11), .clear],
                        center: UnitPoint(x: 0.5, y: 0.68),
                        startRadius: 10,
                        endRadius: 220
                    )
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .clear, location: 0.16),
                                .init(color: .black, location: 0.42),
                                .init(color: .black, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .clipShape(containerShape)
        }
        .foregroundStyle(Self.warmInk)
        .tint(accent)
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
        .onHover(perform: controller.hover)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: controller.expanded)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: model.accentHex)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sonar 刘海播放器")
    }

    private var textSwapTransition: AnyTransition {
        guard !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 4)),
            removal: .opacity.combined(with: .offset(y: -4))
        )
    }

    private var smoothTextAnimation: Animation? {
        reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 0.18)
    }

    private var compactHeader: some View {
        HStack(spacing: 0) {
            cover.frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
                }
            Spacer(minLength: 8)
            if !controller.geometry.hasNotch {
                Text(controller.expanded ? "SONAR" : (track?.title ?? "SONAR"))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .tracking(track == nil || controller.expanded ? 3 : 0)
                    .lineLimit(1).foregroundStyle(Self.warmInk.opacity(0.68))
            } else {
                Color.clear.frame(width: controller.geometry.centerGap)
            }
            Spacer(minLength: 8)
            NotchEqualizer(playing: playback.state == .playing, reduceMotion: reduceMotion, accent: accent)
                .frame(width: 24, height: 20)
        }
        .padding(.horizontal, 12)
        .frame(height: controller.geometry.topHeight)
        .contentShape(Rectangle())
        .onTapGesture { controller.toggleExpanded() }
        .accessibilityAction(named: controller.expanded ? "收起播放器" : "展开播放器") { controller.toggleExpanded() }
    }

    private var expandedContent: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                cover.frame(width: 62, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75)
                    }
                VStack(alignment: .leading, spacing: 5) {
                    Text(track?.title ?? "让音乐浮在手边")
                        .font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        .id("notch-title-\(track?.musicID ?? "empty")")
                        .transition(textSwapTransition)
                    Text(track?.artist ?? "点击状态栏 Sonar 搜索或选择歌曲")
                        .font(.system(size: 12)).foregroundStyle(Self.warmInk.opacity(0.58)).lineLimit(1)
                        .id("notch-artist-\(track?.musicID ?? "empty")")
                        .transition(textSwapTransition)
                }
                .animation(smoothTextAnimation, value: track?.musicID)
                Spacer(minLength: 0)
                Button { controller.togglePinned() } label: {
                    Image(systemName: controller.pinned ? "pin.fill" : "pin")
                        .foregroundStyle(controller.pinned ? accent : Self.warmInk.opacity(0.75))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                }.help(controller.pinned ? "取消固定，移开指针后收起" : "固定展开")
                    .accessibilityLabel(controller.pinned ? "取消固定播放器" : "固定播放器")
            }
            VStack(spacing: 2) {
                MacSeekSlider(playback: playback, title: "刘海播放进度", accentColor: accent,
                              onEditingChanged: controller.interactionChanged)
                HStack {
                    Text(time(playback.elapsed))
                    Spacer()
                    Text(time(playback.duration))
                }.font(.system(size: 10, design: .monospaced)).monospacedDigit().foregroundStyle(Self.warmInk.opacity(0.48))
            }
            HStack(spacing: 28) {
                Button { if let track { model.toggleFavorite(track) } } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(isFavorite ? accent : Self.warmInk.opacity(0.85))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                }.help(isFavorite ? "取消收藏当前歌曲" : "收藏到个人歌单")
                    .accessibilityLabel(isFavorite ? "取消收藏当前歌曲" : "收藏当前歌曲")
                    .disabled(track == nil || model.library == nil)
                Spacer(minLength: 0)
                Button { Task { await playback.previous() } } label: { Image(systemName: "backward.end.fill") }.disabled(track == nil)
                    .accessibilityLabel("上一首")
                Button { Task { await playback.togglePlayback() } } label: {
                    if playback.state == .loading { ProgressView().controlSize(.small).frame(width: 24, height: 24) }
                    else {
                        Image(systemName: playback.playbackRequested ? "pause.fill" : "play.fill")
                            .font(.system(size: 24))
                            .offset(x: playback.playbackRequested ? 0 : 1)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    }
                }.accessibilityLabel(model.playbackActionTitle).disabled(track == nil)
                Button { Task { await playback.next() } } label: { Image(systemName: "forward.end.fill") }.disabled(track == nil)
                    .accessibilityLabel("下一首")
                Spacer(minLength: 0)
                Button { controller.collapse(); openStatusPanel() } label: { Image(systemName: "music.note.list") }
                    .help("打开选歌面板").accessibilityLabel("打开 Sonar 状态栏面板")
                    .disabled(false)
            }.font(.system(size: 15))
            footer
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 16)
        .frame(height: 226)
    }

    @ViewBuilder private var footer: some View {
        if case .failed = playback.state {
            Button("暂时无法播放 · 点此重试") { Task { await playback.retryCurrent() } }
                .font(.system(size: 11)).foregroundStyle(accent)
        } else if let lyrics = model.lyrics, let index = lyrics.currentIndex(at: playback.elapsed), let line = lyrics.line(at: index) {
            Text(line.text).font(.system(size: 11)).foregroundStyle(Self.warmInk.opacity(0.60)).lineLimit(1)
        } else {
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.1")
                Slider(value: Binding(get: { playback.volume }, set: { playback.setVolume($0) }), in: 0...1,
                       onEditingChanged: controller.interactionChanged)
                    .controlSize(.mini).accessibilityLabel("刘海音量")
                Image(systemName: "speaker.wave.3")
            }.font(.system(size: 9)).foregroundStyle(Self.warmInk.opacity(0.45))
        }
    }

    private var isFavorite: Bool {
        guard let track else { return false }
        return model.isFavorite(track)
    }

    @ViewBuilder private var cover: some View {
        if let image = model.artwork {
            Image(nsImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                LinearGradient(colors: [Self.coverTop, Self.coverBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [accent.opacity(0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 48)
                Image(systemName: "waveform")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(accent.opacity(0.9))
                    .padding(7)
            }
        }
    }

    private func time(_ value: Double) -> String {
        let seconds = value.isFinite ? max(0, Int(value)) : 0
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func openStatusPanel() {
        NotificationCenter.default.post(name: .sonarOpenStatusPanel, object: nil)
    }
}

private struct NotchEqualizer: View {
    let playing: Bool
    let reduceMotion: Bool
    let accent: Color
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.14, paused: !playing || reduceMotion)) { context in
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4) { index in
                    let phase = context.date.timeIntervalSinceReferenceDate * 5 + Double(index) * 1.4
                    Capsule().fill(accent.opacity(playing ? 0.92 : 0.42))
                        .frame(width: 3, height: playing ? (reduceMotion ? 10 : 5 + 12 * abs(sin(phase))) : 4)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.accessibilityLabel(playing ? "正在播放" : "已暂停")
    }
}
