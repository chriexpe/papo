// The colour tokens of `docs/design.md` §4 as the phone uses them: the four themes' neutrals tinted
// by the background colour, the accent and its mixes, feedback, presence and call colours, and the
// message highlights, each fitted to its contrast floors (`Floors`). Built once per settings value;
// the Compose theme reads it through `PapoTheme`.
//
// Ported from the desktop's `design::colour`. The desktop's rail, chrome gradient on side panes and
// code ink are left out: a phone draws neither.

package io.github.chriexpe.papo.compose.design

/** Every accent's OKLCH chroma. */
private const val ACCENT_CHROMA = 0.18f
private const val TEXT_SELECTION_ALPHA = 0.3f
private const val LINK_CHROMA = 0.15f
private const val MENTION_HUE = 25f
private const val MENTION_CHROMA = 0.20f
private const val DANGER_CHROMA = 0.11f
private const val SUCCESS_HUE = 150f
private const val SUCCESS_CHROMA = 0.09f
private const val WARNING_CHROMA = 0.09f
private const val SCRIM_ALPHA = 0.5f

/** OLED's selected row mixes into this lightness, since a mix into black shows nothing. */
private const val OLED_SELECTED_BASE_LIGHTNESS = 0.139f

/** A colour authored as OKLCH at one lightness on dark themes and another on light ones. */
private class Authored(val hue: Float, val chroma: Float, val dark: Float, val light: Float) {
    /** At the theme's lightness; only the chroma is lowered where sRGB cannot hold it. */
    fun on(dark: Boolean): LinearColour {
        val lightness = if (dark) this.dark else light
        return oklch(lightness, inGamut(lightness, chroma, hue), hue)
    }
}

private val PRESENCE_ONLINE = Authored(150f, 0.17f, 0.72f, 0.57f)
private val PRESENCE_AWAY = Authored(82f, 0.15f, 0.78f, 0.59f)

/** The default hues of the message highlights (`docs/design.md` §4, Highlights). */
internal object HighlightHues {
    /** A message that mentions you: amber. */
    const val MENTION = 75f
    /** A reply to one of your messages: teal. */
    const val REPLY = 196f
}

/** What a palette is made from: the Appearance settings, the system's preference applied. */
internal data class PaletteSpec(
    val theme: Theme = Theme.Graphite,
    val accent: Accent = Accent.Blue,
    val background: Background = Background.Default,
    /** The hue of a message that mentions you directly. */
    val mentionHue: Float = HighlightHues.MENTION,
    /** The hue of a message that mentions one of your roles. */
    val roleMentionHue: Float = HighlightHues.MENTION,
    /** The hue of a reply to one of your messages. */
    val replyHue: Float = HighlightHues.REPLY,
)

/** A theme's colours, ready to draw with. */
internal class Palette(
    val theme: Theme,
    /** The four tab screens: one colour, or a gradient with two or three background colours. */
    val chromeFill: ChromeFill,
    /** Lists (channels, people, settings pages): `chromeFill`'s first colour. */
    val surfaceSidebar: LinearColour,
    /** A conversation. */
    val surfaceContent: LinearColour,
    /** Floating pills, sheets without row blocks, menus. */
    val surfacePill: LinearColour,
    val surfaceHover: LinearColour,
    /** A row or button pressed on a pill or a surface grown from one. */
    val surfacePillHover: LinearColour,
    /** The chosen row in a list on a pill. */
    val surfacePillSelected: LinearColour,
    /** The selected or active row: the accent mixed into the sidebar. */
    val surfaceSelected: LinearColour,
    /** Code blocks, and the well under segmented controls, sliders and search fields. */
    val surfaceCode: LinearColour,
    /** A settings row block. */
    val surfaceTile: LinearColour,
    /** A settings page, or a sheet that holds row blocks, behind its tiles. */
    val surfacePanel: LinearColour,
    val lineSubtle: LinearColour,
    val lineStrong: LinearColour,
    val linePill: LinearColour,
    val textPrimary: LinearColour,
    val textSecondary: LinearColour,
    val textMuted: LinearColour,
    val accent: LinearColour,
    val accentOn: LinearColour,
    /** `accent.soft`: the chosen segment, an active chip, a mention's chip. */
    val accentSoft: LinearColour,
    val textSelection: LinearColour,
    val link: LinearColour,
    val danger: LinearColour,
    val dangerOn: LinearColour,
    /**
     * Off where you expect on (a muted mic, sound off; papo-compose-design §7.5): §4's highlight
     * rule at the danger hue, so it reads as a wash and every text floor holds on it.
     */
    val dangerWash: LinearColour,
    val warning: LinearColour,
    val success: LinearColour,
    /** Mention badges. */
    val mention: LinearColour,
    val mentionOn: LinearColour,
    val highlightMention: LinearColour,
    val highlightRoleMention: LinearColour,
    val highlightReply: LinearColour,
    val focusRing: LinearColour,
    val presenceOnline: LinearColour,
    val presenceAway: LinearColour,
    val presenceBusy: LinearColour,
    val presenceOffline: LinearColour,
    val callSpeaking: LinearColour,
    val searchMatch: LinearColour,
    val scrim: LinearColour,
    /** An issue's or pull request's state on a link card (papo-link-cards-design §4.4). */
    val cardStates: CardStates,
) {
    val dark: Boolean
        get() = theme.dark

    /** A role's colour as a name drawn on this palette's surfaces (§4, Role colours). */
    fun roleName(role: LinearColour): LinearColour =
        roleName(
            role,
            textIsLighter = textPrimary.toOklab()[0] > surfaceSidebar.toOklab()[0],
            surfaces =
                listOf(
                    surfaceSidebar,
                    surfaceHover,
                    surfaceContent,
                    surfaceSelected,
                    highlightMention,
                ),
        )

    companion object {
        /** The design's values as targets, each fitted to its floors. */
        fun of(spec: PaletteSpec): Palette {
            val theme = spec.theme
            val background = spec.background
            val lightness = theme.lightness
            val dark = theme.dark
            fun pick(dark: Float, light: Float) = if (theme.dark) dark else light
            val accentHue = spec.accent.hueDegrees
            val accent = oklch(pick(0.70f, 0.555f), ACCENT_CHROMA, accentHue)
            val danger = oklch(pick(0.74f, 0.52f), DANGER_CHROMA, MENTION_HUE)
            val mention = oklch(pick(0.66f, 0.60f), MENTION_CHROMA, MENTION_HUE)
            val linkLightness = pick(0.76f, 0.50f)
            val text =
                TextInk(
                    primary = background.neutral(lightness.textPrimary, text = true),
                    secondary = background.neutral(lightness.textSecondary, text = true),
                    muted = background.neutral(lightness.textMuted, text = true),
                    // Fitted below, once the surfaces it sits on are known.
                    link = oklch(linkLightness, LINK_CHROMA, accentHue),
                )
            fun surfaceWith(colour: BackgroundColour?, at: Float): LinearColour {
                val (chroma, hue) = background.tint(colour, at, text = false)
                return tintedSurface(at, chroma, hue, text)
            }
            fun surface(at: Float) = surfaceWith(background.first, at)
            fun neutral(at: Float) = background.neutral(at, text = false)

            val chromeFill = ChromeFill.of(background) { surfaceWith(it, lightness.surfaceSidebar) }
            val sidebar = chromeFill.first
            val content = surface(lightness.surfaceContent)
            val code = surface(lightness.surfaceCode)
            val pill = surface(lightness.surfacePill)
            val hover = surface(lightness.surfaceHover)
            val pillHover = surface(lightness.surfacePillHover)
            val selectedBase =
                if (theme == Theme.Oled) neutral(OLED_SELECTED_BASE_LIGHTNESS) else sidebar
            val selected =
                readableBackground(
                    mixOklab(selectedBase, accent, pick(0.10f, 0.09f)),
                    dark,
                    text,
                )
            // On every theme the blocks take the pill and the panel the sidebar. The desktop's
            // light rule (blocks on the pill, mixed 3.5 % toward the text) all but vanished on a
            // phone sheet, so light themes follow the dark rule here (Christian, 2026-12-12).
            val tile = pill
            val panel = sidebar
            val pillSelected =
                readableBackground(
                    atLightnessOf(mixOklab(pill, accent, pick(0.14f, 0.12f)), pillHover),
                    dark,
                    text,
                )
            val accentSoft = mixOklab(content, accent, pick(0.20f, 0.12f))
            text.link =
                fittedLink(
                    linkLightness,
                    LINK_CHROMA,
                    accentHue,
                    dark,
                    // The desktop's surfaces, so both clients fit the same link.
                    listOf(content, pill, hover, sidebar, code, selected, accentSoft),
                )
            val (warningLightness, warningHue) = if (dark) 0.82f to 80f else 0.50f to 65f
            val success = oklch(pick(0.76f, 0.50f), SUCCESS_CHROMA, SUCCESS_HUE)
            // The phone's surfaces a ring is drawn on: the desktop's, with the settings tile in
            // place of the rail it has no use for.
            val surfacesWithRings =
                listOf(content, pill, sidebar, hover, selected, pillHover, pillSelected, tile)
            return Palette(
                theme = theme,
                chromeFill = chromeFill,
                surfaceSidebar = sidebar,
                surfaceContent = content,
                surfacePill = pill,
                surfaceHover = hover,
                surfacePillHover = pillHover,
                surfacePillSelected = pillSelected,
                surfaceSelected = selected,
                surfaceCode = code,
                surfaceTile = tile,
                surfacePanel = panel,
                lineSubtle = neutral(lightness.lineSubtle),
                lineStrong = neutral(lightness.lineStrong),
                linePill = neutral(lightness.linePill),
                textPrimary = text.primary,
                textSecondary = text.secondary,
                textMuted = text.muted,
                accent = accent,
                accentOn = textOn(accent),
                accentSoft = accentSoft,
                textSelection = accent.alpha(TEXT_SELECTION_ALPHA),
                link = text.link,
                danger = danger,
                dangerOn = textOn(danger),
                dangerWash = highlight(theme, MENTION_HUE, text),
                warning = oklch(warningLightness, WARNING_CHROMA, warningHue),
                success = success,
                mention = mention,
                mentionOn = LinearColour.WHITE,
                highlightMention = highlight(theme, spec.mentionHue, text),
                highlightRoleMention = highlight(theme, spec.roleMentionHue, text),
                highlightReply = highlight(theme, spec.replyHue, text),
                focusRing = focusRing(accent, dark, surfacesWithRings),
                presenceOnline = PRESENCE_ONLINE.on(dark),
                presenceAway = PRESENCE_AWAY.on(dark),
                presenceBusy = mention,
                presenceOffline = text.muted,
                callSpeaking = PRESENCE_ONLINE.on(dark),
                searchMatch = PRESENCE_AWAY.on(dark),
                scrim = LinearColour.BLACK.alpha(SCRIM_ALPHA),
                // The message list: the design's `surface.content`, and the sidebar the phone's
                // conversation is drawn on.
                cardStates =
                    CardStates.of(dark, success, danger, text.muted, listOf(content, sidebar)),
            )
        }
    }
}

/** [tint]'s hue and chroma at [step]'s lightness, the chroma as far as sRGB shows it there. */
private fun atLightnessOf(tint: LinearColour, step: LinearColour): LinearColour {
    val (_, chroma, hue) = tint.toOklch()
    val lightness = step.toOklab()[0]
    return oklch(lightness, inGamut(lightness, chroma, hue), hue)
}
