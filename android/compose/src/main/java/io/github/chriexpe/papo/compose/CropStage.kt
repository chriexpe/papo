package io.github.chriexpe.papo.compose

import android.net.Uri
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * The framing area: the picture, turned [turns] quarters, moved and scaled under a fixed frame, the
 * outside dimmed, and for a banner the profile photo where cards show it. [onGesture] gets each
 * drag or pinch with the frame it happened over. With [onResize] (a Free frame) its corners can be
 * dragged: while one is, the frame follows the finger over the still picture, and on release
 * [onResize] gets the part of the picture the new frame covers.
 */
@Composable
internal fun CropStage(
    picture: EditorPicture,
    use: ImageUse,
    aspect: Float,
    crop: CropFrame,
    turns: Int,
    busy: Boolean,
    zoom: Float,
    update: (Float, Float, Float) -> Unit,
    onResize: ((CropFrame) -> Unit)? = null,
    onGesture: (centroid: Offset, pan: Offset, scale: Float, frame: Rect) -> Unit,
) {
    var size by remember { mutableStateOf(IntSize.Zero) }
    val frame =
        remember(size, aspect) {
            val width = min(size.width - 32f, size.height * aspect - 32f * aspect).coerceAtLeast(1f)
            val height = width / aspect
            Rect(
                (size.width - width) / 2,
                (size.height - height) / 2,
                (size.width + width) / 2,
                (size.height + height) / 2,
            )
        }
    // A corner being dragged: the frame as drawn while the finger moves.
    var resizing by remember { mutableStateOf<Rect?>(null) }
    val shown = resizing ?: frame
    val radius =
        when (use) {
            ImageUse.Avatar,
            ImageUse.WebhookImage -> min(frame.width, frame.height) / 2
            ImageUse.ServerImage -> frame.width * .28f
            else -> 16f
        }
    val centerX = crop.x + crop.width / 2
    val centerY = crop.y + crop.height / 2
    val gesture by rememberUpdatedState(onGesture)
    val pixelsPerDp = LocalDensity.current.density
    Box(
        Modifier.fillMaxWidth()
            .height(340.dp)
            .clip(RoundedCornerShape(20.dp))
            .background(Color(0xFF111114))
            .onSizeChanged { size = it }
            .testTag("media-crop-area")
            .semantics {
                contentDescription = ui(R.string.crop_preview_drag_to_reposition_pinch_to_zoom)
                customActions =
                    listOf(
                        CustomAccessibilityAction(ui(R.string.zoom_in)) {
                            update(zoom + .25f, centerX, centerY)
                            true
                        },
                        CustomAccessibilityAction(ui(R.string.zoom_out)) {
                            update(zoom - .25f, centerX, centerY)
                            true
                        },
                        CustomAccessibilityAction(ui(R.string.move_crop_left)) {
                            update(zoom, centerX - .05f, centerY)
                            true
                        },
                        CustomAccessibilityAction(ui(R.string.move_crop_right)) {
                            update(zoom, centerX + .05f, centerY)
                            true
                        },
                        CustomAccessibilityAction(ui(R.string.move_crop_up)) {
                            update(zoom, centerX, centerY - .05f)
                            true
                        },
                        CustomAccessibilityAction(ui(R.string.move_crop_down)) {
                            update(zoom, centerX, centerY + .05f)
                            true
                        },
                    )
            }
            .pointerInput(picture.staged, aspect, size, busy) {
                if (!busy)
                    detectTransformGestures { centroid, pan, scale, _ ->
                        gesture(centroid, pan, scale, frame)
                    }
            }
    ) {
        if (size.width > 0)
            CroppedPicture(picture.preview, crop, Modifier.fillMaxSize(), frame, turns = turns)
        Canvas(Modifier.fillMaxSize()) {
            val outside =
                Path().apply {
                    fillType = PathFillType.EvenOdd
                    addRect(Rect(Offset.Zero, this@Canvas.size))
                    addRoundRect(RoundRect(shown, CornerRadius(radius)))
                }
            drawPath(outside, Color.Black.copy(alpha = .58f))
            drawRoundRect(
                Color.White,
                shown.topLeft,
                shown.size,
                CornerRadius(radius),
                style = Stroke(2.dp.toPx()),
            )
        }
        if (onResize != null && size.width > 0 && !busy)
            FrameCorners(shown) { corner, start, drag, done ->
                val stage = StageRect(start.left, start.top, start.width, start.height)
                val smallest = FREE_SMALLEST_DP * pixelsPerDp
                if (!done) {
                    val part = resizedCrop(crop, stage, corner, drag.x, drag.y, smallest)
                    // The part kept, drawn where it lies over the still picture.
                    resizing =
                        Rect(
                            frame.left + (part.x - crop.x) * frame.width / crop.width,
                            frame.top + (part.y - crop.y) * frame.height / crop.height,
                            frame.left + (part.x + part.width - crop.x) * frame.width / crop.width,
                            frame.top +
                                (part.y + part.height - crop.y) * frame.height / crop.height,
                        )
                } else {
                    resizing = null
                    onResize(resizedCrop(crop, stage, corner, drag.x, drag.y, smallest))
                }
            }
        val scope = LocalAccountScope.current
        if (use == ImageUse.Banner && size.width > 0 && scope != null) {
            val density = LocalDensity.current
            val me = scope.account.userId
            UserAvatar(
                me,
                scope.memberName(me).orEmpty(),
                Modifier.offset {
                        IntOffset(
                            (frame.left + frame.width * 16 / 300).roundToInt(),
                            (frame.bottom - frame.width * 44 / 300).roundToInt(),
                        )
                    }
                    .size(with(density) { (frame.width * 80 / 300).toDp() }),
            )
        }
    }
}

/** The smallest side a Free frame may have, in dp: more than a corner's touch area. */
private const val FREE_SMALLEST_DP = 48f

/** A corner handle's touch area, in dp: drawn smaller, held at the touch minimum. */
private const val CORNER_TOUCH_DP = 44

/** A corner handle as drawn, in dp. */
private const val CORNER_DRAWN_DP = 12

/**
 * A Free frame's four corner handles over [frame]: each drawn small and held by a 44 dp area
 * centred on its corner (a Free frame is never small enough for two to overlap). [onDrag] gets the
 * corner, the frame when its drag began, the finger's travel since, and whether it was let go.
 */
@Composable
private fun FrameCorners(
    frame: Rect,
    onDrag: (FrameCorner, start: Rect, travel: Offset, done: Boolean) -> Unit,
) {
    val drag by rememberUpdatedState(onDrag)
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
                            start = frame
                            travel = Offset.Zero
                        },
                        onDragEnd = { drag(corner, start, travel, true) },
                        onDragCancel = { drag(corner, start, travel, true) },
                    ) { change, amount ->
                        change.consume()
                        travel += amount
                        drag(corner, start, travel, false)
                    }
                },
            contentAlignment = Alignment.Center,
        ) {
            Box(Modifier.size(CORNER_DRAWN_DP.dp).background(Color.White, RoundedCornerShape(3.dp)))
        }
    }
}

/**
 * A picture as the editor left it: [edit]'s turns and crop applied, covering the box. For a
 * fixed-shape use whose preview shows the result (a webhook's picture).
 */
@Composable
internal fun FramedPicture(
    picture: EditorPicture,
    edit: PictureEdit,
    modifier: Modifier = Modifier,
) {
    val turned = TurnedSize.of(picture.width, picture.height, edit.turns)
    CroppedPicture(
        picture.preview,
        CropFrame.of(edit.crop, turned.width, turned.height),
        modifier,
        pictureAspect = turned.aspect,
        turns = edit.turns,
    )
}

/**
 * The part [crop] of the picture at [preview], drawn into [frame]. Without a frame the part covers
 * the box, its proportions kept, as a cropped thumbnail does; that needs the picture's own
 * [pictureAspect] (width over height). The picture is laid out over the box, then scaled and moved
 * so the part fills the frame.
 */
@Composable
internal fun CroppedPicture(
    preview: Uri,
    crop: CropFrame,
    modifier: Modifier = Modifier,
    frame: Rect? = null,
    pictureAspect: Float = 1f,
    turns: Int = 0,
) {
    val context = LocalContext.current
    var size by remember { mutableStateOf(IntSize.Zero) }
    Box(modifier.onSizeChanged { size = it }.clip(RoundedCornerShape(1.dp))) {
        val target = frame ?: coverFrame(size, crop.width / crop.height * pictureAspect)
        if (size.width > 0 && size.height > 0)
            Box(
                Modifier.fillMaxSize().graphicsLayer {
                    scaleX = target.width / size.width / crop.width
                    scaleY = target.height / size.height / crop.height
                    translationX =
                        (.5f - crop.x - crop.width / 2) * target.width / crop.width +
                            target.center.x - size.width / 2
                    translationY =
                        (.5f - crop.y - crop.height / 2) * target.height / crop.height +
                            target.center.y - size.height / 2
                }
            ) {
                AsyncImage(
                    preview,
                    null,
                    imageLoader = MediaImages.loader(context),
                    modifier = Modifier.fillMaxSize().turned(turns),
                    contentScale = ContentScale.FillBounds,
                )
            }
    }
}

/** The rect of proportions [aspect] that covers a box of [size], centred on it. */
private fun coverFrame(size: IntSize, aspect: Float): Rect {
    val boxWidth = size.width.toFloat()
    val boxHeight = size.height.toFloat()
    if (boxHeight <= 0f || !aspect.isFinite() || aspect <= 0f) {
        return Rect(0f, 0f, boxWidth, boxHeight)
    }
    val wider = aspect > boxWidth / boxHeight
    val width = if (wider) boxHeight * aspect else boxWidth
    val height = if (wider) boxHeight else boxWidth / aspect
    return Rect(
        (boxWidth - width) / 2,
        (boxHeight - height) / 2,
        (boxWidth + width) / 2,
        (boxHeight + height) / 2,
    )
}

/**
 * Lays the picture out turned [turns] clockwise quarters inside its box: a quarter or three are
 * measured with the box's sides swapped and rotated about the centre, so the turned picture fills
 * the box as the unturned one would.
 */
private fun Modifier.turned(turns: Int): Modifier {
    val quarter = turns.mod(4)
    if (quarter == 0) return this
    return layout { measurable, constraints ->
        val width = constraints.maxWidth
        val height = constraints.maxHeight
        val sideways = quarter % 2 == 1
        val placeable =
            measurable.measure(
                if (sideways) Constraints.fixed(height, width) else Constraints.fixed(width, height)
            )
        layout(width, height) {
            placeable.place((width - placeable.width) / 2, (height - placeable.height) / 2)
        }
    }
        .graphicsLayer { rotationZ = 90f * quarter }
}
