package cn.bobochang.sonar.ui.theme

import android.view.HapticFeedbackConstants
import androidx.compose.animation.ContentTransform
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.SpringSpec
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** iOS `AppMotion` 的 Compose 对应实现。 */
object AppMotion {
    const val SHORT = 160
    const val TEXT_SWAP = 180
    const val TOAST_OUT = 180
    const val TOAST_IN = 220
    const val ICON_SWAP = 220
    const val MEDIUM = 300
    const val LONG = 420
    const val QUEUE_REORDER = 160
    const val DISC_ROTATION_SECONDS = 20f
    const val LYRICS_FOLLOW_RESUME_MS = 3_500L

    val emphasized = CubicBezierEasing(0.2f, 0f, 0f, 1f)
    val emphasizedDecelerate = CubicBezierEasing(0.05f, 0.7f, 0.1f, 1f)
    val emphasizedAccelerate = CubicBezierEasing(0.3f, 0f, 0.8f, 0.15f)
    val smoothOut = CubicBezierEasing(0.22f, 1f, 0.36f, 1f)
    val bouncePop = CubicBezierEasing(0.34f, 1.36f, 0.64f, 1f)
    val playerPull = CubicBezierEasing(0.32f, 0.72f, 0f, 1f)

    fun <T> emphasizedSpec(durationMillis: Int = MEDIUM): androidx.compose.animation.core.TweenSpec<T> =
        tween(durationMillis, easing = emphasized)

    fun <T> smoothOutSpec(durationMillis: Int = ICON_SWAP): androidx.compose.animation.core.TweenSpec<T> =
        tween(durationMillis, easing = smoothOut)

    val standardSpring: SpringSpec<Float>
        get() = spring(dampingRatio = 0.775f, stiffness = 540f)

    val expressiveSpring: SpringSpec<Float>
        get() = spring(dampingRatio = 0.586f, stiffness = 420f)

    val pressSpring: SpringSpec<Float>
        get() = spring(dampingRatio = 0.65f, stiffness = Spring.StiffnessMediumLow)

    val cellPressSpring: SpringSpec<Float>
        get() = spring(dampingRatio = 0.72f, stiffness = Spring.StiffnessMediumLow)
}

fun textSwapTransform(reduceMotion: Boolean): ContentTransform =
    if (reduceMotion) {
        EnterTransition.None togetherWith ExitTransition.None
    } else {
        (fadeIn(tween(AppMotion.TEXT_SWAP, easing = AppMotion.smoothOut)) +
            slideInVertically(tween(AppMotion.TEXT_SWAP, easing = AppMotion.smoothOut)) { (it * 0.22f).toInt().coerceAtLeast(4) }) togetherWith
            (fadeOut(tween(AppMotion.TEXT_SWAP - 30, easing = AppMotion.smoothOut)) +
                slideOutVertically(tween(AppMotion.TEXT_SWAP - 30, easing = AppMotion.smoothOut)) { -(it * 0.22f).toInt().coerceAtLeast(4) })
    }

fun iconSwapTransform(reduceMotion: Boolean): ContentTransform =
    if (reduceMotion) {
        EnterTransition.None togetherWith ExitTransition.None
    } else {
        (fadeIn(tween(AppMotion.ICON_SWAP, easing = AppMotion.smoothOut)) +
            scaleIn(tween(AppMotion.ICON_SWAP, easing = AppMotion.smoothOut), initialScale = 0.55f)) togetherWith
            (fadeOut(tween(AppMotion.SHORT, easing = AppMotion.smoothOut)) +
                scaleOut(tween(AppMotion.SHORT, easing = AppMotion.smoothOut), targetScale = 0.65f))
    }

/** 收藏瞬间从中心散开 6 颗微粒并配合轻弹反馈，对应 iOS `sonarLikeBurst`。 */
@Composable
fun LikeBurstOverlay(
    trigger: Int,
    color: Color,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    val reduceMotion = LocalReduceMotion.current
    val burstProgress = remember { Animatable(0f) }
    val popScale = remember { Animatable(1f) }
    var showParticles by remember { mutableStateOf(false) }

    LaunchedEffect(trigger) {
        if (trigger <= 0 || reduceMotion) return@LaunchedEffect
        showParticles = true
        burstProgress.snapTo(0f)
        try {
            launch {
                popScale.animateTo(1.18f, tween(170, easing = AppMotion.bouncePop))
                popScale.animateTo(1f, tween(180, easing = AppMotion.smoothOut))
            }
            burstProgress.animateTo(1f, tween(440, easing = AppMotion.smoothOut))
        } finally {
            showParticles = false
            burstProgress.snapTo(0f)
            popScale.snapTo(1f)
        }
    }

    Box(modifier = modifier, contentAlignment = Alignment.Center) {
        if (showParticles && !reduceMotion) {
            Canvas(Modifier.size(44.dp)) {
                val p = burstProgress.value
                val alpha = (1f - p).coerceIn(0f, 1f)
                val radius = (8.dp.toPx() + 11.dp.toPx() * p)
                val dotRadius = 1.6.dp.toPx() * (1f - p * 0.85f).coerceAtLeast(0.15f)
                val cx = size.width / 2f
                val cy = size.height / 2f
                for (i in 0 until 6) {
                    val angle = (i / 6.0) * 2.0 * PI - PI / 2.0
                    drawCircle(
                        color = color.copy(alpha = alpha),
                        radius = dotRadius,
                        center = Offset(
                            x = cx + (cos(angle) * radius).toFloat(),
                            y = cy + (sin(angle) * radius).toFloat(),
                        ),
                    )
                }
            }
        }
        Box(
            modifier = Modifier.graphicsLayer {
                scaleX = popScale.value
                scaleY = popScale.value
            },
            contentAlignment = Alignment.Center,
        ) {
            content()
        }
    }
}

enum class SonarHaptic { LIGHT, MEDIUM, SELECTION }

@Composable
fun performHaptic(type: SonarHaptic) {
    val view = LocalView.current
    val feedback = LocalHapticFeedback.current
    when (type) {
        SonarHaptic.LIGHT -> view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        SonarHaptic.MEDIUM -> view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
        SonarHaptic.SELECTION -> feedback.performHapticFeedback(HapticFeedbackType.TextHandleMove)
    }
}

/**
 * 按压反馈：scale + alpha + 触感，对应 iOS `BounceButtonStyle`。
 * 传入 [interactionSource] 给 clickable 使用。
 */
@Composable
fun bouncePress(
    interactionSource: MutableInteractionSource,
    scale: Float = 0.94f,
    pressedAlpha: Float = 0.88f,
    haptic: Boolean = true,
): Modifier {
    val reduceMotion = LocalReduceMotion.current
    val pressed by interactionSource.collectIsPressedAsState()
    val animatedScale by animateFloatAsState(
        targetValue = if (pressed && !reduceMotion) scale else 1f,
        animationSpec = AppMotion.pressSpring,
        label = "bounce-scale",
    )
    val animatedAlpha by animateFloatAsState(
        targetValue = if (pressed) pressedAlpha else 1f,
        animationSpec = AppMotion.pressSpring,
        label = "bounce-alpha",
    )
    if (haptic) {
        val trigger = rememberHapticTrigger()
        LaunchedEffect(pressed) {
            if (pressed) trigger(SonarHaptic.LIGHT)
        }
    }
    return Modifier.graphicsLayer {
        scaleX = animatedScale
        scaleY = animatedScale
        alpha = animatedAlpha
    }
}

/**
 * 圆形图标按压：scale 0.90 / alpha 0.80，并在按下时铺一层白色 14% 圆形高光。
 */
@Composable
fun circleIconPress(
    interactionSource: MutableInteractionSource,
    diameter: Dp = 36.dp,
    haptic: Boolean = true,
): Modifier {
    val reduceMotion = LocalReduceMotion.current
    val pressed by interactionSource.collectIsPressedAsState()
    val animatedScale by animateFloatAsState(
        targetValue = if (pressed && !reduceMotion) 0.90f else 1f,
        animationSpec = spring(dampingRatio = 0.62f, stiffness = Spring.StiffnessMediumLow),
        label = "circle-scale",
    )
    val animatedAlpha by animateFloatAsState(
        targetValue = if (pressed) 0.80f else 1f,
        animationSpec = spring(dampingRatio = 0.62f, stiffness = Spring.StiffnessMediumLow),
        label = "circle-alpha",
    )
    if (haptic) {
        val trigger = rememberHapticTrigger()
        LaunchedEffect(pressed) {
            if (pressed) trigger(SonarHaptic.LIGHT)
        }
    }
    val pressHighlight = LocalSonarPalette.current.ink.copy(alpha = 0.14f)
    return Modifier
        .graphicsLayer {
            scaleX = animatedScale
            scaleY = animatedScale
            alpha = animatedAlpha
        }
        .background(
            color = if (pressed) pressHighlight else Color.Transparent,
            shape = CircleShape,
        )
        .size(diameter)
        .clip(CircleShape)
}

/** 列表行按压：细微缩放 + 自适应 8% 圆角高光，对应 iOS `CellHighlightButtonStyle`。 */
fun Modifier.cellHighlight(interactionSource: MutableInteractionSource): Modifier = composed {
    val reduceMotion = LocalReduceMotion.current
    val highlightColor = LocalSonarPalette.current.ink.copy(alpha = 0.08f)
    val pressed by interactionSource.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed && !reduceMotion) 0.985f else 1f,
        animationSpec = AppMotion.cellPressSpring,
        label = "cell-scale",
    )
    this
        .graphicsLayer {
            scaleX = scale
            scaleY = scale
        }
        .background(
            color = if (pressed) highlightColor else Color.Transparent,
            shape = RoundedCornerShape(10.dp),
        )
}

@Composable
fun rememberHapticTrigger(): (SonarHaptic) -> Unit {
    val view = LocalView.current
    val feedback = LocalHapticFeedback.current
    val scope = rememberCoroutineScopeCompat()
    return remember(view, feedback) {
        { type ->
            when (type) {
                SonarHaptic.LIGHT -> view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                SonarHaptic.MEDIUM -> view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                SonarHaptic.SELECTION -> feedback.performHapticFeedback(HapticFeedbackType.TextHandleMove)
            }
        }
    }
}

@Composable
private fun rememberCoroutineScopeCompat() = androidx.compose.runtime.rememberCoroutineScope()

/** 延迟触觉反馈工具：用于“长按才触发”的场景。 */
@Composable
fun longPressHaptic(delayMillis: Long = 320L): () -> Unit {
    val trigger = rememberHapticTrigger()
    val view = LocalView.current
    return remember(view) {
        {
            trigger(SonarHaptic.MEDIUM)
        }
    }
}

/** 等待若干毫秒的可取消辅助（用于入场序列）。 */
suspend fun pause(ms: Long) {
    delay(ms)
}

/** 将 Animatable 直接驱动到目标值。 */
suspend fun Animatable<Float, *>.snapOrAnimateTo(
    target: Float,
    durationMillis: Int = AppMotion.MEDIUM,
    easing: androidx.compose.animation.core.Easing = AppMotion.emphasized,
) {
    animateTo(target, tween(durationMillis, easing = easing))
}
