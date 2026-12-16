package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import com.papo.sdk.generated.FfiTimelineItem
import io.github.chriexpe.papo.compose.ui.messages.messageId
import io.github.chriexpe.papo.compose.ui.messages.newestFirst
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive

/**
 * Places the list for the viewport's [phase] once the window's rows allow it: the saved place (or
 * the newest) when restoring, a jump's message brought fully into view, or the newest message on
 * the way back to it. Each step reports to the viewport reducer through [dispatch].
 *
 * Keyed strictly on [window] and [phase] (never on `rows.size`) so history pagination or live
 * arrivals cannot cancel an ongoing scroll animation. Cancellation from supersession or channel
 * change rethrows cleanly without claiming settlement; user scroll interruption releases the lock
 * without falsely claiming `following = true`.
 */
@Composable
internal fun PositionRows(
    window: ConversationWindow?,
    rows: List<FfiTimelineItem>,
    list: LazyListState,
    phase: ViewportPhase,
    restoreAnchor: String?,
    restoreOffsetPx: Int,
    windowOpen: Boolean,
    live: Boolean,
    nearBottom: () -> Boolean,
    dispatch: (ViewportEvent) -> Unit,
    onLanded: (String) -> Unit,
) {
    val currentRows by rememberUpdatedState(rows)
    val currentRestoreAnchor by rememberUpdatedState(restoreAnchor)
    val currentRestoreOffsetPx by rememberUpdatedState(restoreOffsetPx)
    val currentWindowOpen by rememberUpdatedState(windowOpen)
    val currentLive by rememberUpdatedState(live)
    val currentNearBottom by rememberUpdatedState(nearBottom)
    val currentDispatch by rememberUpdatedState(dispatch)
    val currentOnLanded by rememberUpdatedState(onLanded)

    LaunchedEffect(window, phase) {
        window ?: return@LaunchedEffect
        when (phase) {
            ViewportPhase.Restoring -> {
                val anchor = currentRestoreAnchor
                if (anchor != null) {
                    val targetIndex = snapshotFlow {
                        val r = currentRows
                        val index = r.indexOfMessageNewestFirst(anchor)
                        when {
                            index != null -> index
                            // The saved message is not in this window: start at the newest.
                            r.isNotEmpty() && currentWindowOpen -> -1
                            else -> null
                        }
                    }
                        .filterNotNull()
                        .first()
                    if (targetIndex >= 0) list.scrollToItem(targetIndex, currentRestoreOffsetPx)
                    else list.scrollToItem(0)
                } else {
                    snapshotFlow { currentRows.isNotEmpty() || currentWindowOpen }
                        .filter { it }
                        .first()
                    list.scrollToItem(0)
                }
                withFrameNanos {}
                currentDispatch(ViewportEvent.Restored(currentNearBottom() && currentLive))
            }
            is ViewportPhase.Navigating -> {
                val index = snapshotFlow {
                    currentRows.indexOfMessageNewestFirst(phase.target)
                }
                    .filterNotNull()
                    .first()
                try {
                    animateToMessage(list, index)
                    // If newer rows arrived mid-animation and shifted the target out of view,
                    // settle once more on its updated index so navigation intent is preserved.
                    val settledIndex = currentRows.indexOfMessageNewestFirst(phase.target)
                    if (settledIndex != null && settledIndex != index) {
                        val visible =
                            list.layoutInfo.visibleItemsInfo.any { it.index == settledIndex }
                        if (!visible) animateToMessage(list, settledIndex)
                    }
                } catch (cancellation: CancellationException) {
                    if (!currentCoroutineContext().isActive) throw cancellation
                    currentDispatch(
                        ViewportEvent.Interrupted(phase.serial, currentNearBottom() && currentLive)
                    )
                    return@LaunchedEffect
                }
                currentDispatch(ViewportEvent.Positioned(phase.serial))
                currentOnLanded(phase.target)
            }
            ViewportPhase.ReturningToLatest -> {
                snapshotFlow { currentLive && currentRows.isNotEmpty() }.filter { it }.first()
                withFrameNanos {}
                try {
                    var attempts = 0
                    while (attempts < MAX_LATEST_SETTLE_ATTEMPTS) {
                        list.animateScrollToItem(0)
                        if (
                            list.firstVisibleItemIndex == 0 &&
                                list.firstVisibleItemScrollOffset == 0
                        )
                            break
                        attempts++
                    }
                } catch (cancellation: CancellationException) {
                    if (!currentCoroutineContext().isActive) throw cancellation
                    currentDispatch(
                        ViewportEvent.LatestInterrupted(currentNearBottom() && currentLive)
                    )
                    return@LaunchedEffect
                }
                currentDispatch(ViewportEvent.Settled)
            }
            is ViewportPhase.Free -> {}
        }
    }
}

private const val MAX_LATEST_SETTLE_ATTEMPTS = 3

private fun List<FfiTimelineItem>.indexOfMessageNewestFirst(id: String): Int? =
    (0 until size).firstOrNull { newestFirst(it).messageId() == id }

private suspend fun animateToMessage(list: LazyListState, index: Int) {
    val layout = list.layoutInfo
    val available =
        (layout.viewportSize.height - layout.beforeContentPadding - layout.afterContentPadding)
            .coerceAtLeast(1)
    val item = layout.visibleItemsInfo.firstOrNull { it.index == index }
    if (item == null) list.animateScrollToItem(index, -available / 3)
    else if (item.size <= available) {
        val distance =
            when {
                item.offset < 0 -> item.offset
                item.offset + item.size > available -> item.offset + item.size - available
                else -> 0
            }
        if (distance != 0) list.animateScrollBy(distance.toFloat())
    }
}
