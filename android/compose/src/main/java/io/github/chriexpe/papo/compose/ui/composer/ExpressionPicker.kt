// The composer's one picker for emoji and GIFs (papo-compose-design §5; `docs/design.md` §16.1),
// and the Emoji tab alone in a sheet for a reaction's More emoji. The picker grows from the
// composer, as wide as it and one gap above it; the composer's Emoji and GIF buttons are its tabs.
// It opens at a peek height and grows to the room above the composer when dragged up, scrolled
// up, or when its search takes the keyboard. The tabs' contents are `EmojiTab`'s and `GifTab`'s.

package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.constrainHeight
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiReactionEmoji
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.PickerHeightState
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlin.math.min
import kotlin.math.roundToInt

/** The picker's tabs: the composer's Emoji and GIF buttons. */
internal enum class PickerTab {
    Emoji,
    Gif,
}

/** The picker's height before it grows. */
private val PEEK = 300.dp

/** The share of the room above the composer the grown picker takes. */
private const val GROWN_SHARE = 0.88f

/** A drag released faster than this, in px/s, settles the way it went. */
private const val FLING_PX_S = 250f

/** Resize in measurement: drag/spring pixels do not invalidate the surrounding composition. */
internal fun Modifier.emojiPickerHeight(heightPx: () -> Float): Modifier =
    layout { measurable, constraints ->
        val height = constraints.constrainHeight(heightPx().roundToInt())
        val child = measurable.measure(constraints.copy(minHeight = height, maxHeight = height))
        layout(child.width, child.height) { child.placeRelative(0, 0) }
    }

/**
 * Closes the picker on a press between [below] and [above] (px from this layout's top): the
 * conversation outside the panel, under the header. The press is only watched, never taken, so the
 * timeline still scrolls and its rows still answer (§16.1: a press outside closes it).
 */
internal fun Modifier.closePickerOutside(
    open: Boolean,
    above: () -> Float,
    below: () -> Float,
    onClose: () -> Unit,
): Modifier =
    if (!open) this
    else
        pointerInput(Unit) {
            awaitEachGesture {
                val down =
                    awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                val y = down.position.y
                if (y > below() && y < above()) onClose()
            }
        }

/** A picked emoji as composer text: a server emoji's :name:, or the glyph. */
internal fun FfiReactionEmoji.composerToken(scope: AccountScope): String =
    when (this) {
        is FfiReactionEmoji.Custom -> scope.emojis[emojiId]?.let { ":${it.name}:" }.orEmpty()
        is FfiReactionEmoji.Unicode -> glyph
    }

/**
 * The picker on [tab], over the conversation and above the composer; [modifier] gives it the room
 * between the header and the composer. A pick of an emoji keeps it open; a GIF's is the caller's.
 */
@Composable
internal fun ExpressionPicker(
    scope: AccountScope,
    tab: PickerTab,
    onPickEmoji: (FfiReactionEmoji) -> Unit,
    onPickGif: (PickedGif) -> Unit,
    onDetail: (String) -> Unit,
    modifier: Modifier = Modifier,
    /** Where the panel's top edge is in the window, as it moves. */
    onPanelTop: (Float) -> Unit = {},
) {
    val look = PapoTheme.look
    val motion = PapoTheme.motion
    BoxWithConstraints(modifier, contentAlignment = Alignment.BottomCenter) {
        val density = LocalDensity.current
        val roomPx = with(density) { maxHeight.toPx() }
        // During the keyboard's animation, never demand more than the room above the composer.
        val grownPx = (roomPx * GROWN_SHARE).coerceAtLeast(1f)
        val peekPx = min(with(density) { PEEK.toPx() }, grownPx)
        var grown by remember { mutableStateOf(false) }
        var searching by remember { mutableStateOf(false) }
        // One height owner per open picker: a bound change updates its target, never resets it.
        val height = remember { PickerHeightState(peekPx) }
        val target = if (grown || searching) grownPx else peekPx
        LaunchedEffect(height, target, height.dragging) { height.animateTo(target, motion.grow()) }
        val drag = rememberDraggableState { delta -> height.dragBy(delta, peekPx, grownPx) }
        // A swipe up inside the grid grows the picker before it scrolls; at the grid's top a
        // swipe down shrinks it again.
        val nestedScroll =
            remember(searching) {
                object : NestedScrollConnection {
                    override fun onPreScroll(
                        available: Offset,
                        source: NestedScrollSource,
                    ): Offset {
                        if (
                            source == NestedScrollSource.UserInput &&
                                !searching &&
                                !grown &&
                                available.y < 0f
                        ) {
                            grown = true
                            return Offset(0f, available.y)
                        }
                        return Offset.Zero
                    }

                    override fun onPostScroll(
                        consumed: Offset,
                        available: Offset,
                        source: NestedScrollSource,
                    ): Offset {
                        if (
                            source == NestedScrollSource.UserInput &&
                                !searching &&
                                grown &&
                                available.y > 0f
                        ) {
                            grown = false
                            return Offset(0f, available.y)
                        }
                        return Offset.Zero
                    }
                }
            }
        GlassPill(
            Modifier.fillMaxWidth()
                .emojiPickerHeight {
                    val pixels = height.value
                    if (height.dragging) pixels.coerceIn(peekPx, grownPx) else pixels
                }
                .nestedScroll(nestedScroll)
                .onGloballyPositioned { onPanelTop(it.boundsInRoot().top) }
                .testTag("expression-picker"),
            shape = RoundedCornerShape(look.blockOuter),
        ) {
            Column {
                // The grabber's touch target is 44 tall, though it draws a 4 dp bar.
                Box(
                    Modifier.fillMaxWidth()
                        .height(44.dp)
                        .draggable(
                            state = drag,
                            orientation = Orientation.Vertical,
                            enabled = !searching,
                            onDragStarted = { height.startDrag(peekPx, grownPx) },
                            onDragStopped = { velocity ->
                                val released = height.stopDrag(peekPx, grownPx)
                                grown =
                                    velocity < -FLING_PX_S ||
                                        (velocity < FLING_PX_S &&
                                            released > (peekPx + grownPx) / 2f)
                            },
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(
                        Modifier.width(36.dp)
                            .height(4.dp)
                            .background(PapoTheme.colors.lineStrong, RoundedCornerShape(2.dp))
                    )
                }
                val grow = { searching = true }
                when (tab) {
                    PickerTab.Emoji ->
                        EmojiTab(
                            scope,
                            showFavorites = true,
                            onPick = onPickEmoji,
                            onDetail = onDetail,
                            modifier = Modifier.weight(1f),
                            onSearchFocus = grow,
                        )
                    PickerTab.Gif ->
                        GifTab(scope, onPickGif, Modifier.weight(1f), onSearchFocus = grow)
                }
            }
        }
    }
}

/** More emoji for a reaction: the Emoji tab alone, in a sheet; a pick reacts and closes. */
@Composable
internal fun ReactionEmojiSheet(
    scope: AccountScope,
    onDismiss: () -> Unit,
    onPick: (FfiReactionEmoji) -> Unit,
) {
    var detail by remember(scope) { mutableStateOf<String?>(null) }
    val window = LocalConfiguration.current.screenHeightDp.dp
    PapoSheet(onDismiss = { if (detail == null) onDismiss() }) {
        EmojiTab(
            scope,
            showFavorites = false,
            onPick = onPick,
            onDetail = { detail = it },
            modifier = Modifier.fillMaxWidth().height(window * 0.7f),
        )
    }
    detail?.let { id -> EmojiDetails(scope, id, onDismiss = { detail = null }) }
}
