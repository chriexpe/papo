// Fitting a colour to its contrast floors (`docs/design.md` §4), as the desktop's `floors` module
// does. The design's values are targets; with any accent and background colour a colour that would
// break a floor gives way as little as it must:
// - a background that carries meaning (a highlight, the selected row, a tile) and a colour drawn on
//   surfaces (a link, a role-coloured name) keep hue and chroma and move their lightness;
// - a tinted neutral surface keeps its lightness, so the steps between surfaces stay as authored,
//   and loses tint until the text on it holds.

package io.github.chriexpe.papo.compose.design

/** How far the lightness moves per step while it looks for the floors. */
private const val LIGHTNESS_STEP = 0.002f

/** How much chroma a tinted surface gives up per step. */
private const val CHROMA_STEP = 0.001f

/** The contrast a role-coloured name keeps on every surface it sits on. */
private const val ROLE_NAME_FLOOR = 4.5f

/** The contrast the focus ring keeps on every surface it is drawn on. */
private const val FOCUS_RING_FLOOR = 3f

/** The text a background must keep readable. */
internal class TextInk(
    val primary: LinearColour,
    val secondary: LinearColour,
    val muted: LinearColour,
    var link: LinearColour,
) {
    /** `text.primary` 13:1, `text.secondary` 7:1, `text.muted` 4.5:1 on [background]. */
    fun readsOn(background: LinearColour): Boolean =
        contrast(primary, background) >= 13f &&
            contrast(secondary, background) >= 7f &&
            contrast(muted, background) >= 4.5f
}

/**
 * A neutral surface at [lightness] tinted [chroma] at [hueDegrees], with as much tint as keeps
 * [text] readable on it. At no tint it is the authored grey, which holds by the untinted floors.
 */
internal fun tintedSurface(
    lightness: Float,
    chroma: Float,
    hueDegrees: Float,
    text: TextInk,
): LinearColour {
    var left = chroma
    while (true) {
        val surface = oklch(lightness, left, hueDegrees)
        if (left <= 0f || text.readsOn(surface)) return surface
        left = (left - CHROMA_STEP).coerceAtLeast(0f)
    }
}

/**
 * [background] as authored when [text] reads on it, else its lightness moved away from the text
 * until it does; [dark] says which way that is.
 */
internal fun readableBackground(
    background: LinearColour,
    dark: Boolean,
    text: TextInk,
): LinearColour {
    val (lightness, chroma, hue) = background.toOklch()
    return reachFloor(lightness, chroma, hue, if (dark) -LIGHTNESS_STEP else LIGHTNESS_STEP) {
        text.readsOn(it)
    }
}

/**
 * A link as authored when it keeps 4.5:1 on every one of [surfaces], else its lightness moved away
 * from them (lighter on dark themes) until it does.
 */
internal fun fittedLink(
    lightness: Float,
    chroma: Float,
    hueDegrees: Float,
    dark: Boolean,
    surfaces: List<LinearColour>,
): LinearColour =
    reachFloor(lightness, chroma, hueDegrees, if (dark) LIGHTNESS_STEP else -LIGHTNESS_STEP) {
        candidate ->
        surfaces.all { contrast(candidate, it) >= 4.5f }
    }

/**
 * A highlight at [hueDegrees] (§4, Highlights): from the theme's start, the lightness moves away
 * from the text until every text floor and the link's 4.5:1 hold on it.
 */
internal fun highlight(theme: Theme, hueDegrees: Float, text: TextInk): LinearColour {
    val (start, chroma) = theme.highlightStart
    return reachFloor(
        start,
        chroma,
        hueDegrees,
        if (theme.dark) -LIGHTNESS_STEP else LIGHTNESS_STEP,
    ) {
        text.readsOn(it) && contrast(text.link, it) >= 4.5f
    }
}

/**
 * The focus ring (§4): the accent's hue and chroma, its lightness eased toward [surfaces] until one
 * more step would fall under 3:1 on one of them. An accent already under 3:1 somewhere first moves
 * away from them until it holds.
 */
internal fun focusRing(
    accent: LinearColour,
    dark: Boolean,
    surfaces: List<LinearColour>,
): LinearColour {
    val (lightness, chroma, hue) = accent.toOklch()
    val holds = { ring: LinearColour -> surfaces.all { contrast(ring, it) >= FOCUS_RING_FLOOR } }
    val away = if (dark) LIGHTNESS_STEP else -LIGHTNESS_STEP
    var ring = reachFloor(lightness, chroma, hue, away, holds)
    var current = ring.toOklch().lightness
    while (true) {
        val next = current - away
        if (next !in 0f..1f) return ring
        val candidate = oklch(next, inGamut(next, chroma, hue), hue)
        if (!holds(candidate)) return ring
        ring = candidate
        current = next
    }
}

/**
 * A name in its role's colour (§4, Role colours): the role's hue and chroma, its lightness moved
 * toward the text until it keeps 4.5:1 on every one of [surfaces]. [textIsLighter] says which way
 * that is.
 */
internal fun roleName(
    role: LinearColour,
    textIsLighter: Boolean,
    surfaces: List<LinearColour>,
): LinearColour {
    val (lightness, chroma, hue) = role.toOklch()
    return reachFloor(
        lightness,
        chroma,
        hue,
        if (textIsLighter) LIGHTNESS_STEP else -LIGHTNESS_STEP,
    ) { name ->
        surfaces.all { contrast(name, it) >= ROLE_NAME_FLOOR }
    }
}

/**
 * The first colour at [hueDegrees] and (as much as sRGB holds of) [chroma] that is [readable], from
 * lightness [start] on in [step]s; the last one inside 0–1 when none is.
 */
internal fun reachFloor(
    start: Float,
    chroma: Float,
    hueDegrees: Float,
    step: Float,
    readable: (LinearColour) -> Boolean,
): LinearColour {
    var lightness = start
    while (true) {
        val colour = oklch(lightness, inGamut(lightness, chroma, hueDegrees), hueDegrees)
        val next = lightness + step
        if (readable(colour) || next !in 0f..1f) return colour
        lightness = next
    }
}

/** [chroma], or the most of it sRGB can show at this lightness and hue. */
internal fun inGamut(lightness: Float, chroma: Float, hueDegrees: Float): Float {
    var left = chroma
    val hue = Math.toRadians(hueDegrees.toDouble())
    val (sin, cos) = kotlin.math.sin(hue).toFloat() to kotlin.math.cos(hue).toFloat()
    while (left > 0f) {
        val lab = oklch(lightness, left, hueDegrees).toOklab()
        // A clamped colour comes back changed; one that fits comes back as asked.
        val fits =
            kotlin.math.abs(lab[0] - lightness) < 1e-3f &&
                kotlin.math.abs(lab[1] - left * cos) < 1e-3f &&
                kotlin.math.abs(lab[2] - left * sin) < 1e-3f
        if (fits) return left
        left -= 0.001f
    }
    return 0f
}
