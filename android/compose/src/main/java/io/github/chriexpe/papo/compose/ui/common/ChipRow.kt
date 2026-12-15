// The scrolling chip row (papo-compose-design §3): filters with no fixed count in one row that
// scrolls off the edge and never wraps, fading where it is cut so the cut says there is more.
// Capsule chips; a chip that opens a choice ends in ⌄. What a chip filters is the caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.ExpandMore
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** A chip's height: 40, or 36 in a picker (§3); its touch target is 44 either way. */
internal enum class ChipSize(val height: Dp) {
    Standalone(40.dp),
    InPicker(36.dp),
}

/** How wide the fade at the row's cut edge is. */
private val FADE = 32.dp

/** The touch target a chip sits in (§3). */
private val TARGET = 44.dp

/** One row of chips that scrolls sideways; [content] adds them with [ChipRowScope.chip]. */
@Composable
internal fun ChipRow(
    modifier: Modifier = Modifier,
    contentPadding: PaddingValues = PaddingValues(horizontal = PapoTheme.look.spaceLg),
    content: ChipRowScope.() -> Unit,
) {
    val state = rememberLazyListState()
    LazyRow(
        modifier.heightIn(min = TARGET).scrollEdgeFade(state),
        state = state,
        contentPadding = contentPadding,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        ChipRowScope(this).content()
    }
}

/**
 * Fades the edges [state] can still scroll past, so the item cut by the edge reads as continuing
 * (§3). Shared by every row that scrolls sideways.
 */
internal fun Modifier.scrollEdgeFade(state: LazyListState): Modifier = graphicsLayer {
    compositingStrategy = CompositingStrategy.Offscreen
}
    .drawWithContent {
        drawContent()
        val fade = FADE.toPx()
        if (state.canScrollForward)
            drawRect(
                Brush.horizontalGradient(
                    listOf(Color.Black, Color.Transparent),
                    startX = size.width - fade,
                    endX = size.width,
                ),
                blendMode = BlendMode.DstIn,
            )
        if (state.canScrollBackward)
            drawRect(
                Brush.horizontalGradient(
                    listOf(Color.Transparent, Color.Black),
                    startX = 0f,
                    endX = fade,
                ),
                blendMode = BlendMode.DstIn,
            )
    }

/** Adds chips to a [ChipRow]. */
internal class ChipRowScope(private val list: LazyListScope) {
    /**
     * A chip saying [label]: on when [selected]; [opensChoice] ends it in ⌄ for a chip that opens a
     * choice rather than toggling. [onClick] does either.
     */
    fun chip(
        key: Any,
        label: @Composable () -> String,
        selected: Boolean,
        onClick: () -> Unit,
        opensChoice: Boolean = false,
        size: ChipSize = ChipSize.Standalone,
        leading: (@Composable () -> Unit)? = null,
    ) {
        list.item(key) { Chip(label(), selected, onClick, opensChoice, size, leading) }
    }
}

@Composable
private fun Chip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    opensChoice: Boolean,
    size: ChipSize,
    leading: (@Composable () -> Unit)?,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val motion = PapoTheme.motion
    val fill by
        animateColorAsState(
            if (selected) colors.accentSoft else Color.Transparent,
            motion.fade(),
            label = "chip fill",
        )
    val text by
        animateColorAsState(
            if (selected) colors.link else colors.textSecondary,
            motion.fade(),
            label = "chip text",
        )
    val shape = look.pillShape
    Box(
        Modifier.heightIn(min = TARGET)
            .toggleable(
                value = selected,
                role = if (opensChoice) Role.DropdownList else Role.Checkbox,
                onValueChange = { onClick() },
            ),
        contentAlignment = Alignment.Center,
    ) {
        Row(
            Modifier.height(size.height)
                .clip(shape)
                .background(fill)
                .border(
                    BorderStroke(1.dp, if (selected) Color.Transparent else colors.linePill),
                    shape,
                )
                .padding(horizontal = look.spaceLg),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
        ) {
            leading?.invoke()
            Text(label, style = look.type.bodyMedium, color = text, maxLines = 1)
            if (opensChoice)
                Icon(Icons.Outlined.ExpandMore, null, Modifier.size(16.dp), tint = text)
        }
    }
}
