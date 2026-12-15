// The Appearance settings as this device stores them, read into the design's values: the theme,
// accent, background colours, Shape and type, glass, the system font and the highlight hues. Every
// one is the device's, never synced (Christian, 2026-12-10 and 2026-12-12). Keys written before the
// Compose design keep their meaning: `theme` System/Dark/Light, `glass` on/off, `ui-density`,
// `message-font`, and the highlight colours stored as `#RRGGBB`.

package io.github.chriexpe.papo.compose.ui.theme

import io.github.chriexpe.papo.compose.design.Accent
import io.github.chriexpe.papo.compose.design.Background
import io.github.chriexpe.papo.compose.design.BackgroundColour
import io.github.chriexpe.papo.compose.design.HighlightHues
import io.github.chriexpe.papo.compose.design.LinearColour
import io.github.chriexpe.papo.compose.design.PaletteSpec
import io.github.chriexpe.papo.compose.design.Scale
import io.github.chriexpe.papo.compose.design.TYPE_BODY_SP
import io.github.chriexpe.papo.compose.design.Theme
import io.github.chriexpe.papo.compose.session.ClientPreferences
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.key
import org.json.JSONArray

/** The Theme row's choice: a theme, or following the system with a dark theme for the night. */
internal sealed interface ThemeChoice {
    data class Fixed(val theme: Theme) : ThemeChoice

    data object FollowSystem : ThemeChoice
}

internal val ClientPreferences.themeChoice: ThemeChoice
    get() =
        when (string("theme", "System")) {
            "System" -> ThemeChoice.FollowSystem
            // "Dark" is what the old Dark choice wrote.
            "Dark",
            "Graphite" -> ThemeChoice.Fixed(Theme.Graphite)
            "OLED" -> ThemeChoice.Fixed(Theme.Oled)
            "Light" -> ThemeChoice.Fixed(Theme.Light)
            "SoftLight" -> ThemeChoice.Fixed(Theme.SoftLight)
            else -> ThemeChoice.FollowSystem
        }

internal fun ClientPreferences.setThemeChoice(choice: ThemeChoice) =
    set(
        "theme",
        when (choice) {
            ThemeChoice.FollowSystem -> "System"
            is ThemeChoice.Fixed ->
                when (choice.theme) {
                    Theme.Graphite -> "Graphite"
                    Theme.Oled -> "OLED"
                    Theme.Light -> "Light"
                    Theme.SoftLight -> "SoftLight"
                }
        },
    )

/** The dark theme Follow the system uses at night: Graphite unless OLED was chosen. */
internal val ClientPreferences.nightTheme: Theme
    get() = if (string("theme-night") == "OLED") Theme.Oled else Theme.Graphite

internal fun ClientPreferences.setNightTheme(theme: Theme) =
    set("theme-night", if (theme == Theme.Oled) "OLED" else "Graphite")

/** The theme to draw with now. */
internal fun ClientPreferences.theme(systemDark: Boolean): Theme =
    when (val choice = themeChoice) {
        is ThemeChoice.Fixed -> choice.theme
        ThemeChoice.FollowSystem -> Theme.followingSystem(systemDark, nightTheme)
    }

internal val ClientPreferences.accent: Accent
    get() = Accent.entries.firstOrNull { it.name == string("accent") } ?: Accent.Blue

internal fun ClientPreferences.setAccent(accent: Accent) = set("accent", accent.name)

/** The background colours, as `[[hue, vividness], …]`, and their strength. */
internal val ClientPreferences.background: Background
    get() {
        val stored = string("background-colours")
        val colours =
            if (stored.isEmpty()) Background.Default.colours
            else
                runCatching {
                        val items = JSONArray(stored)
                        (0 until items.length()).map {
                            val pair = items.getJSONArray(it)
                            BackgroundColour(
                                pair.getDouble(0).toFloat(),
                                pair.getDouble(1).toFloat(),
                            )
                        }
                    }
                    .getOrDefault(Background.Default.colours)
        return Background(colours, float("background-strength") ?: Background.Default.strength)
    }

/** A preset or a harmony: the colours and their strength together. */
internal fun ClientPreferences.setBackground(background: Background) {
    setBackgroundColours(background.colours)
    setBackgroundStrength(background.strength)
}

/** The colours alone, as a drag on the field moves them. */
internal fun ClientPreferences.setBackgroundColours(colours: List<BackgroundColour>) {
    val items = JSONArray()
    colours.forEach {
        items.put(JSONArray().put(it.hueDegrees.toDouble()).put(it.vividness.toDouble()))
    }
    set("background-colours", items.toString())
}

internal fun ClientPreferences.setBackgroundStrength(strength: Float) =
    set("background-strength", strength)

/** Grain, 0–1 (`docs/design.md` §4). */
internal val ClientPreferences.grain: Float
    get() = float("grain") ?: 0f

/**
 * Shape and type. Before the sliders existed the device stored a text-size step and a spacing step;
 * until a slider is moved, they give the starting values.
 */
internal val ClientPreferences.scale: Scale
    get() {
        val legacyText =
            TYPE_BODY_SP *
                AccountFontSize.from(string("message-font", AccountFontSize.Normal.value)).scale
        val (legacySpacing, legacyRoundness) =
            when (uiDensity) {
                UiDensity.Compact -> 0.88f to 0.75f
                UiDensity.Normal -> 1f to 1f
                UiDensity.Comfortable -> 1.15f to 1.30f
            }
        val legacyGlass = if (glass) 0.5f else 0f
        return Scale(
            textSp = (float("text-size") ?: legacyText).coerceIn(Scale.TEXT_RANGE),
            spacing = (float("spacing") ?: legacySpacing).coerceIn(Scale.SPACING_RANGE),
            roundness = (float("roundness") ?: legacyRoundness).coerceIn(Scale.ROUNDNESS_RANGE),
            glass = (float("glass-level") ?: legacyGlass).coerceIn(0f, 1f),
        )
    }

internal fun ClientPreferences.setScale(scale: Scale) {
    set("text-size", scale.textSp)
    set("spacing", scale.spacing)
    set("roundness", scale.roundness)
    set("glass-level", scale.glass)
}

internal val ClientPreferences.systemFont: Boolean
    get() = boolean("system-font", false)

/** A highlight colour stored as `#RRGGBB`, as the hue §4's highlight rule takes. */
private fun ClientPreferences.highlightHue(key: String, fallback: Float): Float {
    val stored = string(key)
    if (stored.isEmpty()) return fallback
    return runCatching {
            LinearColour.fromSrgb8(android.graphics.Color.parseColor(stored)).toOklch().hueDegrees
        }
        .getOrDefault(fallback)
}

/** The hue of Android's earlier role-mention default, `#A78BFA`. */
private val ROLE_MENTION_HUE = LinearColour.fromSrgb8(0xA78BFA).toOklch().hueDegrees

/** What the palette is made from on this device, [systemDark] applied. */
internal fun ClientPreferences.paletteSpec(systemDark: Boolean) =
    PaletteSpec(
        theme = theme(systemDark),
        accent = accent,
        background = background,
        mentionHue = highlightHue("highlight-direct", HighlightHues.MENTION),
        // design.md has no role-mention highlight; Android's own default was #A78BFA (violet).
        roleMentionHue = highlightHue("highlight-role", ROLE_MENTION_HUE),
        replyHue = highlightHue("highlight-reply", HighlightHues.REPLY),
    )
