package cn.bobochang.sonar.ui.player

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import cn.bobochang.sonar.data.model.Track
import cn.bobochang.sonar.ui.artwork.ArtworkPalette
import cn.bobochang.sonar.ui.theme.AppMotion
import cn.bobochang.sonar.ui.theme.DarkPalette
import cn.bobochang.sonar.ui.theme.LocalReduceMotion
import kotlin.math.abs

/** 默认暖琥珀 `#E8A77A` 对应的色相角，便于与封面色相平滑过渡。 */
private const val DEFAULT_ACCENT_HUE = 24.55f

/** 根据当前封面计算播放页背景色相，对应 iOS `FlowingLightBackground`。 */
@Composable
fun rememberArtworkHue(track: Track?, coverAccentEnabled: Boolean): Float {
    val context = LocalContext.current
    val hueState = remember { mutableFloatStateOf(DEFAULT_ACCENT_HUE) }
    LaunchedEffect(track?.musicId, coverAccentEnabled) {
        hueState.floatValue = if (!coverAccentEnabled || track?.coverUrl.isNullOrBlank()) {
            DEFAULT_ACCENT_HUE
        } else {
            ArtworkPalette.accentHue(context, track.coverUrl) ?: DEFAULT_ACCENT_HUE
        }
    }
    val animated by animateFloatAsState(
        targetValue = hueState.floatValue,
        animationSpec = tween(AppMotion.LONG, easing = AppMotion.emphasized),
        label = "flowing-hue",
    )
    return if (LocalReduceMotion.current) hueState.floatValue else animated
}

/** 播放页当前强调色：开启封面取色时随封面色相演变，否则固定 LOWFREQ 暖琥珀 `#E8A77A`。 */
fun playerAccentColor(hue: Float, coverAccentEnabled: Boolean): Color {
    if (!coverAccentEnabled || abs(hue - DEFAULT_ACCENT_HUE) < 0.05f) {
        return DarkPalette.accent
    }
    val normalizedHue = ((hue % 360f) + 360f) % 360f
    return Color.hsv(normalizedHue, 0.474f, 0.91f)
}

/** LOWFREQ 深夜电台舞台底色：暖炭黑 `#161616` 基底 + 极克制的封面强调色径向微光。 */
@Composable
fun FlowingLightBackground(hue: Float, coverAccentEnabled: Boolean, modifier: Modifier = Modifier) {
    val accent = playerAccentColor(hue = hue, coverAccentEnabled = coverAccentEnabled)
    Box(
        modifier
            .fillMaxSize()
            .background(DarkPalette.background)
            .drawBehind {
                val radius = 420.dp.toPx().coerceAtLeast(1f)
                val center = Offset(size.width * 0.5f, size.height * 0.22f)
                drawRect(
                    brush = Brush.radialGradient(
                        0.05f to accent.copy(alpha = 0.14f),
                        1f to Color.Transparent,
                        center = center,
                        radius = radius,
                    ),
                )
            },
    )
}
