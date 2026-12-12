// The segmented control (papo-compose-design §3): a choice of two to five values, always the full
// width, equal segments and a thumb that slides. A radio group for TalkBack. Which values it offers
// and what a choice does are the caller's.

package io.github.chriexpe.papo.compose

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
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

/** The control's height: 44, or 40 inside a pill (§3). It grows when a label takes two lines. */
internal enum class SegmentedSize(val height: Dp) {
    Standalone(44.dp),
    InPill(40.dp),
}

/** How far the thumb sits inside the well (§3). */
private val INSET = 3.dp

/**
 * A segmented control over [options], [selected] chosen. Each segment says [label]; [onSelect] is
 * called with the tapped value (also the chosen one, which does nothing).
 */
@Composable
internal fun <T> SegmentedControl(
    options: List<T>,
    selected: T,
    label: @Composable (T) -> String,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    size: SegmentedSize = SegmentedSize.Standalone,
    enabled: Boolean = true,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val motion = PapoTheme.motion
    val index = options.indexOf(selected).coerceAtLeast(0)
    val thumb by animateFloatAsState(index.toFloat(), motion.slide(), label = "segment thumb")
    Row(
        modifier
            .fillMaxWidth()
            .height(IntrinsicSize.Min)
            .heightIn(min = size.height)
            .clip(RoundedCornerShape(50))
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
                    cornerRadius = CornerRadius(height / 2),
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
                    .clip(RoundedCornerShape(50))
                    .selectable(
                        selected = chosen,
                        enabled = enabled,
                        role = Role.RadioButton,
                        onClick = { onSelect(option) },
                    )
                    .padding(horizontal = look.spaceSm, vertical = look.spaceXs),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    label(option),
                    style = look.type.bodyMedium,
                    fontWeight = if (chosen) FontWeight.SemiBold else FontWeight.Medium,
                    color = text,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                )
            }
        }
    }
}
