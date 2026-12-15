package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.LocalReduceMotion
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.icons.ArrowDownward
import io.github.chriexpe.papo.compose.ui.icons.DoneAll
import io.github.chriexpe.papo.compose.ui.icons.HourglassEmpty
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/**
 * The pills above the composer: the catch-up hourglass (with an unloading outer progress rim while
 * the catch-up halo is active) and the bottom action (first new arrival / latest messages when away
 * from the bottom, or an explicit clear-catch-up checkmark once settled at the latest message with
 * an active catch-up block).
 */
@Composable
internal fun BoxScope.ConversationShortcuts(
    composerHeight: Dp,
    hourglass: Boolean,
    haloState: State<UnreadHaloState>,
    latest: Boolean,
    clearsCatchUp: Boolean,
    arrivals: Int,
    latestLabel: String,
    onHourglass: () -> Unit,
    onLatest: () -> Unit,
) {
    val dimensions = LocalUiDimensions.current
    Column(
        Modifier.align(Alignment.BottomEnd)
            .padding(
                end = dimensions.composerPadding + dimensions.surfaceInset,
                bottom = composerHeight + 8.dp,
            ),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        horizontalAlignment = Alignment.End,
    ) {
        if (hourglass) {
            val halo = haloState.value
            val remaining = halo.remainingCatchUp
            var initialSpan by remember { mutableStateOf<Int?>(null) }
            if (remaining != null) {
                val updated = maxOf(initialSpan ?: 0, remaining).takeIf { it > 0 }
                if (updated != initialSpan) initialSpan = updated
            }
            val hourglassRimVisible = halo.active
            val hourglassProgress: Float? =
                if (remaining != null && initialSpan != null && initialSpan!! > 0) {
                    (remaining.toFloat() / initialSpan!!.toFloat()).coerceIn(0f, 1f)
                } else {
                    null
                }
            val reduceMotion = LocalReduceMotion.current
            val motion = PapoTheme.motion
            val accent = MaterialTheme.colorScheme.primary
            val rimAlpha =
                animateFloatAsState(
                    targetValue = if (hourglassRimVisible) 1f else 0f,
                    animationSpec =
                        if (reduceMotion) snap()
                        else if (hourglassRimVisible) motion.fade() else motion.exit(),
                    label = "hourglass-rim-alpha",
                )
            val rimFraction =
                animateFloatAsState(
                    targetValue = (hourglassProgress ?: 1f).coerceIn(0f, 1f),
                    animationSpec = if (reduceMotion) snap() else motion.fade(),
                    label = "hourglass-rim-progress",
                )
            val knownProgress = hourglassProgress != null
            GlassPill(
                modifier =
                    Modifier.drawWithCache {
                        val strokePx = 2.25.dp.toPx()
                        val inset = strokePx / 2f
                        val corner = (18.dp.toPx() - inset).coerceAtLeast(0f)
                        val w = size.width
                        val h = size.height
                        val fullPath =
                            Path().apply {
                                moveTo(w * 0.5f, inset)
                                lineTo(w - inset - corner, inset)
                                arcTo(
                                    Rect(
                                        w - inset - corner * 2f,
                                        inset,
                                        w - inset,
                                        inset + corner * 2f,
                                    ),
                                    startAngleDegrees = -90f,
                                    sweepAngleDegrees = 90f,
                                    forceMoveTo = false,
                                )
                                lineTo(w - inset, h - inset - corner)
                                arcTo(
                                    Rect(
                                        w - inset - corner * 2f,
                                        h - inset - corner * 2f,
                                        w - inset,
                                        h - inset,
                                    ),
                                    startAngleDegrees = 0f,
                                    sweepAngleDegrees = 90f,
                                    forceMoveTo = false,
                                )
                                lineTo(inset + corner, h - inset)
                                arcTo(
                                    Rect(
                                        inset,
                                        h - inset - corner * 2f,
                                        inset + corner * 2f,
                                        h - inset,
                                    ),
                                    startAngleDegrees = 90f,
                                    sweepAngleDegrees = 90f,
                                    forceMoveTo = false,
                                )
                                lineTo(inset, inset + corner)
                                arcTo(
                                    Rect(inset, inset, inset + corner * 2f, inset + corner * 2f),
                                    startAngleDegrees = 180f,
                                    sweepAngleDegrees = 90f,
                                    forceMoveTo = false,
                                )
                                close()
                            }
                        val measure = PathMeasure().apply { setPath(fullPath, forceClosed = false) }
                        val totalLength = measure.length
                        val segmentPath = Path()
                        val stroke = Stroke(width = strokePx, cap = StrokeCap.Round)
                        onDrawWithContent {
                            drawContent()
                            val a = rimAlpha.value
                            if (a > 0.001f && totalLength > 0f) {
                                if (knownProgress) {
                                    drawPath(
                                        path = fullPath,
                                        color = accent.copy(alpha = 0.16f * a),
                                        style = stroke,
                                    )
                                    val frac = rimFraction.value.coerceIn(0f, 1f)
                                    if (frac > 0.001f) {
                                        segmentPath.rewind()
                                        measure.getSegment(
                                            startDistance = 0f,
                                            stopDistance = totalLength * frac,
                                            destination = segmentPath,
                                            startWithMoveTo = true,
                                        )
                                        drawPath(
                                            path = segmentPath,
                                            color = accent.copy(alpha = 0.92f * a),
                                            style = stroke,
                                        )
                                    }
                                } else {
                                    // Unloaded/unknown catch-up span: show subtle full rim without
                                    // fabricating an exact percentage.
                                    drawPath(
                                        path = fullPath,
                                        color = accent.copy(alpha = 0.45f * a),
                                        style = stroke,
                                    )
                                }
                            }
                        }
                    },
                radius = 18,
            ) {
                IconButton(
                    onClick = onHourglass,
                    modifier = Modifier.size(48.dp).testTag("hourglass-shortcut"),
                ) {
                    Icon(
                        Icons.Outlined.HourglassEmpty,
                        ui(R.string.go_to_oldest_unread_message_in_catch_up_block),
                    )
                }
            }
        }
        if (latest)
            BadgedBox(
                badge = {
                    if (!clearsCatchUp && arrivals > 0)
                        Badge(Modifier.testTag("latest-count")) { Text(shortcutCount(arrivals)) }
                }
            ) {
                GlassPill(
                    Modifier.testTag(if (clearsCatchUp) "clear-catch-up" else "latest-messages"),
                    radius = 18,
                ) {
                    IconButton(onClick = onLatest, modifier = Modifier.size(48.dp)) {
                        if (clearsCatchUp)
                            Icon(
                                Icons.Outlined.DoneAll,
                                latestLabel,
                                tint = MaterialTheme.colorScheme.primary,
                            )
                        else Icon(Icons.Outlined.ArrowDownward, latestLabel)
                    }
                }
            }
    }
}

private fun shortcutCount(count: Int) = if (count > 99) "99+" else count.toString()

/** The step back to "following" after a jump: first unread arrival, then the latest. */
internal enum class LatestPhase {
    FirstNew,
    Latest,
}
