package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiTimelineArrivals
import com.papo.sdk.generated.FfiTimelineCatchUp
import com.papo.sdk.generated.FfiTimelineItem
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.LocalReduceMotion
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.messages.messageId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop

/** Whether ambient unread halos should glow from the top and/or bottom screen edges. */
internal data class UnreadHaloState(val top: Boolean, val bottom: Boolean)

/**
 * Derives independent top and bottom unread halo visibility from canonical SDK reading state
 * ([unreadStartId], [catchUp], [arrivals]) and the chronological indices of rows meaningfully
 * overlapping the effective visible viewport ([oldestVisibleChrono]..[newestVisibleChrono]).
 *
 * Unknown or unloaded history ([FfiTimelineItem.Gap], [FfiTimelineCatchUp.needsHistory],
 * unexhausted window edges) is never classified as read.
 */
internal fun computeUnreadHalos(
    rows: List<FfiTimelineItem>,
    oldestVisibleChrono: Int?,
    newestVisibleChrono: Int?,
    unreadStartId: String?,
    catchUp: FfiTimelineCatchUp?,
    catchUpEnabled: Boolean,
    arrivals: FfiTimelineArrivals?,
    live: Boolean,
    olderExhausted: Boolean,
    newerExhausted: Boolean,
): UnreadHaloState =
    computeUnreadHalos(
        rowCount = rows.size,
        messageIdAt = { rows[it].messageId() },
        isGapAt = { rows[it] is FfiTimelineItem.Gap },
        oldestVisibleChrono = oldestVisibleChrono,
        newestVisibleChrono = newestVisibleChrono,
        unreadStartId = unreadStartId,
        catchUp = catchUp,
        catchUpEnabled = catchUpEnabled,
        arrivals = arrivals,
        live = live,
        olderExhausted = olderExhausted,
        newerExhausted = newerExhausted,
    )

internal fun computeUnreadHalos(
    rowCount: Int,
    messageIdAt: (Int) -> String?,
    isGapAt: (Int) -> Boolean,
    oldestVisibleChrono: Int?,
    newestVisibleChrono: Int?,
    unreadStartId: String?,
    catchUp: FfiTimelineCatchUp?,
    catchUpEnabled: Boolean,
    arrivals: FfiTimelineArrivals?,
    live: Boolean,
    olderExhausted: Boolean,
    newerExhausted: Boolean,
): UnreadHaloState {
    if (rowCount == 0 || oldestVisibleChrono == null || newestVisibleChrono == null) {
        return UnreadHaloState(top = false, bottom = false)
    }

    fun chronoIndexOf(id: String): Int? {
        for (i in 0 until rowCount) {
            if (messageIdAt(i) == id) return i
        }
        return null
    }

    fun hasContentInRange(startInclusive: Int, endExclusive: Int): Boolean {
        val lo = startInclusive.coerceAtLeast(0)
        val hi = endExclusive.coerceAtMost(rowCount)
        for (i in lo until hi) {
            if (messageIdAt(i) != null || isGapAt(i)) return true
        }
        return false
    }

    var newestMessageChrono: Int? = null
    for (i in rowCount - 1 downTo 0) {
        if (messageIdAt(i) != null || isGapAt(i)) {
            newestMessageChrono = i
            break
        }
    }

    var top = false
    var bottom = false

    // 1. Live arrivals newer than what this window has exposed.
    if (arrivals != null && arrivals.count > 0uL) {
        val liveHeadChrono = arrivals.liveHead?.id?.let(::chronoIndexOf)
        val oldestUnseenChrono = arrivals.oldestUnseen?.id?.let(::chronoIndexOf)
        if (!live || liveHeadChrono == null) {
            bottom = true
        } else {
            if (
                liveHeadChrono > newestVisibleChrono ||
                    (oldestUnseenChrono != null && oldestUnseenChrono > newestVisibleChrono)
            ) {
                bottom = true
            }
            if (oldestUnseenChrono != null && oldestUnseenChrono < oldestVisibleChrono) {
                top = true
            }
        }
    }

    // 2. SDK first-unread boundary in the current window (every message at >= unreadChrono is
    // unread).
    if (unreadStartId != null) {
        val unreadChrono = chronoIndexOf(unreadStartId)
        if (unreadChrono != null) {
            if (
                unreadChrono < oldestVisibleChrono &&
                    hasContentInRange(unreadChrono, oldestVisibleChrono)
            ) {
                top = true
            }
            if (
                (newestMessageChrono != null &&
                    newestMessageChrono >= unreadChrono &&
                    newestMessageChrono > newestVisibleChrono &&
                    hasContentInRange(
                        maxOf(unreadChrono, newestVisibleChrono + 1),
                        newestMessageChrono + 1,
                    )) || (!live && !newerExhausted)
            ) {
                bottom = true
            }
        }
    }

    // 3. Canonical skipped unread catch-up interval.
    if (catchUpEnabled && catchUp != null) {
        val startChrono =
            catchUp.startTargetId?.let(::chronoIndexOf)
                ?: catchUp.startAfterId?.let(::chronoIndexOf)?.let { it + 1 }
        val endChrono = chronoIndexOf(catchUp.endBeforeId)

        // Above effective viewport?
        if (catchUp.needsHistory) {
            top = true
        } else if (startChrono != null) {
            val upper = endChrono?.let { minOf(it, oldestVisibleChrono) } ?: oldestVisibleChrono
            if (startChrono < upper && hasContentInRange(startChrono, upper)) {
                top = true
            }
        } else if (endChrono != null) {
            // Start of catch-up is older than this loaded window; ends at endBeforeId.
            if (
                !olderExhausted ||
                    (oldestVisibleChrono > 0 &&
                        hasContentInRange(0, minOf(endChrono, oldestVisibleChrono)))
            ) {
                top = true
            }
        } else {
            // Neither boundary is in this window.
            if (live || (!olderExhausted && newerExhausted)) {
                top = true
            }
        }

        // Below effective viewport?
        if (endChrono != null) {
            val lower = maxOf(startChrono ?: 0, newestVisibleChrono + 1)
            if (lower < endChrono && hasContentInRange(lower, endChrono)) {
                bottom = true
            }
        } else if (startChrono != null) {
            // Catch-up begins in this window and continues past its newer edge.
            bottom = true
        } else if (!live && olderExhausted && !newerExhausted) {
            bottom = true
        }
    }

    return UnreadHaloState(top = top, bottom = bottom)
}

/**
 * Ambient screen-edge halos indicating unread or catch-up content above and/or below the effective
 * visible viewport. Anchored to the outer top and bottom edges of the conversation screen so they
 * extend behind the floating header and composer pills and refract naturally through LiquidGlass.
 */
@Composable
internal fun ConversationUnreadHalos(
    list: LazyListState,
    rows: List<FfiTimelineItem>,
    unreadStartId: String?,
    catchUp: FfiTimelineCatchUp?,
    catchUpEnabled: Boolean,
    arrivals: FfiTimelineArrivals?,
    live: Boolean,
    olderExhausted: Boolean,
    newerExhausted: Boolean,
    modifier: Modifier = Modifier,
) {
    val state by
        remember(
            list,
            rows,
            unreadStartId,
            catchUp,
            catchUpEnabled,
            arrivals,
            live,
            olderExhausted,
            newerExhausted,
        ) {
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
                    unreadStartId = unreadStartId,
                    catchUp = catchUp,
                    catchUpEnabled = catchUpEnabled,
                    arrivals = arrivals,
                    live = live,
                    olderExhausted = olderExhausted,
                    newerExhausted = newerExhausted,
                )
            }
        }
    UnreadEdgeHalos(
        state = state,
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
            targetValue = if (state.top) 1f else 0f,
            animationSpec =
                if (reduceMotion) snap() else if (state.top) motion.fade() else motion.exit(),
            label = "unread-halo-top",
        )
    val bottomAlpha =
        animateFloatAsState(
            targetValue = if (state.bottom) 1f else 0f,
            animationSpec =
                if (reduceMotion) snap() else if (state.bottom) motion.fade() else motion.exit(),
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
        if (state.top) {
            Spacer(
                Modifier.align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .height(HALO_SEMANTIC_STRIP)
                    .testTag("unread-halo-top")
                    .semantics { contentDescription = topLabel }
            )
        }
        if (state.bottom) {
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
