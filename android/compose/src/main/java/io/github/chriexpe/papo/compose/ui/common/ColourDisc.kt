// The colour field on a phone (papo-compose-design §8.2): a disc of dots where the angle is the hue
// and the distance from the centre is how vivid, with a handle per colour. Drag on it and the
// chosen
// handle follows; a press near another handle chooses that one. TalkBack adjusts the chosen colour
// with actions. Owns the drawing and the gesture; what the colours are for is the caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.BackgroundColour
import io.github.chriexpe.papo.compose.design.oklch
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/** Dots across the disc's diameter. */
private const val DOTS_ACROSS = 13

/** The lightness and the most chroma a dot or a handle is drawn at. */
private const val DOT_LIGHTNESS = 0.72f
private const val DOT_CHROMA = 0.15f

/** How far TalkBack's actions move the chosen colour. */
private const val HUE_STEP = 15f
private const val VIVID_STEP = 0.1f

/** A colour as it shows on the field: its hue at the field's lightness, as vivid as it is. */
internal fun fieldColour(colour: BackgroundColour): Color =
    oklch(DOT_LIGHTNESS, DOT_CHROMA * colour.vividness, colour.hueDegrees).toCompose()

/**
 * The field with [colours] as handles, the one at [selected] chosen. [onSelect] chooses another;
 * [onMove] gets the chosen one's new place as the finger moves.
 */
@Composable
internal fun ColourDisc(
    colours: List<BackgroundColour>,
    selected: Int,
    onSelect: (Int) -> Unit,
    onMove: (Int, BackgroundColour) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = PapoTheme.colors
    val current by rememberUpdatedState(colours)
    val chosen by rememberUpdatedState(selected)
    val select by rememberUpdatedState(onSelect)
    val move by rememberUpdatedState(onMove)
    val dots = remember { fieldDots() }
    val picked = colours.getOrNull(selected)
    fun nudge(hue: Float, vivid: Float): Boolean {
        val colour = picked ?: return false
        move(
            selected,
            BackgroundColour(
                (colour.hueDegrees + hue).mod(360f),
                (colour.vividness + vivid).coerceIn(0f, 1f),
            ),
        )
        return true
    }
    Canvas(
        modifier
            .aspectRatio(1f)
            .semantics {
                contentDescription = ui(R.string.colour_field)
                picked?.let {
                    stateDescription =
                        ui(
                            R.string.background_vivid,
                            it.hueDegrees.roundToInt(),
                            (it.vividness * 100).roundToInt(),
                        )
                }
                customActions =
                    listOfNotNull(
                        // The other colours are reached one after another.
                        if (colours.size > 1)
                            CustomAccessibilityAction(ui(R.string.next_colour)) {
                                select((selected + 1) % colours.size)
                                true
                            }
                        else null,
                        CustomAccessibilityAction(ui(R.string.hue_forward)) { nudge(HUE_STEP, 0f) },
                        CustomAccessibilityAction(ui(R.string.hue_back)) { nudge(-HUE_STEP, 0f) },
                        CustomAccessibilityAction(ui(R.string.more_vivid)) {
                            nudge(0f, VIVID_STEP)
                        },
                        CustomAccessibilityAction(ui(R.string.less_vivid)) {
                            nudge(0f, -VIVID_STEP)
                        },
                    )
            }
            // The handle follows from the down event on, so a drag never pulls the sheet.
            .pointerInput(Unit) {
                val reach = 28.dp.toPx()
                awaitEachGesture {
                    val down = awaitFirstDown()
                    down.consume()
                    val radius = size.width / 2f
                    val centre = Offset(radius, radius)
                    // A press near another handle takes that colour; elsewhere the chosen one
                    // jumps to the finger. The gesture keeps the index it started with.
                    var index = chosen
                    val near =
                        current.indices.minByOrNull {
                            (handleAt(current[it], centre, radius) - down.position).getDistance()
                        }
                    if (
                        near != null &&
                            (handleAt(current[near], centre, radius) - down.position)
                                .getDistance() < reach
                    ) {
                        if (near != index) select(near)
                        index = near
                    }
                    if (current.getOrNull(index) == null) return@awaitEachGesture
                    move(index, colourAt(down.position, centre, radius))
                    while (true) {
                        val event = awaitPointerEvent()
                        val drag = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!drag.pressed) break
                        drag.consume()
                        move(index, colourAt(drag.position, centre, radius))
                    }
                }
            }
    ) {
        val radius = size.minDimension / 2f
        val centre = Offset(radius, radius)
        val dot = radius / DOTS_ACROSS * 0.38f
        dots.forEach { (spot, colour) ->
            drawCircle(colour, dot, centre + spot * radius)
        }
        colours.forEachIndexed { index, colour ->
            val at = handleAt(colour, centre, radius)
            val big = index == selected
            val side = (if (big) 13.dp else 9.dp).toPx()
            drawCircle(fieldColour(colour), side, at)
            drawCircle(
                colors.textPrimary,
                side,
                at,
                style = Stroke((if (big) 3.dp else 2.dp).toPx()),
            )
        }
    }
}

/** The dots: each spot on the unit disc with the colour its place means. */
private fun fieldDots(): List<Pair<Offset, Color>> {
    val step = 2f / (DOTS_ACROSS - 1)
    return buildList {
        for (row in 0 until DOTS_ACROSS) for (column in 0 until DOTS_ACROSS) {
            val spot = Offset(-1f + column * step, -1f + row * step)
            if (spot.getDistance() <= 1.001f) add(spot to fieldColour(colourOf(spot)))
        }
    }
}

/** The colour at a spot of the unit disc: the angle is the hue, the distance how vivid. */
private fun colourOf(spot: Offset): BackgroundColour {
    val hue = Math.toDegrees(atan2(-spot.y, spot.x).toDouble()).toFloat().mod(360f)
    return BackgroundColour(hue, spot.getDistance().coerceAtMost(1f))
}

/** The colour under a point of the drawn disc, clamped to its edge. */
private fun colourAt(point: Offset, centre: Offset, radius: Float): BackgroundColour =
    colourOf((point - centre) / radius)

/** Where a colour's handle sits on the drawn disc. */
private fun handleAt(colour: BackgroundColour, centre: Offset, radius: Float): Offset {
    val angle = Math.toRadians(colour.hueDegrees.toDouble())
    val reach = colour.vividness * radius
    return Offset(
        centre.x + (cos(angle) * reach).toFloat(),
        centre.y - (sin(angle) * reach).toFloat(),
    )
}
