// Settings › Appearance (papo-compose-design §8.2, at parity with the desktop): a pinned preview,
// then Colour (Theme, Background colour, Accent), Messages (Message spacing, whose sheet holds
// Group consecutive messages: one control, Christian 2026-12-12) and Shape and type (the sheet, Use
// the system font, and the Glass panels slider in its row, as on the desktop: Christian,
// 2026-12-16). A choice or the other adjustments open a sheet that stops under the preview; the
// preview stays in view either way, so a change shows as it happens. Every value is this device's
// (`DeviceLook`); the sheets are `AppearanceSheets` and `BackgroundColourSheet`.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.Accent
import io.github.chriexpe.papo.compose.design.Background
import io.github.chriexpe.papo.compose.design.Theme
import io.github.chriexpe.papo.compose.design.oklch
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSlider
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.Swatch
import io.github.chriexpe.papo.compose.ui.common.SwatchRow
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.server.labelId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.ThemeChoice
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.background
import io.github.chriexpe.papo.compose.ui.theme.scale
import io.github.chriexpe.papo.compose.ui.theme.setAccent
import io.github.chriexpe.papo.compose.ui.theme.systemFont
import io.github.chriexpe.papo.compose.ui.theme.theme
import io.github.chriexpe.papo.compose.ui.theme.themeChoice
import kotlin.math.roundToInt

/** The sheets the page opens, one at a time. */
private enum class AppearanceSheet {
    Theme,
    Background,
    Spacing,
    Shape,
}

/** A swatch's touch target (§3), for fitting the accents beside the row's name. */
private val SWATCH_TARGET = 44.dp

/** Room the Accent row keeps for its name beside the swatches. */
private val ACCENT_NAME = 88.dp

@Composable
internal fun AppearanceSettings(onBack: () -> Unit) {
    val prefs = LocalClientPreferences.current
    val colors = PapoTheme.colors
    var sheet by remember { mutableStateOf<AppearanceSheet?>(null) }
    SettingsPage(
        ui(R.string.appearance),
        onBack,
        Modifier.testTag("appearance-settings"),
        scope = ui(R.string.scope_device),
        preview = {
            AccountMessagePreview(
                prefs.messageAppearance,
                showAvatars = prefs.avatars,
                showTimestamps = prefs.timestamps,
                modifier =
                    Modifier.clip(RoundedCornerShape(PapoTheme.look.blockOuter))
                        .background(colors.surfaceContent),
            )
        },
        sheetOpen = sheet != null,
    ) { previewBottom ->
        RowGroup(label = ui(R.string.colour_group)) {
            row {
                SettingRow(
                    ui(R.string.theme),
                    end = RowEnd.Choice(prefs.themeChoice.label),
                    target = "theme",
                    onClick = { sheet = AppearanceSheet.Theme },
                )
            }
            row {
                SettingRow(
                    ui(R.string.background_colour),
                    end = RowEnd.Opens(backgroundValue(prefs.background)),
                    target = "background",
                    onClick = { sheet = AppearanceSheet.Background },
                )
            }
            row { AccentRow() }
        }
        RowGroup(label = ui(R.string.messages_group)) {
            row {
                SettingRow(
                    ui(R.string.message_density),
                    end = RowEnd.Choice(ui(prefs.messageAppearance.density.labelId)),
                    target = "message-density",
                    onClick = { sheet = AppearanceSheet.Spacing },
                )
            }
        }
        RowGroup(label = ui(R.string.shape_and_type)) {
            row {
                SettingRow(
                    ui(R.string.shape_and_type),
                    end =
                        RowEnd.Choice(
                            prefs.scale.preset?.let { ui(it.labelId) } ?: ui(R.string.preset_custom)
                        ),
                    target = "shape",
                    onClick = { sheet = AppearanceSheet.Shape },
                )
            }
            row {
                SettingRow(
                    ui(R.string.use_system_font),
                    summary = ui(R.string.use_system_font_sub),
                    end = RowEnd.Switch(prefs.systemFont) { prefs.set("system-font", it) },
                    target = "system-font",
                )
            }
            row {
                PapoSlider(
                    ui(R.string.glass),
                    prefs.scale.glass,
                    0f..1f,
                    step = 0.05f,
                    valueLabel = percent(prefs.scale.glass),
                    onChange = { prefs.set("glass-level", it) },
                    sliderRow("glass"),
                    summary = ui(R.string.glass_sub),
                )
            }
        }
        val close = { sheet = null }
        when (sheet) {
            AppearanceSheet.Theme -> ThemeSheet(previewBottom, close)
            AppearanceSheet.Background -> BackgroundColourSheet(previewBottom, close)
            AppearanceSheet.Spacing -> MessageSpacingSheet(previewBottom, close)
            AppearanceSheet.Shape -> ShapeSheet(previewBottom, close)
            null -> {}
        }
    }
}

/**
 * Accent: six swatches in the row beside its name (§8.2), or under it when the row is too narrow
 * for both, so every swatch keeps its 44 target.
 */
@Composable
private fun AccentRow() {
    val prefs = LocalClientPreferences.current
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val swatches =
        Accent.entries.map { Swatch.Solid(accentSwatch(it, colors.dark), ui(it.labelId)) }
    val chosen = Accent.entries.indexOf(prefs.accent)
    val choose = { index: Int -> prefs.setAccent(Accent.entries[index]) }
    BoxWithConstraints(
        Modifier.fillMaxWidth()
            .clip(rowShape())
            .background(colors.surfaceTile)
            .then(settingTarget("accent"))
            .heightIn(min = 56.dp)
            .padding(horizontal = look.spaceLg, vertical = look.spaceXs)
    ) {
        val name =
            @Composable {
                Text(ui(R.string.accent), style = look.type.bodyMedium, color = colors.textPrimary)
            }
        if (maxWidth >= ACCENT_NAME + SWATCH_TARGET * Accent.entries.size)
            Row(
                Modifier.fillMaxWidth().heightIn(min = 48.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) { name() }
                SwatchRow(
                    swatches,
                    chosen,
                    choose,
                    Modifier.width(SWATCH_TARGET * Accent.entries.size),
                )
            }
        else
            Column(
                Modifier.padding(vertical = look.spaceSm),
                verticalArrangement = Arrangement.spacedBy(look.spaceXs),
            ) {
                name()
                SwatchRow(swatches, chosen, choose)
            }
    }
}

/** An accent's swatch: its hue at §4's chroma and the theme's accent lightness. */
private fun accentSwatch(accent: Accent, dark: Boolean) =
    oklch(if (dark) 0.70f else 0.555f, 0.18f, accent.hueDegrees).toCompose()

/** The Background colour row's value: the first colour's hue and the strength, or Neutral. */
private fun backgroundValue(background: Background): String {
    val first = background.first ?: return ui(R.string.preset_neutral)
    return ui(
        R.string.background_value,
        first.hueDegrees.roundToInt(),
        (background.strength * 100).roundToInt(),
    )
}

/** A theme's name, as its tile and the Theme row show it. */
internal val Theme.labelId: Int
    get() =
        when (this) {
            Theme.Graphite -> R.string.theme_graphite
            Theme.Oled -> R.string.theme_oled
            Theme.Light -> R.string.theme_light
            Theme.SoftLight -> R.string.theme_soft_light
        }

/** An accent's name, as its swatch says it. */
internal val Accent.labelId: Int
    get() =
        when (this) {
            Accent.Blue -> R.string.accent_blue
            Accent.Indigo -> R.string.accent_indigo
            Accent.Teal -> R.string.accent_teal
            Accent.Green -> R.string.accent_green
            Accent.Pink -> R.string.accent_pink
            Accent.Orange -> R.string.accent_orange
        }

/** The Theme row's value: the theme, or Follow the system. */
internal val ThemeChoice.label: String
    get() =
        when (this) {
            ThemeChoice.FollowSystem -> ui(R.string.theme_follow)
            is ThemeChoice.Fixed -> ui(theme.labelId)
        }
