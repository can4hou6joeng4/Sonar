package cn.bobochang.sonar.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.bobochang.sonar.R
import cn.bobochang.sonar.data.prefs.ThemeMode

/**
 * iOS LOWFREQ 视觉体系（`NCMDesignTokens.Palette` / `M3Scheme.tonalSpot`）的 Compose 映射。
 * background = appSurface，card = surfaceContainer，elevated = surfaceContainerHigh。
 */
data class SonarPalette(
    val background: Color,
    val card: Color,
    val elevated: Color,
    val ink: Color,
    val secondaryInk: Color,
    val tertiaryInk: Color,
    val divider: Color,
    val accent: Color,
    val onAccent: Color,
    val accentContainer: Color,
    val onAccentContainer: Color,
    val outline: Color,
    val error: Color,
    val inputFill: Color,
    val isDark: Boolean,
)

val DarkPalette = SonarPalette(
    background = Color(0xFF161616),
    card = Color(0xFF0E0E0E),
    elevated = Color(0xFF1C1B1A),
    ink = Color(0xFFF1EEE8),
    secondaryInk = Color(0xFF9A968F),
    tertiaryInk = Color(0xFF6E6A64),
    divider = Color(0xFF262523),
    accent = Color(0xFFE8A77A),
    onAccent = Color(0xFF0E0E0E),
    accentContainer = Color(0xFF3E3026),
    onAccentContainer = Color(0xFFF1EEE8),
    outline = Color(0xFF6E6A64),
    error = Color(0xFFE4502F),
    inputFill = Color(0xFF0E0E0E),
    isDark = true,
)

val LightPalette = SonarPalette(
    background = Color(0xFFEDE7DC),
    card = Color(0xFFF7F4EE),
    elevated = Color(0xFFEFEAE0),
    ink = Color(0xFF181715),
    secondaryInk = Color(0xFF6D6962),
    tertiaryInk = Color(0xFF9E9990),
    divider = Color(0xFFDDD6C9),
    accent = Color(0xFFC86D3B),
    onAccent = Color(0xFFFFFFFF),
    accentContainer = Color(0xFFF0DFD2),
    onAccentContainer = Color(0xFF181715),
    outline = Color(0xFF9E9990),
    error = Color(0xFFE4502F),
    inputFill = Color(0xFFF7F4EE),
    isDark = false,
)

val LocalSonarPalette = staticCompositionLocalOf { LightPalette }

/** 跟随系统“移除动画”偏好；与 iOS `sonarReduceMotion` 对应。 */
val LocalReduceMotion = staticCompositionLocalOf { false }

/**
 * 高级现代几何无衬线字体体系，完美对齐 iOS 端苹果 San Francisco (SF Pro) 的排版骨架与开阔字怀。
 * 内置 Inter 400/500/600/700，中文字符自动无缝回退至系统现代黑体。
 */
val SonarFontFamily = FontFamily(
    Font(R.font.inter_regular, FontWeight.Normal),
    Font(R.font.inter_medium, FontWeight.Medium),
    Font(R.font.inter_semibold, FontWeight.SemiBold),
    Font(R.font.inter_bold, FontWeight.Bold),
)

/**
 * 对应 iOS 的 `design: .rounded`（SF Pro Rounded），用于 Logo "sonar" 与圆角品牌元素。
 */
val SonarRoundedFontFamily = FontFamily(
    Font(R.font.rounded_heavy, FontWeight.Bold),
    Font(R.font.rounded_heavy, FontWeight.ExtraBold),
    Font(R.font.rounded_heavy, FontWeight.Black),
)

/**
 * 彻底消除 Android 默认额外上下内边距（includeFontPadding），
 * 严格对齐 iOS 紧致、精确居中的排版基线。
 */
@OptIn(ExperimentalTextApi::class)
val SonarPlatformTextStyle = PlatformTextStyle(
    includeFontPadding = false,
)

val SonarLineHeightStyle = LineHeightStyle(
    alignment = LineHeightStyle.Alignment.Center,
    trim = LineHeightStyle.Trim.Both,
)

/** 默认基础 TextStyle：居中、去留白、默认 Inter 无衬线。 */
val SonarBaseTextStyle = TextStyle(
    fontFamily = SonarFontFamily,
    platformStyle = SonarPlatformTextStyle,
    lineHeightStyle = SonarLineHeightStyle,
)

/** 启用等宽数字（Tabular Figures），对应 iOS 的 `.monospacedDigit()`。 */
fun TextStyle.withTnum(): TextStyle = this.copy(fontFeatureSettings = "tnum")

private val DarkColors = darkColorScheme(
    primary = DarkPalette.accent,
    onPrimary = DarkPalette.onAccent,
    primaryContainer = DarkPalette.accentContainer,
    onPrimaryContainer = DarkPalette.onAccentContainer,
    secondary = DarkPalette.accent,
    onSecondary = DarkPalette.onAccent,
    secondaryContainer = DarkPalette.accentContainer,
    onSecondaryContainer = DarkPalette.onAccentContainer,
    background = DarkPalette.background,
    onBackground = DarkPalette.ink,
    surface = DarkPalette.background,
    onSurface = DarkPalette.ink,
    surfaceVariant = DarkPalette.card,
    onSurfaceVariant = DarkPalette.secondaryInk,
    surfaceContainer = DarkPalette.card,
    surfaceContainerHigh = DarkPalette.elevated,
    surfaceContainerHighest = DarkPalette.elevated,
    outline = DarkPalette.outline,
    outlineVariant = DarkPalette.divider,
    error = DarkPalette.error,
    onError = Color.White,
)

private val LightColors = lightColorScheme(
    primary = LightPalette.accent,
    onPrimary = LightPalette.onAccent,
    primaryContainer = LightPalette.accentContainer,
    onPrimaryContainer = LightPalette.onAccentContainer,
    secondary = LightPalette.accent,
    onSecondary = LightPalette.onAccent,
    secondaryContainer = LightPalette.accentContainer,
    onSecondaryContainer = LightPalette.onAccentContainer,
    background = LightPalette.background,
    onBackground = LightPalette.ink,
    surface = LightPalette.background,
    onSurface = LightPalette.ink,
    surfaceVariant = LightPalette.card,
    onSurfaceVariant = LightPalette.secondaryInk,
    surfaceContainer = LightPalette.card,
    surfaceContainerHigh = LightPalette.elevated,
    surfaceContainerHighest = LightPalette.elevated,
    outline = LightPalette.outline,
    outlineVariant = LightPalette.divider,
    error = LightPalette.error,
    onError = Color.White,
)

private val SonarTypography = Typography(
    displayLarge = SonarBaseTextStyle.copy(
        fontSize = 39.sp,
        fontWeight = FontWeight.Bold,
        letterSpacing = (-1.4).sp,
        lineHeight = 44.sp,
    ),
    headlineLarge = SonarBaseTextStyle.copy(
        fontSize = 28.sp,
        fontWeight = FontWeight.Bold,
        letterSpacing = (-0.5).sp,
        lineHeight = 34.sp,
    ),
    headlineMedium = SonarBaseTextStyle.copy(
        fontSize = 22.sp,
        fontWeight = FontWeight.Bold,
        letterSpacing = (-0.3).sp,
        lineHeight = 28.sp,
    ),
    headlineSmall = SonarBaseTextStyle.copy(
        fontSize = 20.sp,
        fontWeight = FontWeight.Bold,
        letterSpacing = (-0.2).sp,
        lineHeight = 26.sp,
    ),
    titleLarge = SonarBaseTextStyle.copy(
        fontSize = 20.sp,
        fontWeight = FontWeight.SemiBold,
        letterSpacing = (-0.2).sp,
        lineHeight = 26.sp,
    ),
    titleMedium = SonarBaseTextStyle.copy(
        fontSize = 16.sp,
        fontWeight = FontWeight.SemiBold,
        lineHeight = 22.sp,
    ),
    titleSmall = SonarBaseTextStyle.copy(
        fontSize = 15.sp,
        fontWeight = FontWeight.Medium,
        letterSpacing = (-0.1).sp,
        lineHeight = 20.sp,
    ),
    bodyLarge = SonarBaseTextStyle.copy(
        fontSize = 14.sp,
        fontWeight = FontWeight.Medium,
        lineHeight = 18.sp,
    ),
    bodyMedium = SonarBaseTextStyle.copy(
        fontSize = 12.sp,
        fontWeight = FontWeight.Normal,
        lineHeight = 16.sp,
    ),
    bodySmall = SonarBaseTextStyle.copy(
        fontSize = 11.sp,
        fontWeight = FontWeight.Normal,
        lineHeight = 15.sp,
    ),
    labelLarge = SonarBaseTextStyle.copy(
        fontSize = 14.sp,
        fontWeight = FontWeight.SemiBold,
        lineHeight = 18.sp,
    ),
    labelMedium = SonarBaseTextStyle.copy(
        fontSize = 12.sp,
        fontWeight = FontWeight.SemiBold,
        lineHeight = 16.sp,
    ),
    labelSmall = SonarBaseTextStyle.copy(
        fontSize = 8.75.sp,
        fontWeight = FontWeight.SemiBold,
        letterSpacing = 0.08.sp,
        lineHeight = 12.sp,
    ),
)

private val SonarShapes = Shapes(
    extraSmall = RoundedCornerShape(6.dp),
    small = RoundedCornerShape(10.dp),
    medium = RoundedCornerShape(14.dp),
    large = RoundedCornerShape(22.dp),
    extraLarge = RoundedCornerShape(28.dp),
)

@Composable
fun SonarTheme(
    themeMode: ThemeMode = ThemeMode.SYSTEM,
    content: @Composable () -> Unit,
) {
    val dark = when (themeMode) {
        ThemeMode.SYSTEM -> isSystemInDarkTheme()
        ThemeMode.DARK -> true
        ThemeMode.LIGHT -> false
    }
    val palette = if (dark) DarkPalette else LightPalette
    CompositionLocalProvider(LocalSonarPalette provides palette) {
        MaterialTheme(
            colorScheme = if (dark) DarkColors else LightColors,
            typography = SonarTypography,
            shapes = SonarShapes,
            content = content,
        )
    }
}
