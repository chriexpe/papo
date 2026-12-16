// The slider (papo-compose-design §3): the setting's name with its value in mono at the end, an
// optional line under the name, then a 28-tall track on the well colour (or the caller's brush)
// with a ring thumb in `text.primary`. It lives in a sheet under the preview, or in a page's row
// (Voice and video, Appearance's Glass panels). Owns the drawing, the drag and TalkBack's adjust
// action; what the value means and where it is stored are the caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlin.math.roundToInt

/** The track's height and the thumb's diameter (§3). */
private val TRACK = 28.dp

/** The thumb ring's stroke. */
private val RING = 3.dp

/**
 * A slider named [title] over [range], showing [value] as [valueLabel], with [summary] under the
 * name when given. Values snap to [step]. [onChange] gets each new value while the thumb moves
 * (only when it changed), so the caller writes only the setting that moved. [track] replaces the
 * well colour (Colour strength's fade).
 */
@Composable
internal fun PapoSlider(
    title: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    step: Float,
    valueLabel: String,
    onChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    track: Brush? = null,
    summary: String? = null,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val current by rememberUpdatedState(value)
    val change by rememberUpdatedState(onChange)
    fun snapped(raw: Float): Float {
        val steps = ((raw - range.start) / step).roundToInt()
        return (range.start + steps * step).coerceIn(range)
    }
    fun move(raw: Float) {
        val next = snapped(raw)
        if (next != current) change(next)
    }
    val span = range.endInclusive - range.start
    Column(
        modifier.fillMaxWidth().semantics(mergeDescendants = true) {
            stateDescription = valueLabel
            progressBarRangeInfo =
                ProgressBarRangeInfo(value, range, steps = (span / step).roundToInt() - 1)
            setProgress { target ->
                move(target)
                true
            }
        },
        verticalArrangement = Arrangement.spacedBy(look.spaceSm),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(title, style = look.type.bodyMedium, color = colors.textPrimary)
                if (summary != null)
                    Text(summary, style = look.type.small, color = colors.textMuted)
            }
            Text(valueLabel, style = look.type.mono, color = colors.textSecondary)
        }
        BoxWithConstraints(
            Modifier.fillMaxWidth()
                .height(TRACK)
                .clip(look.pillShape)
                .background(track ?: SolidColor(colors.well))
                // The thumb follows the finger from the down event on, so a drag never pulls
                // the sheet it sits in; positions are the track's own, even as it moves.
                .pointerInput(range, step) {
                    val thumb = TRACK.toPx()
                    fun valueAt(x: Float): Float {
                        val share = ((x - thumb / 2) / (size.width - thumb)).coerceIn(0f, 1f)
                        return range.start + share * span
                    }
                    awaitEachGesture {
                        val down = awaitFirstDown()
                        down.consume()
                        move(valueAt(down.position.x))
                        while (true) {
                            val event = awaitPointerEvent()
                            val drag = event.changes.firstOrNull { it.id == down.id } ?: break
                            if (!drag.pressed) break
                            drag.consume()
                            move(valueAt(drag.position.x))
                        }
                    }
                }
        ) {
            val share = if (span > 0f) ((value - range.start) / span).coerceIn(0f, 1f) else 0f
            Box(
                Modifier.offset(x = (maxWidth - TRACK) * share)
                    .size(TRACK)
                    .border(RING, colors.textPrimary, CircleShape)
            )
        }
    }
}
