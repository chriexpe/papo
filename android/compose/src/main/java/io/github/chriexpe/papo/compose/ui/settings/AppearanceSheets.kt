// The Appearance page's sheets for a choice or an adjustment (papo-compose-design §8.2): Theme
// (four
// tiles and Follow the system), Message spacing, and Shape and type (the starting points and the
// sliders). Each stops under the page's preview and saves as it changes; only the setting that
// moved
// is written. Background colour has its own file.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.Palette
import io.github.chriexpe.papo.compose.design.Preset
import io.github.chriexpe.papo.compose.design.Scale
import io.github.chriexpe.papo.compose.design.Theme
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.PapoSlider
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.server.labelId
import io.github.chriexpe.papo.compose.ui.theme.MessageDensity
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.ThemeChoice
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.nightTheme
import io.github.chriexpe.papo.compose.ui.theme.paletteSpec
import io.github.chriexpe.papo.compose.ui.theme.scale
import io.github.chriexpe.papo.compose.ui.theme.setNightTheme
import io.github.chriexpe.papo.compose.ui.theme.setScale
import io.github.chriexpe.papo.compose.ui.theme.setThemeChoice
import io.github.chriexpe.papo.compose.ui.theme.theme
import io.github.chriexpe.papo.compose.ui.theme.themeChoice
import java.util.Locale
import kotlin.math.roundToInt

/** The themes in the tiles' order (§8.2). */
private val THEMES = listOf(Theme.Graphite, Theme.Oled, Theme.Light, Theme.SoftLight)

/** Message spacing's choices, densest first (§8.2). */
private val SPACINGS =
    listOf(
        MessageDensity.ExtraCompact,
        MessageDensity.Compact,
        MessageDensity.Normal,
        MessageDensity.Comfortable,
    )

/** A theme tile's height. */
private val TILE_HEIGHT = 72.dp

/** The chosen tile's ring and its distance from the tile (as a chosen swatch's, §3). */
private val RING = 2.dp

/**
 * Theme: Graphite, OLED, Light and Soft light as tiles drawn in their own colours, then Follow the
 * system. While it follows the system, Light and the dark theme for the night are both ringed, and
 * a dark tile picks the night's theme; a light tile stops following.
 */
@Composable
internal fun ThemeSheet(stopAt: Dp?, onDismiss: () -> Unit) {
    val prefs = LocalClientPreferences.current
    val look = PapoTheme.look
    val systemDark = isSystemInDarkTheme()
    val following = prefs.themeChoice == ThemeChoice.FollowSystem
    val shown = prefs.theme(systemDark)
    fun chosen(theme: Theme) =
        if (following) theme == Theme.Light || theme == prefs.nightTheme else theme == shown
    fun pick(theme: Theme) {
        if (following && theme.dark) prefs.setNightTheme(theme)
        else prefs.setThemeChoice(ThemeChoice.Fixed(theme))
    }
    PapoSheet(
        onDismiss = onDismiss,
        title = ui(R.string.theme),
        onDone = onDismiss,
        rows = true,
        stopAt = stopAt,
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).testTag("theme-sheet"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            THEMES.chunked(2).forEach { pair ->
                Row(horizontalArrangement = Arrangement.spacedBy(look.spaceMd)) {
                    pair.forEach { theme ->
                        ThemeTile(theme, chosen(theme), Modifier.weight(1f)) { pick(theme) }
                    }
                }
            }
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.theme_follow),
                        summary = ui(R.string.theme_follow_sub),
                        end =
                            RowEnd.Switch(following) { on ->
                                if (on) {
                                    // The dark theme in use becomes the night's.
                                    if (shown.dark) prefs.setNightTheme(shown)
                                    prefs.setThemeChoice(ThemeChoice.FollowSystem)
                                } else prefs.setThemeChoice(ThemeChoice.Fixed(shown))
                            },
                    )
                }
            }
        }
    }
}

/** A theme drawn small in its own colours: its list surface, a pill with text, and its name. */
@Composable
private fun ThemeTile(theme: Theme, chosen: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val prefs = LocalClientPreferences.current
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val spec = prefs.paletteSpec(systemDark = theme.dark).copy(theme = theme)
    val palette = remember(spec) { Palette.of(spec) }
    val corner = look.blockOuter
    Column(
        modifier.selectable(chosen, role = Role.RadioButton, onClick = onClick),
        verticalArrangement = Arrangement.spacedBy(look.spaceXs),
    ) {
        Box(
            Modifier.fillMaxWidth()
                .border(
                    RING,
                    if (chosen) colors.textPrimary else colors.surfacePanel,
                    RoundedCornerShape(corner + RING * 2),
                )
                .padding(RING * 2)
                .height(TILE_HEIGHT)
                // A hairline, since a theme's surface can be the panel's own colour.
                .border(1.dp, colors.lineSubtle, RoundedCornerShape(corner))
                .clip(RoundedCornerShape(corner))
                .background(palette.surfaceSidebar.toCompose())
                .padding(look.spaceMd)
        ) {
            Row(
                Modifier.fillMaxWidth()
                    .clip(RoundedCornerShape(look.pillCorner(36.dp)))
                    .background(palette.surfacePill.toCompose())
                    .padding(horizontal = look.spaceMd, vertical = look.spaceSm),
                horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
            ) {
                Box(Modifier.size(20.dp).clip(CircleShape).background(palette.accent.toCompose()))
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Box(
                        Modifier.width(56.dp)
                            .height(6.dp)
                            .clip(CircleShape)
                            .background(palette.textPrimary.toCompose())
                    )
                    Box(
                        Modifier.width(36.dp)
                            .height(6.dp)
                            .clip(CircleShape)
                            .background(palette.textMuted.toCompose())
                    )
                }
            }
        }
        Text(
            ui(theme.labelId),
            Modifier.fillMaxWidth(),
            style = look.type.smallMedium,
            color = if (chosen) colors.textPrimary else colors.textSecondary,
            textAlign = TextAlign.Center,
        )
    }
}

/**
 * Message spacing: Extra compact · Compact · Normal · Comfortable, Group consecutive messages, and
 * Stack messages, shown only when messages have no avatars (Extra compact, or Show avatars off).
 */
@Composable
internal fun MessageSpacingSheet(stopAt: Dp?, onDismiss: () -> Unit) {
    val prefs = LocalClientPreferences.current
    val look = PapoTheme.look
    val appearance = prefs.messageAppearance
    val withoutAvatars = appearance.density == MessageDensity.ExtraCompact || !prefs.avatars
    PapoSheet(
        onDismiss = onDismiss,
        title = ui(R.string.message_density),
        onDone = onDismiss,
        rows = true,
        stopAt = stopAt,
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).testTag("spacing-sheet"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            SegmentedControl(
                SPACINGS,
                appearance.density,
                label = { ui(it.labelId) },
                onSelect = prefs::setMessageDensity,
            )
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.message_grouping),
                        summary = ui(R.string.message_grouping_description),
                        end = RowEnd.Switch(appearance.grouped) { prefs.setMessageGrouping(it) },
                    )
                }
                if (withoutAvatars)
                    row {
                        SettingRow(
                            ui(R.string.extra_compact_stack),
                            summary = ui(R.string.stack_without_avatars),
                            end = RowEnd.Switch(appearance.stacked) { prefs.setMessageStacked(it) },
                        )
                    }
            }
        }
    }
}

/**
 * Shape and type: the starting points (Compact · Balanced · Airy), then Text size, Roundness,
 * Spacing and Glass. A starting point sets the sliders; a moved slider makes it Custom, so no
 * segment is chosen. Each slider writes only its own setting.
 */
@Composable
internal fun ShapeSheet(stopAt: Dp?, onDismiss: () -> Unit) {
    val prefs = LocalClientPreferences.current
    val look = PapoTheme.look
    val scale = prefs.scale
    PapoSheet(
        onDismiss = onDismiss,
        title = ui(R.string.shape_and_type),
        onDone = onDismiss,
        // No row blocks here: on the pill the wells under the controls show (§4).
        rows = false,
        stopAt = stopAt,
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).testTag("shape-sheet"),
            verticalArrangement = Arrangement.spacedBy(look.spaceLg),
        ) {
            SegmentedControl(
                Preset.entries,
                scale.preset,
                label = { ui(it.labelId) },
                onSelect = { prefs.setScale(it.applied(scale.glass)) },
            )
            PapoSlider(
                ui(R.string.account_text_size),
                scale.textSp,
                Scale.TEXT_RANGE,
                step = 0.5f,
                valueLabel = textSizeLabel(scale.textSp),
                onChange = { prefs.set("text-size", it) },
            )
            PapoSlider(
                ui(R.string.roundness),
                scale.roundness,
                Scale.ROUNDNESS_RANGE,
                step = 0.05f,
                valueLabel = percent(scale.roundness),
                onChange = { prefs.set("roundness", it) },
            )
            PapoSlider(
                ui(R.string.spacing),
                scale.spacing,
                Scale.SPACING_RANGE,
                step = 0.01f,
                valueLabel = percent(scale.spacing),
                onChange = { prefs.set("spacing", it) },
            )
            PapoSlider(
                ui(R.string.glass),
                scale.glass,
                0f..1f,
                step = 0.05f,
                valueLabel = percent(scale.glass),
                onChange = { prefs.set("glass-level", it) },
            )
        }
    }
}

/** A text size in sp, without a trailing ".0". */
private fun textSizeLabel(sp: Float): String =
    if (sp % 1f == 0f) "${sp.roundToInt()} sp" else String.format(Locale.ROOT, "%.1f sp", sp)

/** A multiplier or share as a whole percentage. */
private fun percent(value: Float): String = "${(value * 100).roundToInt()} %"
