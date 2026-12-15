// The segmented control (papo-compose-design §3): a choice of two to five values, always the full
// width, equal segments and a thumb that slides. A radio group for TalkBack. Which values it offers
// and what a choice does are the caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/**
 * How many lines a short label in a fixed width may take: two when it has a space to wrap at, else
 * one, so a large text size shrinks a single word (with the label's auto size) and never breaks it
 * mid-word.
 */
internal fun labelLines(label: String): Int = if (' ' in label.trim()) 2 else 1

/** The control's height: 44, or 40 inside a pill (§3). It grows when a label takes two lines. */
internal enum class SegmentedSize(val height: Dp) {
    Standalone(44.dp),
    InPill(40.dp),
}

/** How far the thumb sits inside the well (§3). */
private val INSET = 3.dp

/**
 * A segmented control over [options], [selected] chosen; null chooses none (values that differ,
 * such as channels with different modes), and the thumb hides. Each segment says [label];
 * [onSelect] is called with the tapped value.
 */
@Composable
internal fun <T> SegmentedControl(
    options: List<T>,
    selected: T?,
    label: @Composable (T) -> String,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    size: SegmentedSize = SegmentedSize.Standalone,
    enabled: Boolean = true,
    leading: (@Composable (T) -> Unit)? = null,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val motion = PapoTheme.motion
    val index = options.indexOf(selected)
    val thumb by
        animateFloatAsState(
            index.coerceAtLeast(0).toFloat(),
            motion.slide(),
            label = "segment thumb",
        )
    val thumbShown by
        animateFloatAsState(if (index >= 0) 1f else 0f, motion.fade(), label = "segment thumb fade")
    Row(
        modifier
            .fillMaxWidth()
            .height(IntrinsicSize.Min)
            .heightIn(min = size.height)
            .clip(look.pillShape)
            .background(colors.well)
            .drawBehind {
                // The thumb, concentric with the well (§5, nested corners).
                val inset = INSET.toPx()
                val width = (this.size.width - inset * 2) / options.size
                val height = this.size.height - inset * 2
                drawRoundRect(
                    colors.accentSoft,
                    topLeft = Offset(inset + width * thumb, inset),
                    size = Size(width, height),
                    cornerRadius = CornerRadius(look.pillCorner(this.size.height) - inset),
                    alpha = thumbShown,
                )
            }
            .padding(INSET)
            .selectableGroup(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        options.forEachIndexed { position, option ->
            val chosen = position == index
            val text by
                animateColorAsState(
                    if (chosen) colors.link else colors.textSecondary,
                    motion.fade(),
                    label = "segment text",
                )
            Box(
                Modifier.weight(1f)
                    .fillMaxHeight()
                    .clip(look.insidePill(INSET))
                    .selectable(
                        selected = chosen,
                        enabled = enabled,
                        role = Role.RadioButton,
                        onClick = { onSelect(option) },
                    )
                    .padding(horizontal = look.spaceSm, vertical = look.spaceXs),
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
                ) {
                    leading?.invoke(option)
                    // At large text a label wraps to two lines and, rather than break a word,
                    // shrinks no further than three quarters of its size.
                    val words = label(option)
                    BasicText(
                        words,
                        style =
                            look.type.bodyMedium.copy(
                                color = text,
                                fontWeight = if (chosen) FontWeight.SemiBold else FontWeight.Medium,
                                textAlign = TextAlign.Center,
                            ),
                        maxLines = labelLines(words),
                        autoSize =
                            TextAutoSize.StepBased(
                                // Four segments with a long word ("Comfortable") at the largest
                                // text size need this much room.
                                minFontSize = look.type.bodyMedium.fontSize * 0.5f,
                                maxFontSize = look.type.bodyMedium.fontSize,
                            ),
                    )
                }
            }
        }
    }
}
