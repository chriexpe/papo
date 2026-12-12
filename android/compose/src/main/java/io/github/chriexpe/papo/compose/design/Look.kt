// Shape and type (`docs/design.md` §5; papo-compose-design §8.2): the starting points, the
// text size, roundness and spacing multipliers, the type scale on Inter, the radius and space
// tokens, and glass. One [Look] per settings value, provided by `PapoTheme`; no screen reads a
// setting itself.

package io.github.chriexpe.papo.compose.design

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.chriexpe.papo.compose.R
import kotlin.math.abs

/** `type.body` at the default text size, in sp; Android's own text scale multiplies it. */
internal const val TYPE_BODY_SP = 14f

/** A pill's corner over its height at Roundness ×1: the desktop's `radius.pill` 14 at a 36 pill. */
private const val PILL_SHARE = 14f / 36f

/** Text's line height as a multiple of its size. */
private const val LINE_HEIGHT = 1.45f

/** What the Shape and type sliders set. */
@Immutable
internal data class Scale(
    /** `type.body` in sp, before Android's text scale. */
    val textSp: Float = TYPE_BODY_SP,
    /** Every space is multiplied by it. */
    val spacing: Float = 1f,
    /** Every radius is multiplied by it. */
    val roundness: Float = 1f,
    /** Glass, 0–1: 0 is solid. */
    val glass: Float = 0.5f,
) {
    /**
     * The starting point these values are, or null when a slider moved off them (Custom). Glass is
     * its own choice and does not count.
     */
    val preset: Preset?
        get() = Preset.entries.firstOrNull { it.scale.sameAs(this) }

    private fun sameAs(other: Scale) =
        abs(textSp - other.textSp) < 0.05f &&
            abs(spacing - other.spacing) < 0.005f &&
            abs(roundness - other.roundness) < 0.005f

    companion object {
        /** The text size slider's range in sp (§8.2; wide enough for the old Large, 17.5). */
        val TEXT_RANGE = 12f..18f
        val SPACING_RANGE = 0.8f..1.25f
        val ROUNDNESS_RANGE = 0f..1.6f
    }
}

/** The starting points of Shape and type (`docs/design.md` §5). */
internal enum class Preset(val scale: Scale, val labelId: Int) {
    Compact(Scale(13f, 0.88f, 0.75f), R.string.preset_compact),
    Balanced(Scale(14f, 1f, 1f), R.string.preset_balanced),
    Airy(Scale(15f, 1.15f, 1.30f), R.string.preset_airy);

    /** This starting point's sliders, keeping the glass the person chose. */
    fun applied(glass: Float) = scale.copy(glass = glass)
}

/** Papo's faces: Inter, or the system's when "Use the system font" is on; code is always mono. */
internal object Faces {
    val Inter =
        FontFamily(
            Font(R.font.inter_regular, FontWeight.Normal),
            Font(R.font.inter_italic, FontWeight.Normal, FontStyle.Italic),
            Font(R.font.inter_medium, FontWeight.Medium),
            Font(R.font.inter_medium_italic, FontWeight.Medium, FontStyle.Italic),
            Font(R.font.inter_semibold, FontWeight.SemiBold),
            Font(R.font.inter_semibold_italic, FontWeight.SemiBold, FontStyle.Italic),
        )
    val Mono = FontFamily(Font(R.font.jetbrains_mono_regular, FontWeight.Normal))
}

/** The type tokens at the text size; every size is a ratio of `type.body`. */
@Immutable
internal class PapoType(private val textSp: Float, val family: FontFamily) {
    private fun style(ratio: Float, weight: FontWeight): TextStyle {
        val size = textSp * ratio
        return TextStyle(
            fontFamily = family,
            fontWeight = weight,
            fontSize = size.sp,
            lineHeight = (size * LINE_HEIGHT).sp,
        )
    }

    val caption = style(11f / 13f, FontWeight.Normal)
    val captionMedium = style(11f / 13f, FontWeight.Medium)
    val captionStrong = style(11f / 13f, FontWeight.SemiBold)
    val small = style(12f / 13f, FontWeight.Normal)
    val smallMedium = style(12f / 13f, FontWeight.Medium)
    val body = style(1f, FontWeight.Normal)
    val bodyMedium = style(1f, FontWeight.Medium)
    val bodyStrong = style(1f, FontWeight.SemiBold)
    val title = style(14f / 13f, FontWeight.SemiBold)
    /** A sheet's title: 18/600 at the default size (papo-compose-design §4). */
    val sheetTitle = style(18f / 14f, FontWeight.SemiBold)
    val display = style(18f / 13f, FontWeight.SemiBold)
    val mono = style(1f, FontWeight.Normal).copy(fontFamily = Faces.Mono)
}

/** Shape, spacing and type at the settings, with the glass level. */
@Immutable
internal class Look(val scale: Scale, val type: PapoType) {
    fun space(at1: Dp): Dp = at1 * scale.spacing

    fun radius(at1: Dp): Dp = at1 * scale.roundness

    /** §5's spaces at the Spacing setting. */
    val spaceXs
        get() = space(2.dp)

    val spaceSm
        get() = space(4.dp)

    val spaceMd
        get() = space(8.dp)

    val spaceLg
        get() = space(12.dp)

    val spaceXl
        get() = space(16.dp)

    val spaceXxl
        get() = space(20.dp)

    /** §5's radii at the Roundness setting. */
    val radiusControl
        get() = radius(8.dp)

    val radiusCard
        get() = radius(10.dp)

    val radiusAvatar
        get() = radius(11.dp)

    val radiusIcon
        get() = radius(12.dp)

    val radiusPill
        get() = radius(14.dp)

    val radiusComposer
        get() = radius(16.dp)

    /** A row block's outer and inner corners (§3: 16 to 18 outer, 4 inner). */
    val blockOuter
        get() = radius(18.dp)

    val blockInner
        get() = radius(4.dp)

    /** A sheet's top corners (§4). */
    val sheetCorner
        get() = radius(28.dp)

    /**
     * A pill's shape (Christian, 2026-12-12): a squircle at the desktop's pill proportion,
     * `radius.pill` 14 at a 36 pill, times Roundness, never past a capsule. Taken from the shorter
     * side, so it fits a pill, a chip, a button or a switch of any size.
     */
    val pillShape: Shape
        get() = RoundedCornerShape(percent = pillPercent())

    /** The corner a pill [height] tall gets, in the same unit. */
    fun pillCorner(height: Float): Float = minOf(height * PILL_SHARE * scale.roundness, height / 2)

    /** The corner a pill [height] tall gets. */
    fun pillCorner(height: Dp): Dp = minOf(height * PILL_SHARE * scale.roundness, height / 2)

    /**
     * A surface sitting [gap] inside a pill on every side (a thumb, a tab's highlight, a switch's
     * knob): concentric with that pill (§5, nested corners), whatever its own size.
     */
    fun insidePill(gap: Dp): Shape = InsidePillShape(gap, scale.roundness)

    private fun pillPercent(): Int = (PILL_SHARE * 100 * scale.roundness).toInt().coerceIn(0, 50)

    /** An avatar of [side]: `radius.avatar` scaled with it (11 at a 34 avatar). */
    fun avatarRadius(side: Dp): Dp = radiusAvatar * (side / 34.dp)

    companion object {
        /**
         * The radius of a surface whose edges sit [gap] inside one of radius [outer] (§5, Nested
         * corners): concentric with it, never below square.
         */
        fun nested(outer: Dp, gap: Dp): Dp = (outer - gap).coerceAtLeast(0.dp)
    }
}

internal val LocalLook = staticCompositionLocalOf {
    Look(Scale(), PapoType(TYPE_BODY_SP, Faces.Inter))
}

/** A shape [gap] inside a pill: its corner is the pill's corner less the gap. */
private class InsidePillShape(private val gap: Dp, private val roundness: Float) : Shape {
    override fun createOutline(
        size: androidx.compose.ui.geometry.Size,
        layoutDirection: androidx.compose.ui.unit.LayoutDirection,
        density: androidx.compose.ui.unit.Density,
    ): androidx.compose.ui.graphics.Outline {
        val inset = with(density) { gap.toPx() }
        val outer = minOf(size.height, size.width) + inset * 2
        val corner = (minOf(outer * PILL_SHARE * roundness, outer / 2) - inset).coerceAtLeast(0f)
        return androidx.compose.ui.graphics.Outline.Rounded(
            androidx.compose.ui.geometry.RoundRect(
                0f,
                0f,
                size.width,
                size.height,
                androidx.compose.ui.geometry.CornerRadius(corner),
            )
        )
    }
}
