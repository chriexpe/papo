package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiTrimHandle
import com.papo.sdk.generated.FfiTrimSelection
import com.papo.sdk.generated.formatTrimTime
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlin.math.roundToInt

/*
 * The trim's stage, for sound and video (`docs` §14.10): near black, what the editor draws behind
 * the timeline (a waveform's bars, a video's frames), the cut-away parts dimmed, the kept part in
 * the cropper's white frame, two white tabs for handles and the accent playhead with its time. A
 * press near a handle (within half its 48 dp touch area, the nearer handle winning) drags it, and
 * it snaps to the playhead within 12 dp of it; elsewhere it moves the playhead. Every time it sets
 * is the SDK's. Its sizes are §14.10's, in dp.
 */

/** The stage's height. */
private val STAGE_HEIGHT = 168.dp

/** The timeline's inset from the stage's sides, its top and its height. */
private val TIMELINE_SIDE = 28.dp
private val TIMELINE_TOP = 46.dp
private val TIMELINE_HEIGHT = 76.dp

/** A handle tab as drawn, and the touch area that holds it. */
private val HANDLE_WIDTH = 14.dp
private val HANDLE_HEIGHT = 44.dp
private val HANDLE_TOUCH = 48.dp

/** How near the playhead a dragged handle snaps onto it. */
private val SNAP = 12.dp

/**
 * The stage for [editing]: its kept part and playhead over [backdrop], which fills the timeline.
 * [onMoved] runs after each change the stage makes, with the time to show: the dragged handle's,
 * else the playhead's. [onDragging] says when a drag starts and ends, for a preview to scrub.
 */
@Composable
internal fun TrimStage(
    editing: TrimEditing,
    onMoved: (shownUs: ULong) -> Unit,
    onDragging: (Boolean) -> Unit = {},
    backdrop: @Composable (Modifier) -> Unit,
) {
    val selection = editing.selection
    val kept = editing.kept
    val playhead = editing.playheadUs
    val accent = MaterialTheme.colorScheme.primary
    val density = LocalDensity.current
    var size by remember { mutableStateOf(IntSize.Zero) }
    val side = with(density) { TIMELINE_SIDE.toPx() }
    val width = (size.width - 2 * side).coerceAtLeast(1f)
    val moved by rememberUpdatedState(onMoved)
    val dragging by rememberUpdatedState(onDragging)
    val haptics = LocalHapticFeedback.current
    // Every change the stage makes shows in both fields and stops playing.
    fun change(shownUs: ULong = selection.playheadUs()) {
        editing.showKept()
        moved(shownUs)
    }
    fun shareAt(x: Float) = ((x - side) / width).coerceIn(0f, 1f)
    val startShare = selection.shareOf(kept.startUs)
    val endShare = selection.shareOf(kept.endUs)
    val playShare = selection.shareOf(playhead)
    Box(
        Modifier.fillMaxWidth()
            .height(STAGE_HEIGHT)
            .clip(RoundedCornerShape(20.dp))
            .background(Color(0xFF111114))
            .onSizeChanged { size = it }
            .testTag("trim-stage")
            .semantics {
                contentDescription = ui(R.string.trim_area)
                customActions = trimActions(selection, ::change)
            }
            .pointerInput(selection, size) {
                val grab = HANDLE_TOUCH.toPx() / 2 / width
                val snap = SNAP.toPx()
                var held: FfiTrimHandle? = null
                var snapped = false
                fun ended() {
                    held = null
                    snapped = false
                    dragging(false)
                }
                detectDragGestures(
                    onDragStart = { at ->
                        dragging(true)
                        held = selection.handleAt(shareAt(at.x), grab)
                        if (held == null) selection.seek(selection.timeAt(shareAt(at.x)))
                        change(held?.let { selection.timeOf(it) } ?: selection.playheadUs())
                    },
                    onDragEnd = ::ended,
                    onDragCancel = ::ended,
                ) { pointer, _ ->
                    pointer.consume()
                    val x = pointer.position.x
                    val handle = held
                    if (handle == null) {
                        selection.seek(selection.timeAt(shareAt(x)))
                        change()
                        return@detectDragGestures
                    }
                    // Near the playhead the handle takes its time, so a cut lands on the frame
                    // the preview shows; a tick says it caught.
                    val playheadUs = selection.playheadUs()
                    val playX = side + selection.shareOf(playheadUs) * width
                    val near = kotlin.math.abs(x - playX) <= snap
                    if (near && !snapped)
                        haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    snapped = near
                    selection.set(handle, if (near) playheadUs else selection.timeAt(shareAt(x)))
                    change(selection.timeOf(handle))
                }
            }
            .pointerInput(selection, size) {
                detectTapGestures { at ->
                    selection.seek(selection.timeAt(shareAt(at.x)))
                    change()
                }
            }
    ) {
        val top = TIMELINE_TOP
        Box(
            Modifier.padding(start = TIMELINE_SIDE, end = TIMELINE_SIDE, top = top)
                .fillMaxWidth()
                .height(TIMELINE_HEIGHT)
        ) {
            backdrop(Modifier.fillMaxSize())
            Canvas(Modifier.fillMaxSize()) {
                val left = startShare * this.size.width
                val right = endShare * this.size.width
                val shade = Color.Black.copy(alpha = .55f)
                drawRect(shade, Offset.Zero, Size(left, this.size.height))
                drawRect(shade, Offset(right, 0f), Size(this.size.width - right, this.size.height))
                drawRoundRect(
                    Color.White,
                    Offset(left, 0f),
                    Size(right - left, this.size.height),
                    CornerRadius(4.dp.toPx()),
                    style = Stroke(2.dp.toPx()),
                )
            }
        }
        listOf(startShare, endShare).forEach { share ->
            Box(
                Modifier.offset {
                        IntOffset(
                            (side + share * width - HANDLE_WIDTH.toPx() / 2).roundToInt(),
                            (top.toPx() + (TIMELINE_HEIGHT - HANDLE_HEIGHT).toPx() / 2)
                                .roundToInt(),
                        )
                    }
                    .size(HANDLE_WIDTH, HANDLE_HEIGHT)
                    .background(Color.White, RoundedCornerShape(5.dp))
            )
        }
        Box(
            Modifier.offset {
                    IntOffset(
                        (side + playShare * width - 1.dp.toPx()).roundToInt(),
                        (top - 10.dp).toPx().roundToInt(),
                    )
                }
                .size(2.dp, TIMELINE_HEIGHT + 20.dp)
                .background(accent)
        )
        Text(
            formatTrimTime(playhead),
            Modifier.offset {
                    IntOffset(
                        (side + playShare * width - 24.dp.toPx()).roundToInt(),
                        8.dp.roundToPx(),
                    )
                }
                .background(Color.Black.copy(alpha = .6f), RoundedCornerShape(4.dp))
                .padding(horizontal = 4.dp, vertical = 1.dp),
            color = Color.White,
            fontFamily = FontFamily.Monospace,
            style = MaterialTheme.typography.labelSmall,
        )
    }
}

/** The handles' steps for TalkBack: each handle a step later or earlier. */
private fun trimActions(
    selection: FfiTrimSelection,
    onChange: () -> Unit,
): List<CustomAccessibilityAction> {
    fun step(handle: FfiTrimHandle, back: Boolean) = {
        selection.nudge(handle, selection.handleStepUs(), back)
        onChange()
        true
    }
    return listOf(
        CustomAccessibilityAction(
            ui(R.string.trim_move_start_later),
            step(FfiTrimHandle.START, false),
        ),
        CustomAccessibilityAction(
            ui(R.string.trim_move_start_earlier),
            step(FfiTrimHandle.START, true),
        ),
        CustomAccessibilityAction(ui(R.string.trim_move_end_later), step(FfiTrimHandle.END, false)),
        CustomAccessibilityAction(
            ui(R.string.trim_move_end_earlier),
            step(FfiTrimHandle.END, true),
        ),
    )
}

/** Where [handle] stands now. */
private fun FfiTrimSelection.timeOf(handle: FfiTrimHandle): ULong =
    if (handle == FfiTrimHandle.START) kept().startUs else kept().endUs
