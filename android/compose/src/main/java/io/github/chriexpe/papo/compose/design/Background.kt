// The user's colours (`docs/design.md` §4, Accent and Background colour): the accent hue, up to
// three background colours with their strength, and how the first colour tints every neutral
// token. Owns the colour math only; the Appearance settings store the values.

package io.github.chriexpe.papo.compose.design

import kotlin.math.abs

/** The accent hues of §4, in the settings' order. */
internal enum class Accent(val hueDegrees: Float) {
    Blue(256f),
    Indigo(278f),
    Teal(196f),
    Green(152f),
    Pink(352f),
    Orange(52f),
}

/** One background colour: a hue and how vivid it is (0–1), a point on the colour field. */
internal data class BackgroundColour(val hueDegrees: Float, val vividness: Float)

/** The background colours (the first tints every surface) and their strength (0–1). */
internal class Background(colours: List<BackgroundColour>, strength: Float) {
    val colours: List<BackgroundColour> =
        colours.take(MAX_COLOURS).map {
            BackgroundColour(it.hueDegrees.mod(360f), it.vividness.coerceIn(0f, 1f))
        }
    val strength: Float = strength.coerceIn(0f, 1f)

    val first: BackgroundColour?
        get() = colours.firstOrNull()

    /**
     * The tint [colour] gives a neutral token at OKLCH [lightness], as chroma and hue: chroma
     * `strength × vividness × 0.075 × (0.3 + 0.7 × (1 − |2L − 1|))`, strongest in the mid-tones,
     * fading to none over the last 0.03 of L at both ends. Text takes half of it.
     */
    fun tint(colour: BackgroundColour?, lightness: Float, text: Boolean): Pair<Float, Float> {
        if (colour == null) return 0f to 0f
        val midtone = 0.3f + 0.7f * (1f - abs(2f * lightness - 1f))
        val edge = (minOf(lightness, 1f - lightness) / TINT_EDGE).coerceIn(0f, 1f)
        var chroma = strength * colour.vividness * TINT_CHROMA * midtone * edge
        if (text) chroma *= 0.5f
        return chroma to colour.hueDegrees
    }

    /** A neutral token at [lightness] tinted by the first colour (lines, and text when [text]). */
    fun neutral(lightness: Float, text: Boolean): LinearColour {
        val (chroma, hue) = tint(first, lightness, text)
        return oklch(lightness, chroma, hue)
    }

    override fun equals(other: Any?) =
        other is Background && other.colours == colours && other.strength == strength

    override fun hashCode() = colours.hashCode() * 31 + strength.hashCode()

    companion object {
        const val MAX_COLOURS = 3

        /** §4's default: one colour, 255° at vividness 0.45, strength 0.40. */
        val Default = Background(listOf(BackgroundColour(255f, 0.45f)), 0.40f)
    }
}

/**
 * A screen's fill: one colour, or with two or three background colours a gradient across it at §4's
 * 165°. On a phone the four tab screens take it (papo-compose-design §8.2).
 */
internal class ChromeFill(val stops: List<LinearColour>) {
    /** Its colour when it is one; its first stop otherwise, which contrast is measured on. */
    val first: LinearColour
        get() = stops.first()

    val gradient: Boolean
        get() = stops.size > 1

    companion object {
        const val GRADIENT_DEGREES = 165f

        fun of(background: Background, surface: (BackgroundColour?) -> LinearColour) =
            ChromeFill(
                background.colours.map { surface(it) }.ifEmpty { listOf(surface(background.first)) }
            )
    }
}

/** The tint's chroma at full strength and vividness, before the mid-tone weighting (§4). */
private const val TINT_CHROMA = 0.075f

/** How close to black or white the tint fades out, so pure black and white stay untinted. */
private const val TINT_EDGE = 0.03f
