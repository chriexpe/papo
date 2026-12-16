package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiTimelineCatchUp
import com.papo.sdk.generated.FfiTimelineItem
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.LocalReduceMotion
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.messages.messageId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop

/**
 * Hourglass catch-up screen-edge halo intensities (`0f..1f`) and exact remaining unread message
 * count when the catch-up interval is fully loaded and contiguous without gaps.
 */
internal data class UnreadHaloState(
    val top: Float,
    val bottom: Float,
    val remainingCatchUp: Int? = null,
) {
    val active: Boolean
        get() = top > 0f || bottom > 0f
}

/** Minimum proximity window (in rows) within which a nearby catch-up boundary fades in a halo. */
internal const val HALO_MIN_PROXIMITY_ROWS = 10

/**
 * Derives Hourglass-only top and bottom screen-edge halo intensities (`0f..1f`) from the canonical
 * SDK [catchUp] interval and the chronological indices of rows meaningfully overlapping the
 * effective visible viewport ([oldestVisibleChrono]..[newestVisibleChrono]).
 *
 * A halo appears only when catch-up unread content sits within ~1 viewport
 * (`maxOf(HALO_MIN_PROXIMITY_ROWS, visibleCount)`) of that edge, ramping smoothly from `0f` to `1f`
 * as the reader scrolls closer. Distant catch-up blocks stay quiet (signalled by the Hourglass
 * shortcut alone). Unknown or unloaded history ([FfiTimelineItem.Gap],
 * [FfiTimelineCatchUp.needsHistory]) is never classified as read or given a fabricated remaining
 * message count.
 */
internal fun computeUnreadHalos(
    rows: List<FfiTimelineItem>,
    oldestVisibleChrono: Int?,
    newestVisibleChrono: Int?,
    catchUp: FfiTimelineCatchUp?,
    catchUpEnabled: Boolean,
    olderExhausted: Boolean,
): UnreadHaloState =
    computeUnreadHalos(
        rowCount = rows.size,
        messageIdAt = { rows[it].messageId() },
        isGapAt = { rows[it] is FfiTimelineItem.Gap },
        oldestVisibleChrono = oldestVisibleChrono,
        newestVisibleChrono = newestVisibleChrono,
        catchUp = catchUp,
        catchUpEnabled = catchUpEnabled,
        olderExhausted = olderExhausted,
    )

internal fun computeUnreadHalos(
    rowCount: Int,
    messageIdAt: (Int) -> String?,
    isGapAt: (Int) -> Boolean,
    oldestVisibleChrono: Int?,
    newestVisibleChrono: Int?,
    catchUp: FfiTimelineCatchUp?,
    catchUpEnabled: Boolean,
    olderExhausted: Boolean,
): UnreadHaloState {
    if (
        !catchUpEnabled ||
            catchUp == null ||
            rowCount == 0 ||
            oldestVisibleChrono == null ||
            newestVisibleChrono == null
    ) {
        return UnreadHaloState(top = 0f, bottom = 0f, remainingCatchUp = null)
    }

    fun chronoIndexOf(id: String): Int? {
        for (i in 0 until rowCount) {
            if (messageIdAt(i) == id) return i
        }
        return null
    }

    fun isContent(index: Int): Boolean = messageIdAt(index) != null || isGapAt(index)

    fun proximityIntensity(gapRows: Int, window: Int): Float {
        if (gapRows > window) return 0f
        if (gapRows <= 0) return 1f
        val linear = 1f - (gapRows.toFloat() / (window + 1).toFloat())
        // Smoothstep-like ease so the glow blooms gently at the outer boundary and strengthens near
        // the edge.
        return (linear * linear * (3f - 2f * linear)).coerceIn(0f, 1f)
    }

    val visibleCount = (newestVisibleChrono - oldestVisibleChrono + 1).coerceAtLeast(1)
    val proximityWindow = maxOf(HALO_MIN_PROXIMITY_ROWS, visibleCount)

    val startChrono =
        catchUp.startTargetId?.let(::chronoIndexOf)
            ?: catchUp.startAfterId?.let(::chronoIndexOf)?.let { it + 1 }
    val endChrono = chronoIndexOf(catchUp.endBeforeId)

    // Exact remaining unread message count only when both bounds are contiguous in this window
    // without unloaded prefix or interior gaps.
    val remainingCatchUp: Int? =
        if (
            !catchUp.needsHistory &&
                startChrono != null &&
                endChrono != null &&
                startChrono <= endChrono
        ) {
            var count = 0
            var hasGap = false
            for (i in startChrono until endChrono) {
                if (isGapAt(i)) {
                    hasGap = true
                    break
                }
                if (messageIdAt(i) != null) count++
            }
            if (hasGap) null else count
        } else {
            null
        }

    // 1. Top halo: nearest catch-up unread content above oldestVisibleChrono.
    var top = 0f
    if (catchUp.needsHistory) {
        if (endChrono != null) {
            // Unloaded catch-up history extends upward through endBeforeId (exclusively).
            if (oldestVisibleChrono <= endChrono) {
                top = 1f
            } else {
                var nearestAbove: Int? = null
                for (i in (endChrono - 1) downTo 0) {
                    if (isContent(i)) {
                        nearestAbove = i
                        break
                    }
                }
                val gapRows =
                    if (nearestAbove != null) oldestVisibleChrono - 1 - nearestAbove
                    else oldestVisibleChrono
                top = proximityIntensity(gapRows, proximityWindow)
            }
        } else {
            // Unloaded prefix above row 0; glow only when scrolled near the top of the loaded
            // window.
            top = proximityIntensity(oldestVisibleChrono, proximityWindow)
        }
    } else if (startChrono != null || endChrono != null) {
        val lo = (startChrono ?: 0).coerceAtLeast(0)
        val hi = minOf(endChrono ?: rowCount, oldestVisibleChrono).coerceAtMost(rowCount)
        var nearestAbove: Int? = null
        if (lo < hi) {
            for (i in (hi - 1) downTo lo) {
                if (isContent(i)) {
                    nearestAbove = i
                    break
                }
            }
        }
        if (nearestAbove != null) {
            top = proximityIntensity(oldestVisibleChrono - 1 - nearestAbove, proximityWindow)
        } else if (startChrono == null && !olderExhausted) {
            // Catch-up starts older than loaded rows; glow only when scrolled near row 0.
            top = proximityIntensity(oldestVisibleChrono, proximityWindow)
        }
    }

    // 2. Bottom halo: nearest catch-up unread content below newestVisibleChrono.
    var bottom = 0f
    if (startChrono != null || endChrono != null) {
        val lo = maxOf(startChrono ?: 0, newestVisibleChrono + 1).coerceAtLeast(0)
        val hi = (endChrono ?: rowCount).coerceAtMost(rowCount)
        var nearestBelow: Int? = null
        if (lo < hi) {
            for (i in lo until hi) {
                if (isContent(i)) {
                    nearestBelow = i
                    break
                }
            }
        }
        if (nearestBelow != null) {
            bottom = proximityIntensity(nearestBelow - (newestVisibleChrono + 1), proximityWindow)
        } else if (endChrono == null && startChrono != null && newestVisibleChrono >= startChrono) {
            // Catch-up begins in this window and continues past its newer edge.
            bottom =
                proximityIntensity(
                    (rowCount - 1 - newestVisibleChrono).coerceAtLeast(0),
                    proximityWindow,
                )
        }
    }

    return UnreadHaloState(top = top, bottom = bottom, remainingCatchUp = remainingCatchUp)
}

/**
 * Observes scroll position and canonical SDK catch-up state to produce [UnreadHaloState] without
 * recomposing the parent conversation screen on every scroll pixel.
 */
@Composable
internal fun rememberUnreadHaloState(
    list: LazyListState,
    rows: List<FfiTimelineItem>,
    catchUp: FfiTimelineCatchUp?,
    catchUpEnabled: Boolean,
    olderExhausted: Boolean,
): State<UnreadHaloState> =
    remember(list, rows, catchUp, catchUpEnabled, olderExhausted) {
        derivedStateOf {
            val layout = list.layoutInfo
            val visibleHeight =
                (layout.viewportSize.height -
                        layout.beforeContentPadding -
                        layout.afterContentPadding)
                    .coerceAtLeast(0)
            val total = rows.size
            var oldest: Int? = null
            var newest: Int? = null
            if (total > 0 && visibleHeight > 0) {
                for (item in layout.visibleItemsInfo) {
                    if (item.offset < visibleHeight && item.offset + item.size > 0) {
                        val chrono =
                            if (layout.reverseLayout) total - 1 - item.index else item.index
                        if (chrono in 0 until total) {
                            if (oldest == null || chrono < oldest) oldest = chrono
                            if (newest == null || chrono > newest) newest = chrono
                        }
                    }
                }
            }
            computeUnreadHalos(
                rows = rows,
                oldestVisibleChrono = oldest,
                newestVisibleChrono = newest,
                catchUp = catchUp,
                catchUpEnabled = catchUpEnabled,
                olderExhausted = olderExhausted,
            )
        }
    }

/**
 * Ambient screen-edge halos indicating Hourglass catch-up unread content near the top and/or bottom
 * of the effective visible viewport. Anchored to the outer top and bottom edges of the conversation
 * screen so they extend behind the floating header and composer pills and refract naturally through
 * LiquidGlass.
 */
@Composable
internal fun ConversationUnreadHalos(
    state: State<UnreadHaloState>,
    modifier: Modifier = Modifier,
) {
    UnreadEdgeHalos(
        state = state.value,
        modifier = modifier.fillMaxSize().glassBackdrop(LocalHaze.current, zIndex = 1f),
    )
}

/**
 * Renders subtle ambient edge glows from the outer top and bottom bounds of its container,
 * independent of header height, composer height, and message row geometry. Never consumes layout
 * space or intercepts pointer input.
 */
@Composable
internal fun UnreadEdgeHalos(state: UnreadHaloState, modifier: Modifier = Modifier) {
    val reduceMotion = LocalReduceMotion.current
    val motion = PapoTheme.motion
    val topAlpha =
        animateFloatAsState(
            targetValue = state.top.coerceIn(0f, 1f),
            animationSpec =
                if (reduceMotion) snap() else if (state.top > 0f) motion.fade() else motion.exit(),
            label = "unread-halo-top",
        )
    val bottomAlpha =
        animateFloatAsState(
            targetValue = state.bottom.coerceIn(0f, 1f),
            animationSpec =
                if (reduceMotion) snap()
                else if (state.bottom > 0f) motion.fade() else motion.exit(),
            label = "unread-halo-bottom",
        )
    val accent = MaterialTheme.colorScheme.primary
    val topLabel = ui(R.string.unread_above)
    val bottomLabel = ui(R.string.unread_below)

    Box(
        modifier =
            modifier.drawWithCache {
                val depth = minOf(HALO_MAX_DEPTH.toPx(), size.height * HALO_MAX_FRACTION)
                val safeDepth = depth.coerceAtLeast(1f)
                val bloomScaleX = ((size.width * 0.65f) / safeDepth).coerceAtLeast(1f)
                val centerX = size.width * 0.5f

                val topWash =
                    Brush.verticalGradient(
                        0.00f to accent.copy(alpha = 0.34f),
                        0.20f to accent.copy(alpha = 0.21f),
                        0.48f to accent.copy(alpha = 0.085f),
                        0.76f to accent.copy(alpha = 0.022f),
                        1.00f to Color.Transparent,
                        startY = 0f,
                        endY = safeDepth,
                    )
                val topBloom =
                    Brush.radialGradient(
                        0.00f to accent.copy(alpha = 0.16f),
                        0.45f to accent.copy(alpha = 0.06f),
                        0.80f to accent.copy(alpha = 0.012f),
                        1.00f to Color.Transparent,
                        center = Offset(centerX, 0f),
                        radius = safeDepth,
                    )

                val bottomStartY = (size.height - depth).coerceAtLeast(0f)
                val bottomWash =
                    Brush.verticalGradient(
                        0.00f to Color.Transparent,
                        0.24f to accent.copy(alpha = 0.022f),
                        0.52f to accent.copy(alpha = 0.085f),
                        0.80f to accent.copy(alpha = 0.21f),
                        1.00f to accent.copy(alpha = 0.34f),
                        startY = bottomStartY,
                        endY = size.height,
                    )
                val bottomBloom =
                    Brush.radialGradient(
                        0.00f to accent.copy(alpha = 0.16f),
                        0.45f to accent.copy(alpha = 0.06f),
                        0.80f to accent.copy(alpha = 0.012f),
                        1.00f to Color.Transparent,
                        center = Offset(centerX, size.height),
                        radius = safeDepth,
                    )

                onDrawBehind {
                    val t = topAlpha.value
                    if (t > 0.001f && depth > 0f) {
                        val rectSize = Size(size.width, depth)
                        drawRect(brush = topWash, topLeft = Offset.Zero, size = rectSize, alpha = t)
                        scale(scaleX = bloomScaleX, scaleY = 1f, pivot = Offset(centerX, 0f)) {
                            drawCircle(
                                brush = topBloom,
                                radius = safeDepth,
                                center = Offset(centerX, 0f),
                                alpha = t,
                            )
                        }
                    }
                    val b = bottomAlpha.value
                    if (b > 0.001f && depth > 0f) {
                        val topLeft = Offset(0f, bottomStartY)
                        val rectSize = Size(size.width, size.height - bottomStartY)
                        drawRect(brush = bottomWash, topLeft = topLeft, size = rectSize, alpha = b)
                        scale(
                            scaleX = bloomScaleX,
                            scaleY = 1f,
                            pivot = Offset(centerX, size.height),
                        ) {
                            drawCircle(
                                brush = bottomBloom,
                                radius = safeDepth,
                                center = Offset(centerX, size.height),
                                alpha = b,
                            )
                        }
                    }
                }
            }
    ) {
        if (state.top > 0f) {
            Spacer(
                Modifier.align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .height(HALO_SEMANTIC_STRIP)
                    .testTag("unread-halo-top")
                    .semantics { contentDescription = topLabel }
            )
        }
        if (state.bottom > 0f) {
            Spacer(
                Modifier.align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .height(HALO_SEMANTIC_STRIP)
                    .testTag("unread-halo-bottom")
                    .semantics { contentDescription = bottomLabel }
            )
        }
    }
}

/**
 * Stationary inline separator marking where new messages started on this visit (matching desktop's
 * held new-messages divider). Unlike the old tracking overlay, it stays pinned to its message and
 * never jumps as rows are marked read.
 */
@Composable
internal fun NewMessagesDivider() {
    val accent = MaterialTheme.colorScheme.primary
    val label = ui(R.string.new_messages)
    Row(
        Modifier.fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 10.dp)
            .testTag("new-messages-divider")
            .semantics(mergeDescendants = true) {
                heading()
                contentDescription = label
            },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        HorizontalDivider(modifier = Modifier.weight(1f), color = accent.copy(alpha = 0.45f))
        Text(
            text = label,
            modifier =
                Modifier.padding(horizontal = 10.dp)
                    .background(accent.copy(alpha = 0.12f), RoundedCornerShape(999.dp))
                    .padding(horizontal = 10.dp, vertical = 2.dp),
            style = MaterialTheme.typography.labelSmall,
            color = accent,
        )
        HorizontalDivider(modifier = Modifier.weight(1f), color = accent.copy(alpha = 0.45f))
    }
}

private val HALO_MAX_DEPTH = 136.dp
private const val HALO_MAX_FRACTION = 0.26f
private val HALO_SEMANTIC_STRIP = 1.dp

/** A gap whose fill failed: it stays unknown, never read, until Retry. */
@Composable
internal fun HistoryGapFailed(onRetry: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(vertical = 8.dp).testTag("history-gap-failed"),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            ui(R.string.couldn_t_load_these_messages),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.error,
        )
        TextButton(onClick = onRetry) { Text(ui(R.string.retry)) }
    }
}
