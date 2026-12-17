// The palette as Compose colours, converted once per palette so drawing never converts. Screens
// read colours here (`PapoTheme.colors`); Material components read the same values through the
// colour scheme `PapoTheme` sets from them.

package io.github.chriexpe.papo.compose.design

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.LinearGradientShader
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.SolidColor
import kotlin.math.cos
import kotlin.math.sin

/** Every token of [Palette], ready to draw. */
@Immutable
internal class PapoColors(val palette: Palette) {
    val dark = palette.dark
    val surfaceSidebar = palette.surfaceSidebar.toCompose()
    val surfaceContent = palette.surfaceContent.toCompose()
    val surfacePill = palette.surfacePill.toCompose()
    val surfaceHover = palette.surfaceHover.toCompose()
    val surfacePillHover = palette.surfacePillHover.toCompose()
    val surfacePillSelected = palette.surfacePillSelected.toCompose()
    val surfaceSelected = palette.surfaceSelected.toCompose()
    /** The well under segmented controls, sliders and search fields: `surface.code`. */
    val well = palette.surfaceCode.toCompose()
    val surfaceCode = well
    val surfaceTile = palette.surfaceTile.toCompose()
    val surfacePanel = palette.surfacePanel.toCompose()
    val lineSubtle = palette.lineSubtle.toCompose()
    val lineStrong = palette.lineStrong.toCompose()
    val linePill = palette.linePill.toCompose()
    val textPrimary = palette.textPrimary.toCompose()
    val textSecondary = palette.textSecondary.toCompose()
    val textMuted = palette.textMuted.toCompose()
    val accent = palette.accent.toCompose()
    val accentOn = palette.accentOn.toCompose()
    val accentSoft = palette.accentSoft.toCompose()
    val textSelection = palette.textSelection.toCompose()
    val link = palette.link.toCompose()
    val danger = palette.danger.toCompose()
    val dangerOn = palette.dangerOn.toCompose()
    /** Off where you expect on (a muted mic, sound off): the washed danger tint (§7.5). */
    val dangerWash = palette.dangerWash.toCompose()
    val warning = palette.warning.toCompose()
    val success = palette.success.toCompose()
    val mention = palette.mention.toCompose()
    val mentionOn = palette.mentionOn.toCompose()
    val highlightMention = palette.highlightMention.toCompose()
    val highlightRoleMention = palette.highlightRoleMention.toCompose()
    val highlightReply = palette.highlightReply.toCompose()
    val focusRing = palette.focusRing.toCompose()
    val presenceOnline = palette.presenceOnline.toCompose()
    val presenceAway = palette.presenceAway.toCompose()
    val presenceBusy = palette.presenceBusy.toCompose()
    val presenceOffline = palette.presenceOffline.toCompose()
    val callSpeaking = palette.callSpeaking.toCompose()

    /** Leave: solid `danger` at L 0.64 in every theme, the one solid red (docs/design.md §17.2). */
    val callLeave = oklch(0.64f, 0.16f, 25f).toCompose()

    /** Off where you expect on (mic, sound): `danger` washed at 16 % (docs/design.md §17.2). */
    val callOff = danger.copy(alpha = 0.16f)
    val searchMatch = palette.searchMatch.toCompose()
    val scrim = palette.scrim.toCompose()

    /** An issue's or pull request's state: Open, Merged, Closed, Draft (§4.4). */
    val stateOpen = palette.cardStates.open.toCompose()
    val stateMerged = palette.cardStates.merged.toCompose()
    val stateClosed = palette.cardStates.closed.toCompose()
    val stateDraft = palette.cardStates.draft.toCompose()

    private val chromeStops = palette.chromeFill.stops.map { it.toCompose() }

    /** The four tab screens' fill: one colour, or §4's 165° gradient across the screen. */
    val chrome: Brush =
        if (chromeStops.size < 2) SolidColor(chromeStops.first())
        else
            object : ShaderBrush() {
                override fun createShader(size: Size): android.graphics.Shader {
                    // 165° in CSS terms: from the top, turning clockwise.
                    val angle = Math.toRadians(ChromeFill.GRADIENT_DEGREES.toDouble())
                    val dx = sin(angle).toFloat() * size.width / 2f
                    val dy = -cos(angle).toFloat() * size.height / 2f
                    val centre = Offset(size.width / 2f, size.height / 2f)
                    return LinearGradientShader(
                        from = centre - Offset(dx, dy),
                        to = centre + Offset(dx, dy),
                        colors = chromeStops,
                    )
                }
            }

    /** A role's colour as a name on these surfaces. */
    fun roleName(role: Color): Color =
        palette
            .roleName(
                LinearColour(srgbDecode(role.red), srgbDecode(role.green), srgbDecode(role.blue))
            )
            .toCompose()

    /** A highlight on a glass surface: the least opaque tint giving [target] over [base]. */
    fun tintOver(base: Color, target: Color): Color =
        tintOver(base.linear(), target.linear()).toCompose()

    private fun Color.linear() = LinearColour(srgbDecode(red), srgbDecode(green), srgbDecode(blue))
}

private fun StateColours<LinearColour>.toCompose() =
    StateColours(ink.toCompose(), fill.toCompose(), rule.toCompose())

internal val LocalPapoColors = staticCompositionLocalOf { PapoColors(Palette.of(PaletteSpec())) }
