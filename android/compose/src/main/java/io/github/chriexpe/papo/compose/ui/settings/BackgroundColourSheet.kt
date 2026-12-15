// Settings › Appearance › Background colour (papo-compose-design §8.2; `docs/design.md` §4): up
// to three colours on the field, with add, remove and the harmony step beside it; presets as
// swatches; Colour strength and Grain. The presets and harmonies are the desktop's, in its order.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.Background
import io.github.chriexpe.papo.compose.design.BackgroundColour
import io.github.chriexpe.papo.compose.design.Theme
import io.github.chriexpe.papo.compose.design.oklch
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ColourDisc
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.PapoSlider
import io.github.chriexpe.papo.compose.ui.common.ScrollingSwatchRow
import io.github.chriexpe.papo.compose.ui.common.Swatch
import io.github.chriexpe.papo.compose.ui.common.fieldColour
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.Remove
import io.github.chriexpe.papo.compose.ui.icons.Shuffle
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.background
import io.github.chriexpe.papo.compose.ui.theme.grain
import io.github.chriexpe.papo.compose.ui.theme.setBackground
import io.github.chriexpe.papo.compose.ui.theme.setBackgroundColours
import io.github.chriexpe.papo.compose.ui.theme.setBackgroundStrength
import io.github.chriexpe.papo.compose.ui.theme.theme
import kotlin.math.abs
import kotlin.math.roundToInt

/** A ready-made background: its name, colours as (hue°, vividness), and strength. */
private class BackgroundPreset(
    val nameId: Int,
    colours: List<Pair<Float, Float>>,
    strength: Float,
) {
    val background = Background(colours.map { BackgroundColour(it.first, it.second) }, strength)
}

/**
 * The desktop's sixteen presets, in its order; one row that scrolls sideways (Christian,
 * 2026-12-12).
 */
private val PRESETS =
    listOf(
        BackgroundPreset(R.string.preset_neutral, emptyList(), 0f),
        BackgroundPreset(R.string.preset_ink, listOf(255f to 0.45f), 0.40f),
        BackgroundPreset(R.string.preset_slate, listOf(235f to 0.25f), 0.55f),
        BackgroundPreset(R.string.preset_moss, listOf(135f to 0.55f), 0.45f),
        BackgroundPreset(R.string.preset_teal, listOf(190f to 0.55f), 0.45f),
        BackgroundPreset(R.string.preset_plum, listOf(320f to 0.55f), 0.45f),
        BackgroundPreset(R.string.preset_rose, listOf(10f to 0.50f), 0.40f),
        BackgroundPreset(R.string.preset_ember, listOf(45f to 0.60f), 0.40f),
        BackgroundPreset(R.string.preset_sand, listOf(80f to 0.40f), 0.45f),
        BackgroundPreset(R.string.preset_dusk, listOf(290f to 0.55f, 20f to 0.55f), 0.50f),
        BackgroundPreset(R.string.preset_lagoon, listOf(200f to 0.60f, 150f to 0.55f), 0.50f),
        BackgroundPreset(
            R.string.preset_aurora,
            listOf(150f to 0.60f, 270f to 0.60f, 200f to 0.50f),
            0.55f,
        ),
        BackgroundPreset(R.string.preset_sunset, listOf(30f to 0.65f, 350f to 0.60f), 0.50f),
        BackgroundPreset(R.string.preset_forest, listOf(140f to 0.50f, 100f to 0.40f), 0.50f),
        BackgroundPreset(R.string.preset_mono_blue, listOf(250f to 0.85f), 0.70f),
        BackgroundPreset(R.string.preset_mono_green, listOf(135f to 0.85f), 0.70f),
    )

/**
 * The harmony step's arrangements, in the order it goes through them: the extra colours' hue
 * offsets from the first (opposite, three evenly spaced, neighbours, split opposite).
 */
private val HARMONIES =
    listOf(listOf(180f), listOf(120f, 240f), listOf(30f, -30f), listOf(150f, 210f))

/** The field's widest, and a button beside it. */
private val DISC_MAX = 240.dp
private val DISC_BUTTON = 44.dp

@Composable
internal fun BackgroundColourSheet(stopAt: Dp?, onDismiss: () -> Unit) {
    val prefs = LocalClientPreferences.current
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val background = prefs.background
    val colours = background.colours
    var picked by remember { mutableIntStateOf(0) }
    // One index for the label, the disc and the buttons, whatever the list became since.
    val selected = picked.coerceIn(0, (colours.size - 1).coerceAtLeast(0))
    var harmony by remember { mutableIntStateOf(0) }
    val chosen = colours.getOrNull(selected)
    PapoSheet(
        onDismiss = onDismiss,
        title = ui(R.string.background_colour),
        onDone = onDismiss,
        // No row blocks here: on the pill the wells and the buttons show (§4).
        rows = false,
        stopAt = stopAt,
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).testTag("background-sheet"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            Text(
                chosen?.let {
                    ui(
                        R.string.background_vivid,
                        it.hueDegrees.roundToInt(),
                        (it.vividness * 100).roundToInt(),
                    )
                } ?: ui(R.string.preset_neutral),
                style = look.type.mono,
                color = colors.textSecondary,
            )
            // The field centred in the sheet, the buttons at its end; on a narrow phone the field
            // shrinks so it never runs under them.
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val side = minOf(DISC_MAX, maxWidth - (DISC_BUTTON + look.spaceLg) * 2)
                ColourDisc(
                    colours,
                    selected,
                    onSelect = { picked = it },
                    onMove = { index, colour ->
                        // A move within the same dot writes nothing.
                        if (colours.getOrNull(index) != colour)
                            prefs.setBackgroundColours(
                                colours.mapIndexed { at, old -> if (at == index) colour else old }
                            )
                    },
                    modifier = Modifier.align(Alignment.Center).size(side),
                )
                Column(
                    Modifier.align(Alignment.CenterEnd),
                    verticalArrangement = Arrangement.spacedBy(look.spaceSm),
                ) {
                    // Each is left out where it cannot act (§1), never greyed.
                    if (colours.size < Background.MAX_COLOURS)
                        DiscButton(Icons.Outlined.Add, ui(R.string.add_colour)) {
                            val first = colours.firstOrNull()
                            val added =
                                if (first == null) Background.Default.colours.first()
                                else BackgroundColour(first.hueDegrees + 180f, first.vividness)
                            prefs.setBackgroundColours(colours + added)
                            // From Neutral the strength is 0: the new colour would not show.
                            if (background.strength == 0f)
                                prefs.setBackgroundStrength(Background.Default.strength)
                            picked = colours.size
                        }
                    if (colours.isNotEmpty())
                        DiscButton(Icons.Outlined.Remove, ui(R.string.remove_colour)) {
                            prefs.setBackgroundColours(
                                colours.filterIndexed { i, _ -> i != selected }
                            )
                            picked = (selected - 1).coerceAtLeast(0)
                        }
                    if (colours.isNotEmpty())
                        DiscButton(Icons.Outlined.Shuffle, ui(R.string.harmony)) {
                            val first = colours.first()
                            prefs.setBackgroundColours(
                                listOf(first) +
                                    HARMONIES[harmony % HARMONIES.size].map {
                                        BackgroundColour(first.hueDegrees + it, first.vividness)
                                    }
                            )
                            harmony++
                            picked = 0
                        }
                }
            }
            ScrollingSwatchRow(
                PRESETS.map { preset ->
                    val colours = preset.background.colours
                    when (colours.size) {
                        0 -> Swatch.Solid(colors.textMuted, ui(preset.nameId))
                        1 -> Swatch.Solid(fieldColour(colours.first()), ui(preset.nameId))
                        else -> Swatch.Mixed(colours.map(::fieldColour), ui(preset.nameId))
                    }
                },
                selected =
                    PRESETS.indexOfFirst { it.background.sameAs(background) }.takeIf { it >= 0 },
                onSelect = {
                    prefs.setBackground(PRESETS[it].background)
                    picked = 0
                },
            )
            val tint = chosen?.let { fieldColour(it) } ?: colors.textMuted
            PapoSlider(
                ui(R.string.colour_strength),
                background.strength,
                0f..1f,
                step = 0.05f,
                valueLabel = "${(background.strength * 100).roundToInt()} %",
                onChange = prefs::setBackgroundStrength,
                track =
                    Brush.horizontalGradient(
                        listOf(oklch(0.6f, 0f, 0f).toCompose().copy(alpha = 0.5f), tint)
                    ),
            )
            PapoSlider(
                ui(R.string.grain),
                prefs.grain,
                0f..1f,
                step = 0.05f,
                valueLabel = "${(prefs.grain * 100).roundToInt()} %",
                onChange = { prefs.set("grain", it) },
            )
            // Grain lifts OLED's true black, and the setting says so (§4).
            if (prefs.theme(isSystemInDarkTheme()) == Theme.Oled)
                SettingsNote(ui(R.string.grain_oled))
        }
    }
}

/** One of the buttons beside the field: a 44 circle on the well colour. */
@Composable
private fun DiscButton(icon: ImageVector, label: String, onClick: () -> Unit) {
    val colors = PapoTheme.colors
    IconButton(
        onClick = onClick,
        modifier = Modifier.size(DISC_BUTTON).clip(CircleShape).background(colors.well),
    ) {
        Icon(icon, label, tint = colors.textSecondary)
    }
}

/** The same colours and strength as [other], as a preset matches what is set. */
private fun Background.sameAs(other: Background): Boolean {
    if (colours.size != other.colours.size) return false
    if (colours.isEmpty()) return true
    return abs(strength - other.strength) < 0.005f &&
        colours.zip(other.colours).all { (a, b) ->
            val apart = (a.hueDegrees - b.hueDegrees).mod(360f)
            minOf(apart, 360f - apart) < 0.5f && abs(a.vividness - b.vividness) < 0.005f
        }
}
