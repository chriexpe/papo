// The app's theme root: builds the palette, the look and the motion from this device's Appearance
// settings (`DeviceLook`) and provides them, sets Material's colour scheme and type from the same
// tokens so stock components match (`docs/design.md` §4, end), and keeps the system bars' icons
// readable. The token rules are the `design` package's; what each screen draws is its own.

package io.github.chriexpe.papo.compose.ui.theme

import android.app.Activity
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontFamily
import androidx.core.view.WindowCompat
import io.github.chriexpe.papo.compose.design.Faces
import io.github.chriexpe.papo.compose.design.LocalLook
import io.github.chriexpe.papo.compose.design.LocalMotion
import io.github.chriexpe.papo.compose.design.LocalPapoColors
import io.github.chriexpe.papo.compose.design.LocalReduceMotion
import io.github.chriexpe.papo.compose.design.Look
import io.github.chriexpe.papo.compose.design.Motion
import io.github.chriexpe.papo.compose.design.Palette
import io.github.chriexpe.papo.compose.design.PapoColors
import io.github.chriexpe.papo.compose.design.PapoType
import io.github.chriexpe.papo.compose.design.TYPE_BODY_SP
import io.github.chriexpe.papo.compose.design.rememberReduceMotion
import io.github.chriexpe.papo.compose.session.ClientPreferences

@Composable
internal fun PapoTheme(preferences: ClientPreferences, content: @Composable () -> Unit) {
    val spec = preferences.paletteSpec(isSystemInDarkTheme())
    // The floor fitting walks lightness in small steps: once per settings value, never per frame.
    val colors = remember(spec) { PapoColors(Palette.of(spec)) }
    val scale = preferences.scale
    val family = if (preferences.systemFont) FontFamily.Default else Faces.Inter
    val look = remember(scale, family) { Look(scale, PapoType(scale.textSp, family)) }
    val reduceMotion = rememberReduceMotion()
    val motion = remember(reduceMotion) { Motion(reduceMotion) }
    val scheme = remember(colors) { colors.materialScheme() }
    val typography =
        remember(scale.textSp, family) { messageTypography(scale.textSp / TYPE_BODY_SP, family) }
    val view = LocalView.current
    SideEffect {
        (view.context as? Activity)?.window?.let { window ->
            WindowCompat.getInsetsController(window, view).apply {
                isAppearanceLightStatusBars = !colors.dark
                isAppearanceLightNavigationBars = !colors.dark
            }
        }
    }
    MaterialTheme(colorScheme = scheme, typography = typography) {
        CompositionLocalProvider(
            LocalPapoColors provides colors,
            LocalLook provides look,
            LocalMotion provides motion,
            LocalReduceMotion provides reduceMotion,
            LocalContentColor provides colors.textPrimary,
            content = content,
        )
    }
}

/** The tokens and look of the current theme. */
internal object PapoTheme {
    val colors: PapoColors
        @Composable get() = LocalPapoColors.current

    val look: Look
        @Composable get() = LocalLook.current

    val motion: Motion
        @Composable get() = LocalMotion.current
}

/**
 * Material's roles from Papo's tokens, for the components not yet moved to the Compose design: text
 * on its floors, the accent where Material puts its primary, the pill where it puts surfaces.
 */
private fun PapoColors.materialScheme(): ColorScheme {
    val base = if (dark) darkColorScheme() else lightColorScheme()
    return base.copy(
        primary = accent,
        onPrimary = accentOn,
        primaryContainer = accentSoft,
        onPrimaryContainer = link,
        inversePrimary = link,
        secondary = accent,
        onSecondary = accentOn,
        secondaryContainer = accentSoft,
        onSecondaryContainer = link,
        tertiary = accent,
        onTertiary = accentOn,
        tertiaryContainer = accentSoft,
        onTertiaryContainer = link,
        background = surfaceSidebar,
        onBackground = textPrimary,
        surface = surfacePill,
        onSurface = textPrimary,
        surfaceVariant = surfaceHover,
        onSurfaceVariant = textSecondary,
        surfaceTint = Color.Transparent,
        inverseSurface = textPrimary,
        inverseOnSurface = surfaceContent,
        error = danger,
        onError = dangerOn,
        errorContainer = dangerWash,
        onErrorContainer = textPrimary,
        outline = lineStrong,
        outlineVariant = lineSubtle,
        scrim = scrim,
        surfaceBright = surfacePill,
        surfaceDim = surfaceSidebar,
        surfaceContainerLowest = surfaceContent,
        surfaceContainerLow = surfaceTile,
        surfaceContainer = surfacePill,
        surfaceContainerHigh = surfacePillHover,
        surfaceContainerHighest = surfaceHover,
    )
}
