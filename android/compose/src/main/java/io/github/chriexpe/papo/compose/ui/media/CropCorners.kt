package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.settings.label
import kotlin.math.roundToInt

/*
 * A Free frame's corners on the crop stage: the handles a finger drags, held by touch areas
 * larger than drawn, and the same resizing as TalkBack actions. What a drag does to the part kept
 * is `CropFraming.kt`'s.
 */

/** A corner handle's touch area, in dp: drawn smaller, held at Android's touch minimum. */
internal const val CORNER_TOUCH_DP = 48

/** A corner handle as drawn, in dp. */
private const val CORNER_DRAWN_DP = 12

/** How far one accessibility action moves a Free frame's side, as a share of the part kept. */
private const val ACCESSIBLE_STEP = .1f

/** Where a corner's drag is. */
internal enum class CornerDrag {
    Moving,
    Released,
    /** Interrupted (the handles left, or the gesture was taken): nothing changes. */
    Cancelled,
}

/**
 * A Free frame's four corner handles over [frame]: each drawn small and held by a 48 dp area
 * centred on its corner (a Free frame is never small enough for two to overlap). [onDrag] gets the
 * corner, the frame when its drag began, the finger's travel since, and where the drag is; [onGone]
 * runs when the handles leave mid-drag.
 */
@Composable
internal fun FrameCorners(
    frame: Rect,
    onGone: () -> Unit,
    onDrag: (FrameCorner, start: Rect, travel: Offset, phase: CornerDrag) -> Unit,
) {
    val drag by rememberUpdatedState(onDrag)
    // Read when a drag begins: the frame changes once a drag is released.
    val current by rememberUpdatedState(frame)
    val gone by rememberUpdatedState(onGone)
    DisposableEffect(Unit) { onDispose { gone() } }
    val density = LocalDensity.current
    val touch = with(density) { CORNER_TOUCH_DP.dp.toPx() }
    FrameCorner.entries.forEach { corner ->
        val at =
            when (corner) {
                FrameCorner.TopLeft -> frame.topLeft
                FrameCorner.TopRight -> frame.topRight
                FrameCorner.BottomLeft -> frame.bottomLeft
                FrameCorner.BottomRight -> frame.bottomRight
            }
        Box(
            Modifier.offset {
                    IntOffset((at.x - touch / 2).roundToInt(), (at.y - touch / 2).roundToInt())
                }
                .size(CORNER_TOUCH_DP.dp)
                .testTag("crop-corner-${corner.name}")
                .pointerInput(corner) {
                    var start = Rect.Zero
                    var travel = Offset.Zero
                    detectDragGestures(
                        onDragStart = {
                            start = current
                            travel = Offset.Zero
                        },
                        onDragEnd = { drag(corner, start, travel, CornerDrag.Released) },
                        onDragCancel = { drag(corner, start, travel, CornerDrag.Cancelled) },
                    ) { change, amount ->
                        change.consume()
                        travel += amount
                        drag(corner, start, travel, CornerDrag.Moving)
                    }
                },
            contentAlignment = Alignment.Center,
        ) {
            Box(Modifier.size(CORNER_DRAWN_DP.dp).background(Color.White, RoundedCornerShape(3.dp)))
        }
    }
}

/**
 * A Free frame's sides for TalkBack: narrower, wider, shorter and taller, each by a tenth of the
 * part kept, about its centre and within the picture.
 */
internal fun freeResizeActions(
    crop: CropFrame,
    onResize: (CropFrame) -> Unit,
): List<CustomAccessibilityAction> {
    fun resized(widthBy: Float, heightBy: Float): CropFrame {
        val width = (crop.width * (1 + widthBy)).coerceIn(1 / MOST_ZOOM, 1f)
        val height = (crop.height * (1 + heightBy)).coerceIn(1 / MOST_ZOOM, 1f)
        val x = (crop.x + (crop.width - width) / 2).coerceIn(0f, 1 - width)
        val y = (crop.y + (crop.height - height) / 2).coerceIn(0f, 1 - height)
        return CropFrame(x, y, width, height)
    }
    return listOf(
            R.string.crop_narrower to resized(-ACCESSIBLE_STEP, 0f),
            R.string.crop_wider to resized(ACCESSIBLE_STEP, 0f),
            R.string.crop_shorter to resized(0f, -ACCESSIBLE_STEP),
            R.string.crop_taller to resized(0f, ACCESSIBLE_STEP),
        )
        .map { (label, part) ->
            CustomAccessibilityAction(ui(label)) {
                onResize(part)
                true
            }
        }
}
