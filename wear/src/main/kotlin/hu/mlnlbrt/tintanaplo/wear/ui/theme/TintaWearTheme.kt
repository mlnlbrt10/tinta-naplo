package hu.mlnlbrt.tintanaplo.wear.ui.theme

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.wear.compose.material.Colors
import androidx.wear.compose.material.MaterialTheme

val LocalWearChristmasMode = staticCompositionLocalOf { false }

object TintaColors {
    val PureBlack = Color(0xFF000000)
    val SmokedSurface = Color(0xFF141820)
    val SmokedSurfaceAlt = Color(0xFF101318)
    val ActiveHeroSurface = Color(0xFF0B192B)
    val IndigoHeroSurface = Color(0xFF12162A)
    val PillBorder = Color(0xFF28303D)
    val SubtleBorder = Color(0xFF1E242E)
    val TrackBorderMuted = Color(0x6B28303D)
    val LoaderTrack = Color(0x6628303D)

    val AccentBlue = Color(0xFF4DA3FF)
    val AccentBlueGlowOuter = Color(0x1F4DA3FF)
    val AccentBlueGlowMid = Color(0x3D4DA3FF)
    val AccentTeal = Color(0xFF26D0A8)
    val AccentTealSoft = Color(0xFF0D2620)
    val AccentTealBorder = Color(0x7326D0A8)
    val AccentIndigo = Color(0xFF7B9CFF)
    val AccentIndigoBorder = Color(0x8C7B9CFF)
    val AccentIndigoSoft = Color(0xFF151A30)

    // Festive Christmas pine-green & cranberry-red palette
    val ChristmasPineGreen = Color(0xFF34A86B)
    val ChristmasPineDark = Color(0xFF2E8B57)
    val ChristmasPineSurface = Color(0xFF121C17)
    val ChristmasPineSurfaceAlt = Color(0xFF0E1612)
    val ChristmasPineHeroSurface = Color(0xFF10281D)
    val ChristmasPineBorder = Color(0x8C34A86B)
    val ChristmasPineSubtleBorder = Color(0xFF1E2D24)

    val ChristmasCranberry = Color(0xFFD95353)
    val ChristmasCranberrySoft = Color(0xFF2A1417)
    val ChristmasCranberryBorder = Color(0x8CD95353)

    val Amber = Color(0xFFFFB74D)
    val AmberSoft = Color(0xFF261D0D)
    val AmberBorder = Color(0x8CFFB74D)

    val Coral = Color(0xFFFF8A65)
    val CoralSoft = Color(0xFF291811)
    val CoralBorder = Color(0x73FF8A65)

    val Crimson = Color(0xFFFF6B6B)
    val CrimsonSoft = Color(0xFF2B1212)
    val CrimsonBorder = Color(0x73FF6B6B)

    val AccentBlueBorder = Color(0x734DA3FF)

    val TextPrimary = Color(0xFFFFFFFF)
    val TextSecondary = Color(0xFFA4B0C2)
    val TextMuted = Color(0xFF6B778A)

    fun cardSurface(christmas: Boolean): Color =
        if (christmas) ChristmasPineSurface else SmokedSurface

    fun subtleBorder(christmas: Boolean): Color =
        if (christmas) ChristmasPineSubtleBorder else SubtleBorder

    fun pillBorder(christmas: Boolean): Color =
        if (christmas) ChristmasPineBorder.copy(alpha = 0.45f) else PillBorder

    fun primaryAccent(christmas: Boolean): Color =
        if (christmas) ChristmasPineGreen else AccentBlue

    fun secondaryAccent(christmas: Boolean): Color =
        if (christmas) ChristmasCranberry else AccentIndigo
}

private val TintaWearColors = Colors(
    primary = TintaColors.AccentBlue,
    primaryVariant = TintaColors.AccentIndigo,
    secondary = TintaColors.AccentTeal,
    secondaryVariant = TintaColors.AccentTeal,
    background = TintaColors.PureBlack,
    surface = TintaColors.SmokedSurface,
    error = TintaColors.Crimson,
    onPrimary = TintaColors.PureBlack,
    onSecondary = TintaColors.PureBlack,
    onBackground = TintaColors.TextPrimary,
    onSurface = TintaColors.TextPrimary,
    onSurfaceVariant = TintaColors.TextSecondary,
    onError = TintaColors.PureBlack,
)

private val TintaChristmasWearColors = Colors(
    primary = TintaColors.ChristmasPineGreen,
    primaryVariant = TintaColors.ChristmasPineDark,
    secondary = TintaColors.ChristmasCranberry,
    secondaryVariant = TintaColors.ChristmasCranberry,
    background = TintaColors.PureBlack,
    surface = TintaColors.ChristmasPineSurface,
    error = TintaColors.ChristmasCranberry,
    onPrimary = TintaColors.PureBlack,
    onSecondary = TintaColors.TextPrimary,
    onBackground = TintaColors.TextPrimary,
    onSurface = TintaColors.TextPrimary,
    onSurfaceVariant = TintaColors.TextSecondary,
    onError = TintaColors.PureBlack,
)

@Composable
fun TintaWearTheme(
    christmasModeEnabled: Boolean = false,
    content: @Composable () -> Unit,
) {
    CompositionLocalProvider(LocalWearChristmasMode provides christmasModeEnabled) {
        MaterialTheme(
            colors = if (christmasModeEnabled) TintaChristmasWearColors else TintaWearColors,
            content = content,
        )
    }
}
