// Colour arithmetic for the design tokens: linear sRGB with straight alpha, OKLab and OKLCH
// conversions, sRGB transfer, WCAG contrast and the mixes the tokens are built from.
//
// Owns the numbers only, in `Float`, the same operations as Rune's `Color` (which the desktop's
// `design` module uses), so both clients compute the same colours. Which colours are tokens is
// `Palette`'s; Compose sees them only through [LinearColour.toCompose].

package io.github.chriexpe.papo.compose.design

import androidx.compose.ui.graphics.Color
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cbrt
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sin

/** A colour in linear sRGB, each channel 0–1, with straight alpha. */
internal data class LinearColour(val r: Float, val g: Float, val b: Float, val a: Float = 1f) {
    /** This colour at opacity [alpha]. */
    fun alpha(alpha: Float) = copy(a = alpha.coerceIn(0f, 1f))

    /** OKLab lightness, a and b. */
    fun toOklab(): FloatArray {
        val l = cbrt(0.41222147f * r + 0.53633255f * g + 0.051445995f * b)
        val m = cbrt(0.2119035f * r + 0.6806995f * g + 0.10739696f * b)
        val s = cbrt(0.08830246f * r + 0.28171885f * g + 0.6299787f * b)
        return floatArrayOf(
            0.21045426f * l + 0.7936178f * m - 0.004072047f * s,
            1.9779985f * l - 2.4285922f * m + 0.4505937f * s,
            0.025904037f * l + 0.78277177f * m - 0.80867577f * s,
        )
    }

    /** OKLCH lightness, chroma and hue in degrees (0–360). */
    fun toOklch(): Oklch {
        val (lightness, a, b) = toOklab()
        return Oklch(lightness, hypot(a, b), degrees(atan2(b, a)).mod(360f))
    }

    /** WCAG relative luminance; the channels are already linear. */
    val luminance: Float
        get() = 0.2126f * r + 0.7152f * g + 0.0722f * b

    /** The Compose colour, in sRGB. */
    fun toCompose(): Color = Color(srgbEncode(r), srgbEncode(g), srgbEncode(b), a)

    companion object {
        val BLACK = LinearColour(0f, 0f, 0f)
        val WHITE = LinearColour(1f, 1f, 1f)

        /** OKLab to linear sRGB, each channel clamped to 0–1 as Rune does. */
        fun fromOklab(lightness: Float, a: Float, b: Float, alpha: Float = 1f): LinearColour {
            val l = (lightness + 0.39633778f * a + 0.21580376f * b).let { it * it * it }
            val m = (lightness - 0.105561346f * a - 0.06385417f * b).let { it * it * it }
            val s = (lightness - 0.08948418f * a - 1.2914855f * b).let { it * it * it }
            return LinearColour(
                (4.0767417f * l - 3.3077116f * m + 0.23096994f * s).coerceIn(0f, 1f),
                (-1.268438f * l + 2.6097574f * m - 0.34131938f * s).coerceIn(0f, 1f),
                (-0.0041960863f * l - 0.7034186f * m + 1.7076147f * s).coerceIn(0f, 1f),
                alpha.coerceIn(0f, 1f),
            )
        }

        /** An 8-bit sRGB `#RRGGBB` value, as stored by older settings. */
        fun fromSrgb8(rgb: Int): LinearColour =
            LinearColour(
                srgbDecode(((rgb shr 16) and 0xFF) / 255f),
                srgbDecode(((rgb shr 8) and 0xFF) / 255f),
                srgbDecode((rgb and 0xFF) / 255f),
            )
    }
}

/** A colour as OKLCH: lightness 0–1, chroma, hue in degrees. */
internal data class Oklch(val lightness: Float, val chroma: Float, val hueDegrees: Float)

/** OKLCH to linear sRGB; a colour sRGB cannot hold is clamped per channel, as Rune's `oklch`. */
internal fun oklch(lightness: Float, chroma: Float, hueDegrees: Float): LinearColour {
    val hue = radians(hueDegrees)
    return LinearColour.fromOklab(lightness, chroma * cos(hue), chroma * sin(hue))
}

/** sRGB transfer, decode: an sRGB channel to linear light. */
internal fun srgbDecode(c: Float): Float =
    if (c <= 0.04045f) c / 12.92f else ((c + 0.055f) / 1.055f).pow(2.4f)

/** sRGB transfer, encode: a linear channel to sRGB. */
internal fun srgbEncode(c: Float): Float =
    if (c <= 0.0031308f) c * 12.92f else 1.055f * c.pow(1f / 2.4f) - 0.055f

/** WCAG 2 contrast ratio between two opaque colours. */
internal fun contrast(a: LinearColour, b: LinearColour): Float {
    val (la, lb) = a.luminance to b.luminance
    return (max(la, lb) + 0.05f) / (minOf(la, lb) + 0.05f)
}

/**
 * [share] of the way from [base] to [tint] in OKLab, so the mix keeps close to the base's perceived
 * lightness and the text on it stays readable.
 */
internal fun mixOklab(base: LinearColour, tint: LinearColour, share: Float): LinearColour {
    val from = base.toOklab()
    val to = tint.toOklab()
    return LinearColour.fromOklab(
        from[0] + (to[0] - from[0]) * share,
        from[1] + (to[1] - from[1]) * share,
        from[2] + (to[2] - from[2]) * share,
        base.a + (tint.a - base.a) * share,
    )
}

/** [share] of the way from [base] to [tint] in linear light. */
internal fun mixLinear(base: LinearColour, tint: LinearColour, share: Float) =
    LinearColour(
        base.r + (tint.r - base.r) * share,
        base.g + (tint.g - base.g) * share,
        base.b + (tint.b - base.b) * share,
        base.a,
    )

/** Black or white, whichever contrasts more with [background]. */
internal fun textOn(background: LinearColour): LinearColour =
    if (contrast(LinearColour.BLACK, background) >= contrast(LinearColour.WHITE, background))
        LinearColour.BLACK
    else LinearColour.WHITE

/**
 * The least opaque colour that, drawn over [base], gives exactly [target] (`docs/design.md` §5,
 * highlights on glass are tints). Compose blends in sRGB, so it is solved there; a target equal to
 * its base is a transparent tint.
 */
internal fun tintOver(base: LinearColour, target: LinearColour): LinearColour {
    val from = floatArrayOf(srgbEncode(base.r), srgbEncode(base.g), srgbEncode(base.b))
    val to = floatArrayOf(srgbEncode(target.r), srgbEncode(target.g), srgbEncode(target.b))
    var alpha = 0f
    for (channel in 0..2) {
        val needed =
            if (to[channel] > from[channel])
                (to[channel] - from[channel]) / max(1f - from[channel], Float.MIN_VALUE)
            else (from[channel] - to[channel]) / max(from[channel], Float.MIN_VALUE)
        alpha = max(alpha, needed)
    }
    alpha = alpha.coerceIn(0f, 1f)
    if (alpha <= EPSILON) return target.alpha(0f)
    val channel = { index: Int ->
        srgbDecode((from[index] + (to[index] - from[index]) / alpha).coerceIn(0f, 1f))
    }
    return LinearColour(channel(0), channel(1), channel(2), alpha)
}

private const val EPSILON = 1.1920929e-7f

private fun radians(degrees: Float) = (degrees * PI / 180.0).toFloat()

private fun degrees(radians: Float) = (radians * 180.0 / PI).toFloat()
