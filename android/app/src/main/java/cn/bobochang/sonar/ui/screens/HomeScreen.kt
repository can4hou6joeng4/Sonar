package cn.bobochang.sonar.ui.screens

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.SkipPrevious
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.bobochang.sonar.data.model.MusicSource
import cn.bobochang.sonar.data.model.Quality
import cn.bobochang.sonar.data.model.Track
import cn.bobochang.sonar.di.AppContainer
import cn.bobochang.sonar.playback.PlayerUiState
import cn.bobochang.sonar.ui.components.PlayerArtwork
import cn.bobochang.sonar.ui.components.SongLeading
import cn.bobochang.sonar.ui.components.SongRow
import cn.bobochang.sonar.ui.components.SongTrailing
import cn.bobochang.sonar.ui.theme.LocalReduceMotion
import cn.bobochang.sonar.ui.theme.LocalSonarPalette
import cn.bobochang.sonar.ui.theme.SonarBaseTextStyle
import cn.bobochang.sonar.ui.theme.bouncePress
import cn.bobochang.sonar.ui.theme.iconSwapTransform
import cn.bobochang.sonar.ui.theme.textSwapTransform
import cn.bobochang.sonar.ui.theme.withTnum
import kotlinx.coroutines.launch
import kotlin.math.exp

/**
 * 对应 iOS LOWFREQ `DiscoverView`：
 * `SONAR / ON AIR` 顶栏 + 6dp 方封套舞台 + Now Playing 播控 + 极细进度条 + 9 柱节拍律动 + 3 行 Up Next。
 */
@Composable
fun HomeScreen(
    container: AppContainer,
    playerState: PlayerUiState,
    bottomPadding: Dp,
    onOpenSearch: () -> Unit,
    onOpenSettings: () -> Unit,
    onShowCollection: () -> Unit,
    onOpenPlayer: () -> Unit = {},
    onSongAction: (Track) -> Unit,
) {
    val palette = LocalSonarPalette.current
    val reduceMotion = LocalReduceMotion.current
    val scope = rememberCoroutineScope()
    val favorites by container.library.observeFavorites().collectAsState(initial = emptyList())
    val statusTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()

    val featured = playerState.track ?: favorites.firstOrNull { it.source.isEnabled && it.isPlayable }
    val isPlaying = playerState.isPlaying
    val upNextFromQueue = playerState.queue.isNotEmpty() && playerState.index in playerState.queue.indices
    val upNext = remember(playerState.queue, playerState.index, favorites, featured?.musicId, upNextFromQueue) {
        if (upNextFromQueue) {
            playerState.queue.drop(playerState.index + 1).take(3)
        } else {
            favorites.filter { it.musicId != featured?.musicId && it.source.isEnabled && it.isPlayable }.take(3)
        }
    }

    var dragPositionMs by remember(featured?.musicId) { mutableStateOf<Long?>(null) }
    val displayedElapsed = dragPositionMs ?: playerState.positionMs
    val durationMs = playerState.durationMs.coerceAtLeast(0L)
    val remainingMs = (durationMs - displayedElapsed).coerceAtLeast(0L)

    fun startFeaturedInPlace() {
        val target = featured ?: return
        scope.launch {
            val quality = container.settings.snapshot().quality
            val playableFavorites = favorites.filter { it.source.isEnabled && it.isPlayable }
            val index = playableFavorites.indexOfFirst { it.musicId == target.musicId }.coerceAtLeast(0)
            val list = if (playableFavorites.isNotEmpty()) playableFavorites else listOf(target)
            container.playerConnection.playTracks(list, index, quality)
        }
    }

    fun handleStageTap() {
        if (playerState.hasTrack) {
            onOpenPlayer()
        } else if (featured != null) {
            startFeaturedInPlace()
            onOpenPlayer()
        } else {
            onOpenSearch()
        }
    }

    LazyColumn(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.background),
    ) {
        // 1. SONAR / ON AIR 顶栏 + SEARCH 胶囊（无齿轮图标）
        item(key = "header") {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = statusTop + 10.dp, bottom = 14.dp)
                    .padding(horizontal = 20.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        text = "SONAR",
                        color = palette.ink,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = (-0.3).sp,
                        style = SonarBaseTextStyle,
                    )
                    Text(
                        text = when {
                            isPlaying && featured?.source == MusicSource.LOCAL -> "ON AIR · LOCAL"
                            isPlaying -> "ON AIR · NETEASE"
                            else -> "STANDBY · READY"
                        },
                        color = if (isPlaying) palette.accent else palette.secondaryInk,
                        fontSize = 10.sp,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 0.8.sp,
                        fontWeight = FontWeight.Medium,
                    )
                }

                val searchInteraction = remember { MutableInteractionSource() }
                Row(
                    modifier = Modifier
                        .then(bouncePress(searchInteraction, scale = 0.95f))
                        .clip(CircleShape)
                        .background(palette.ink.copy(alpha = 0.06f))
                        .border(0.75.dp, palette.ink.copy(alpha = 0.10f), CircleShape)
                        .clickable(interactionSource = searchInteraction, indication = null, onClick = onOpenSearch)
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Search,
                        contentDescription = "搜索音乐",
                        tint = palette.ink.copy(alpha = 0.88f),
                        modifier = Modifier.size(14.dp),
                    )
                    Text(
                        text = "SEARCH",
                        color = palette.ink.copy(alpha = 0.88f),
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 0.6.sp,
                        fontWeight = FontWeight.Medium,
                    )
                }
            }
        }

        // 2. 正方形 6dp 封套舞台
        item(key = "stage-cover") {
            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp),
            ) {
                val side = maxWidth
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .aspectRatio(1f)
                        .clip(RoundedCornerShape(6.dp))
                        .clickable(onClick = ::handleStageTap),
                ) {
                    if (featured != null) {
                        PlayerArtwork(
                            track = featured,
                            size = side,
                            cornerRadius = 6.dp,
                            animatesChanges = true,
                        )
                    } else {
                        LowfreqPlaceholderSleeve(accent = palette.accent)
                    }
                }
            }
        }

        // 3. Now Playing 信息 + 圆形播控按钮
        item(key = "now-playing") {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp)
                    .padding(top = 18.dp),
                verticalAlignment = Alignment.Bottom,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                AnimatedContent(
                    targetState = featured,
                    transitionSpec = { textSwapTransform(reduceMotion) },
                    contentKey = { it?.musicId },
                    modifier = Modifier
                        .weight(1f)
                        .clickable(onClick = ::handleStageTap),
                    label = "home-now-playing-meta",
                ) { track ->
                    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(
                            text = track?.title ?: "暂无播放",
                            color = palette.ink,
                            fontSize = 23.sp,
                            fontWeight = FontWeight.SemiBold,
                            letterSpacing = (-0.6).sp,
                            style = SonarBaseTextStyle,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = track?.artist?.takeIf { it.isNotBlank() } ?: "搜索或选择歌曲开始聆听",
                            color = palette.ink.copy(alpha = 0.84f),
                            fontSize = 14.sp,
                            style = SonarBaseTextStyle,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = buildMetaText(track),
                            color = palette.secondaryInk,
                            fontSize = 10.5.sp,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 0.4.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 2.dp),
                        )
                    }
                }

                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    LowfreqCircleButton(
                        icon = Icons.Rounded.SkipPrevious,
                        description = "上一首",
                        tint = if (playerState.hasTrack) palette.ink else palette.tertiaryInk,
                        fill = null,
                        enabled = playerState.hasTrack,
                        onClick = { container.playerConnection.previous() },
                    )
                    LowfreqCircleButton(
                        icon = when {
                            playerState.error != null -> Icons.Rounded.Refresh
                            isPlaying -> Icons.Rounded.Pause
                            else -> Icons.Rounded.PlayArrow
                        },
                        description = when {
                            playerState.error != null -> "重试播放"
                            isPlaying -> "暂停"
                            else -> "播放"
                        },
                        tint = if (isPlaying || playerState.error != null) palette.onAccent else palette.ink,
                        fill = if (isPlaying || playerState.error != null) palette.accent else null,
                        loading = playerState.isLoading,
                        enabled = playerState.hasTrack || featured != null,
                        opticalPlayOffset = !isPlaying && playerState.error == null && !playerState.isLoading,
                        onClick = {
                            when {
                                playerState.error != null -> container.playerConnection.retry()
                                playerState.hasTrack -> container.playerConnection.toggle()
                                featured != null -> startFeaturedInPlace()
                                else -> onOpenSearch()
                            }
                        },
                    )
                    LowfreqCircleButton(
                        icon = Icons.Rounded.SkipNext,
                        description = "下一首",
                        tint = if (playerState.hasTrack) palette.ink else palette.tertiaryInk,
                        fill = null,
                        enabled = playerState.hasTrack,
                        onClick = { container.playerConnection.next() },
                    )
                }
            }
        }

        // 4. 极细进度条 + 9 柱节拍律动 + 时间码/音质
        item(key = "scrubber") {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp)
                    .padding(top = 12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                LowfreqHomeScrubber(
                    positionMs = displayedElapsed,
                    durationMs = durationMs,
                    enabled = playerState.hasTrack && durationMs > 0L,
                    ink = palette.ink,
                    accent = palette.accent,
                    onEditing = { dragPositionMs = it },
                    onCancel = { dragPositionMs = null },
                    onCommit = { target ->
                        dragPositionMs = null
                        container.playerConnection.seekTo(target)
                    },
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = formatHomeTime(displayedElapsed),
                        color = palette.secondaryInk,
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        style = SonarBaseTextStyle.withTnum(),
                    )
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        LowfreqHomeMeter(isPlaying = isPlaying, accent = palette.accent)
                        Text(
                            text = qualityBadgeText(playerState.actualQuality),
                            color = palette.secondaryInk,
                            fontSize = 10.5.sp,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 0.5.sp,
                        )
                    }
                    Text(
                        text = "-" + formatHomeTime(remainingMs),
                        color = palette.secondaryInk,
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        style = SonarBaseTextStyle.withTnum(),
                    )
                }
            }
        }

        // 5. Up Next 内嵌 3 行队列
        item(key = "up-next-header") {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp)
                    .padding(top = 18.dp, bottom = 6.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(0.75.dp)
                        .background(palette.ink.copy(alpha = 0.10f)),
                )
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(onClick = onShowCollection),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        text = "UP NEXT",
                        color = palette.secondaryInk,
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 0.6.sp,
                    )
                    Text(
                        text = "${favorites.size} TRACKS IN LIBRARY",
                        color = palette.secondaryInk,
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 0.4.sp,
                        style = SonarBaseTextStyle.withTnum(),
                    )
                }
            }
        }

        if (upNext.isEmpty()) {
            item(key = "up-next-empty") {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(onClick = onOpenSearch)
                        .padding(horizontal = 20.dp, vertical = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = "搜索歌曲以填充待播队列",
                        color = palette.secondaryInk,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        style = SonarBaseTextStyle,
                    )
                    Icon(
                        imageVector = Icons.Rounded.Search,
                        contentDescription = null,
                        tint = palette.secondaryInk,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        } else {
            itemsIndexed(upNext, key = { idx, track -> "upnext-${track.musicId}-$idx" }) { idx, track ->
                val isCurrent = playerState.track?.musicId == track.musicId
                SongRow(
                    track = track,
                    leading = SongLeading.Index(idx + 1),
                    trailing = SongTrailing.More,
                    isCurrent = isCurrent,
                    isPlaying = isCurrent && isPlaying,
                    onPlay = {
                        if (upNextFromQueue) {
                            container.playerConnection.selectQueueItem(playerState.index + 1 + idx)
                        } else {
                            scope.launch {
                                val quality = container.settings.snapshot().quality
                                val playableFavorites = favorites.filter { it.source.isEnabled && it.isPlayable }
                                val favIndex = playableFavorites.indexOfFirst { it.musicId == track.musicId }.coerceAtLeast(0)
                                val list = if (playableFavorites.isNotEmpty()) playableFavorites else listOf(track)
                                container.playerConnection.playTracks(list, favIndex, quality)
                            }
                        }
                    },
                    onAction = { onSongAction(track) },
                )
            }
        }

        item(key = "bottom-space") { Spacer(Modifier.height(bottomPadding + 16.dp)) }
    }
}

@Composable
private fun LowfreqCircleButton(
    icon: ImageVector,
    description: String,
    tint: Color,
    fill: Color?,
    enabled: Boolean = true,
    loading: Boolean = false,
    opticalPlayOffset: Boolean = false,
    onClick: () -> Unit,
) {
    val palette = LocalSonarPalette.current
    val reduceMotion = LocalReduceMotion.current
    val interaction = remember { MutableInteractionSource() }
    Box(
        modifier = Modifier
            .size(44.dp)
            .then(bouncePress(interaction, scale = 0.94f))
            .clickable(interactionSource = interaction, indication = null, enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .size(38.dp)
                .clip(CircleShape)
                .then(
                    if (fill != null) Modifier.background(fill, CircleShape)
                    else Modifier.border(1.dp, palette.ink.copy(alpha = if (enabled) 0.18f else 0.08f), CircleShape),
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (loading) {
                CircularProgressIndicator(
                    modifier = Modifier.size(16.dp),
                    color = tint,
                    strokeWidth = 2.dp,
                )
            } else {
                AnimatedContent(
                    targetState = icon,
                    transitionSpec = { iconSwapTransform(reduceMotion) },
                    contentAlignment = Alignment.Center,
                    label = "home-circle-icon",
                ) { currentIcon ->
                    Icon(
                        imageVector = currentIcon,
                        contentDescription = description,
                        tint = tint,
                        modifier = Modifier
                            .size(18.dp)
                            .offset(x = if (opticalPlayOffset) 1.dp else 0.dp),
                    )
                }
            }
        }
    }
}

@Composable
private fun LowfreqHomeScrubber(
    positionMs: Long,
    durationMs: Long,
    enabled: Boolean,
    ink: Color,
    accent: Color,
    onEditing: (Long) -> Unit,
    onCancel: () -> Unit,
    onCommit: (Long) -> Unit,
) {
    val currentPositionMs by rememberUpdatedState(positionMs)
    val progress = if (durationMs > 0L) (positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f) else 0f
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxWidth()
            .height(36.dp)
            .pointerInput(enabled, durationMs) {
                if (!enabled) return@pointerInput
                detectTapGestures { offset ->
                    val fraction = (offset.x / size.width.coerceAtLeast(1)).coerceIn(0f, 1f)
                    onCommit((fraction * durationMs).toLong())
                }
            }
            .pointerInput(enabled, durationMs) {
                if (!enabled) return@pointerInput
                var lastMs = currentPositionMs
                detectHorizontalDragGestures(
                    onDragStart = { start ->
                        val fraction = (start.x / size.width.coerceAtLeast(1)).coerceIn(0f, 1f)
                        lastMs = (fraction * durationMs).toLong()
                        onEditing(lastMs)
                    },
                    onDragEnd = { onCommit(lastMs) },
                    onDragCancel = { onCancel() },
                ) { change, _ ->
                    change.consume()
                    val fraction = (change.position.x / size.width.coerceAtLeast(1)).coerceIn(0f, 1f)
                    lastMs = (fraction * durationMs).toLong()
                    onEditing(lastMs)
                }
            },
        contentAlignment = Alignment.CenterStart,
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .height(2.dp)
                .clip(CircleShape)
                .background(ink.copy(alpha = 0.14f)),
        )
        Box(
            Modifier
                .fillMaxWidth(progress)
                .height(2.dp)
                .clip(CircleShape)
                .background(accent),
        )
    }
}

@Composable
private fun LowfreqHomeMeter(isPlaying: Boolean, accent: Color) {
    val reduceMotion = LocalReduceMotion.current
    val bars = remember { listOf(0.62f, 1.0f, 0.84f, 0.70f, 0.90f, 0.58f, 0.76f, 0.50f, 0.66f) }
    val phase = if (isPlaying && !reduceMotion) {
        val transition = rememberInfiniteTransition(label = "home-beat-meter")
        transition.animateFloat(
            initialValue = 0f,
            targetValue = 1f,
            animationSpec = infiniteRepeatable(tween(535, easing = LinearEasing), RepeatMode.Restart),
            label = "beat-phase",
        ).value
    } else {
        0f
    }
    Row(
        modifier = Modifier.height(11.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        verticalAlignment = Alignment.Bottom,
    ) {
        val env = exp((-phase * 5.5f).toDouble()).toFloat()
        val off = exp(((-((phase + 0.5f) % 1f)) * 7.0f).toDouble()).toFloat() * 0.35f
        bars.forEachIndexed { index, weight ->
            val active = 0.28f + 0.72f * (weight * env + if (index > 4) off else off * 0.3f).coerceAtMost(1f)
            val ratio = if (isPlaying && !reduceMotion) active else (0.20f + 0.65f * weight)
            Box(
                Modifier
                    .width(2.dp)
                    .fillMaxHeight(ratio.coerceIn(0.18f, 1f))
                    .clip(RoundedCornerShape(0.5.dp))
                    .background(accent),
            )
        }
    }
}

@Composable
private fun LowfreqPlaceholderSleeve(accent: Color) {
    val palette = LocalSonarPalette.current
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(palette.card)
            .border(0.75.dp, palette.ink.copy(alpha = 0.10f), RoundedCornerShape(6.dp)),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = Icons.Rounded.MusicNote,
            contentDescription = null,
            tint = accent.copy(alpha = 0.45f),
            modifier = Modifier.size(64.dp),
        )
    }
}

private fun buildMetaText(track: Track?): String {
    if (track == null) return "SONAR · READY"
    val album = track.album.takeIf { it.isNotBlank() } ?: "SINGLE"
    val src = if (track.source == MusicSource.LOCAL) "LOCAL" else "ONLINE"
    return "$album · $src"
}

private fun qualityBadgeText(quality: Quality?): String = when (quality) {
    Quality.MASTER -> "MASTER"
    Quality.HI_RES -> "HR"
    Quality.LOSSLESS -> "SQ"
    Quality.HIGH -> "HQ"
    Quality.STANDARD -> "SD"
    null -> "HI-FI"
}

private fun formatHomeTime(ms: Long): String {
    val totalSeconds = (ms / 1_000L).coerceAtLeast(0L)
    val minutes = totalSeconds / 60L
    val seconds = totalSeconds % 60L
    return "%02d:%02d".format(minutes, seconds)
}
