// The swatch row (papo-compose-design §3): colour choices as bare circles spread evenly across the
// row, each in a 44 target, the chosen one ringed. Optionally a "no colour" circle first and a hue
// wheel last that opens the colour field. Which colours, and what a choice does, are the caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.design.oklch
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The circle's diameter (§3). */
private val SWATCH = 30.dp

/** Each circle's touch target. */
private val TARGET = 44.dp

/** The chosen ring's stroke and its distance from the circle (§3: 2 away). */
private val RING = 2.dp
private val RING_GAP = 2.dp

/** One choice in a [SwatchRow]. */
internal sealed interface Swatch {
    val name: String

    /** A plain colour. */
    data class Solid(val color: Color, override val name: String) : Swatch

    /** Two or three colours together (a background preset), drawn as equal slices. */
    data class Mixed(val colors: List<Color>, override val name: String) : Swatch

    /** No colour: a dashed ring. */
    data class None(override val name: String) : Swatch

    /** The hue wheel, which opens the colour field; [color] is a custom colour set there. */
    data class Custom(val color: Color?, override val name: String) : Swatch
}

/** [swatches] across the full width, the one at [selected] ringed; [onSelect] gets its index. */
@Composable
internal fun SwatchRow(
    swatches: List<Swatch>,
    selected: Int?,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    Row(
        modifier.fillMaxWidth().selectableGroup(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        swatches.forEachIndexed { index, swatch ->
            SwatchCircle(swatch, index == selected) { onSelect(index) }
        }
    }
}

/**
 * [swatches] in one row that scrolls sideways, for more than fit across: cut by the edge and fading
 * there, as a chip row is (§3). Opens with the one at [selected] in view.
 */
@Composable
internal fun ScrollingSwatchRow(
    swatches: List<Swatch>,
    selected: Int?,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val state = rememberLazyListState()
    // Two places in from the edge, so the chosen one is never the cut, faded one.
    LaunchedEffect(Unit) {
        if (selected != null) state.scrollToItem((selected - 2).coerceAtLeast(0))
    }
    LazyRow(
        modifier.fillMaxWidth().selectableGroup().scrollEdgeFade(state),
        state = state,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        items(swatches.size) { index ->
            SwatchCircle(swatches[index], index == selected) { onSelect(index) }
        }
    }
}

@Composable
private fun SwatchCircle(swatch: Swatch, chosen: Boolean, onClick: () -> Unit) {
    val colors = PapoTheme.colors
    val ring by
        animateFloatAsState(
            if (chosen) 1f else 0f,
            PapoTheme.motion.pop(),
            label = "swatch ring",
        )
    val ringColor = colors.textPrimary
    val dash = colors.lineStrong
    Box(
        Modifier.size(TARGET)
            .clip(CircleShape)
            .selectable(selected = chosen, role = Role.RadioButton, onClick = onClick)
            .semantics { contentDescription = swatch.name },
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.size(TARGET)) {
            val centre = Offset(size.width / 2, size.height / 2)
            val radius = SWATCH.toPx() / 2
            when (swatch) {
                is Swatch.Solid -> drawCircle(swatch.color, radius, centre)
                is Swatch.Mixed -> {
                    val slice = 360f / swatch.colors.size
                    swatch.colors.forEachIndexed { at, colour ->
                        drawArc(
                            colour,
                            startAngle = -90f + at * slice,
                            sweepAngle = slice,
                            useCenter = true,
                            topLeft = Offset(centre.x - radius, centre.y - radius),
                            size = Size(radius * 2, radius * 2),
                        )
                    }
                }
                is Swatch.None ->
                    drawCircle(
                        dash,
                        radius - 1.dp.toPx(),
                        centre,
                        style =
                            Stroke(
                                width = 1.5.dp.toPx(),
                                pathEffect = PathEffect.dashPathEffect(floatArrayOf(5f, 4f)),
                            ),
                    )
                is Swatch.Custom ->
                    if (swatch.color != null) drawCircle(swatch.color, radius, centre)
                    else drawCircle(Brush.sweepGradient(HUE_WHEEL, centre), radius, centre)
            }
            if (ring > 0f)
                drawCircle(
                    ringColor,
                    radius + RING_GAP.toPx() + RING.toPx() / 2,
                    centre,
                    alpha = ring,
                    style = Stroke(RING.toPx() * ring),
                )
        }
    }
}

/** The hue wheel: every 30° of OKLCH hue at a mid lightness. */
private val HUE_WHEEL: List<Color> =
    (0..12).map { step -> oklch(0.72f, 0.14f, step * 30f).toCompose() }
