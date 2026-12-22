package cn.bobochang.sonar.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.bobochang.sonar.ui.theme.AppMotion
import cn.bobochang.sonar.ui.theme.LocalReduceMotion
import cn.bobochang.sonar.ui.theme.LocalSonarPalette
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class ToastController(private val scope: CoroutineScope) {
    var message by mutableStateOf<String?>(null)
        private set

    private var job: Job? = null

    fun show(value: String) {
        job?.cancel()
        message = value
        job = scope.launch {
            delay(1_700)
            message = null
        }
    }
}

val LocalToast = staticCompositionLocalOf<ToastController> {
    error("ToastController not provided")
}

@Composable
fun ProvideToast(controller: ToastController, content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalToast provides controller, content = content)
}

/** iOS `ToastOverlay`：13sp medium，胶囊，高 44。 */
@Composable
fun ToastOverlay(controller: ToastController, modifier: Modifier = Modifier) {
    val palette = LocalSonarPalette.current
    val reduceMotion = LocalReduceMotion.current
    val outlineColor = if (palette.isDark) Color.White.copy(alpha = 0.09f) else Color.Black.copy(alpha = 0.08f)
    var renderedMessage by remember { mutableStateOf("") }
    controller.message?.let { renderedMessage = it }
    Box(modifier, contentAlignment = Alignment.BottomCenter) {
        AnimatedVisibility(
            visible = controller.message != null,
            enter = if (reduceMotion) {
                fadeIn(tween(AppMotion.SHORT))
            } else {
                fadeIn(tween(AppMotion.TOAST_IN, easing = AppMotion.smoothOut)) +
                    scaleIn(tween(AppMotion.TOAST_IN, easing = AppMotion.smoothOut), initialScale = 0.96f) +
                    slideInVertically(tween(AppMotion.TOAST_IN, easing = AppMotion.smoothOut)) { it / 3 }
            },
            exit = if (reduceMotion) {
                fadeOut(tween(AppMotion.SHORT))
            } else {
                fadeOut(tween(AppMotion.TOAST_OUT, easing = AppMotion.smoothOut)) +
                    scaleOut(tween(AppMotion.TOAST_OUT, easing = AppMotion.smoothOut), targetScale = 0.98f) +
                    slideOutVertically(tween(AppMotion.TOAST_OUT, easing = AppMotion.smoothOut)) { it / 4 }
            },
        ) {
            Box(
                modifier = Modifier
                    .shadow(12.dp, CircleShape)
                    .background(palette.elevated, CircleShape)
                    .border(0.75.dp, outlineColor, CircleShape)
                    .heightIn(min = 44.dp)
                    .padding(horizontal = 18.dp, vertical = 10.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = renderedMessage,
                    color = palette.ink,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    lineHeight = 18.sp,
                )
            }
        }
    }
}
