package io.github.chriexpe.papo.compose.ui.media

import com.papo.sdk.generated.FfiCropRect
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.roundToInt

/*
 * The image editor's framing: the part of a picture kept, as fractions while framing and in the
 * picture's pixels for the SDK, which does the turning and the cutting. Everything here is on the
 * picture as it will be sent: its orientation applied, then the editor's quarter turns, so a crop
 * is in the turned picture's pixels (the SDK's order). Drawing it is the editor's.
 */

/** The part of the picture kept, in fractions (0 to 1) of its displayed width and height. */
internal data class CropFrame(val x: Float, val y: Float, val width: Float, val height: Float) {
    /**
     * The same part in the picture's pixels, for the SDK; none when it is the whole picture. The
     * edges are rounded, then the sides taken between them, so the part never passes the picture by
     * a rounding (desktop's rule).
     */
    fun pixels(pictureWidth: Int, pictureHeight: Int): FfiCropRect? {
        val left = (x * pictureWidth).coerceIn(0f, pictureWidth.toFloat()).roundToInt()
        val top = (y * pictureHeight).coerceIn(0f, pictureHeight.toFloat()).roundToInt()
        val right = ((x + width) * pictureWidth).coerceAtMost(pictureWidth.toFloat()).roundToInt()
        val bottom =
            ((y + height) * pictureHeight).coerceAtMost(pictureHeight.toFloat()).roundToInt()
        val rect =
            FfiCropRect(
                left.toUInt(),
                top.toUInt(),
                (right - left).coerceAtLeast(1).toUInt(),
                (bottom - top).coerceAtLeast(1).toUInt(),
            )
        val whole = left == 0 && top == 0 && right >= pictureWidth && bottom >= pictureHeight
        return if (whole) null else rect
    }

    companion object {
        /** A crop the SDK holds, back in fractions; the whole picture for none. */
        fun of(rect: FfiCropRect?, pictureWidth: Int, pictureHeight: Int): CropFrame =
            if (rect == null) CropFrame(0f, 0f, 1f, 1f)
            else
                CropFrame(
                    rect.x.toFloat() / pictureWidth,
                    rect.y.toFloat() / pictureHeight,
                    rect.width.toFloat() / pictureWidth,
                    rect.height.toFloat() / pictureHeight,
                )
    }
}

/**
 * What the image editor gives back: clockwise quarter turns (0 to 3) and the part of the turned
 * picture kept, in its pixels; none keeps it whole.
 */
internal data class PictureEdit(val turns: Int, val crop: FfiCropRect?) {
    companion object {
        /** The picture as it is. */
        val Unedited = PictureEdit(0, null)
    }
}

/** The largest zoom the editor allows. */
internal const val MOST_ZOOM = 6f

/** A picture's displayed sides after [turns] clockwise quarter turns, in pixels. */
internal data class TurnedSize(val width: Int, val height: Int) {
    /** Width over height. */
    val aspect: Float
        get() = width.toFloat() / height

    companion object {
        fun of(width: Int, height: Int, turns: Int): TurnedSize =
            if (turns % 2 == 1) TurnedSize(height, width) else TurnedSize(width, height)
    }
}

/**
 * The part kept for a frame of [aspect] (width over height, in pixels) over a picture of [width] ×
 * [height], zoomed by [zoom] (1 to 6) around a centre given in fractions. The centre is held so the
 * part stays inside the picture.
 */
internal fun cropFrame(
    width: Int,
    height: Int,
    aspect: Float,
    zoom: Float,
    centerX: Float,
    centerY: Float,
): CropFrame {
    require(width > 0 && height > 0 && aspect.isFinite() && aspect > 0)
    val cropWidth = min(1f, height.toFloat() * aspect / width) / zoom.coerceIn(1f, MOST_ZOOM)
    val cropHeight = (cropWidth * width / (aspect * height)).coerceAtMost(1f)
    val x = centerX.coerceIn(cropWidth / 2, 1 - cropWidth / 2) - cropWidth / 2
    val y = centerY.coerceIn(cropHeight / 2, 1 - cropHeight / 2) - cropHeight / 2
    return CropFrame(x, y, cropWidth, cropHeight)
}

/**
 * An attachment's frame shape, as its chips name it. Free has no fixed proportions: its corners set
 * them, and the editor keeps them beside the shape.
 */
internal enum class FrameShape(val aspect: Float?) {
    Original(null),
    Free(null),
    Square(1f),
    Wide(16f / 9),
}

/**
 * Where an editor opens: the shape, zoom and centre that give back a crop already chosen, and for a
 * Free frame its proportions ([freeAspect], width over height in pixels).
 */
internal data class Framing(
    val shape: FrameShape,
    val zoom: Float,
    val centerX: Float,
    val centerY: Float,
    val freeAspect: Float? = null,
)

/**
 * The framing that reopens [rect] on a picture of [width] × [height] (turned as it was framed):
 * Original, Square or 16 : 9 when the part has their proportions within a pixel, else Free with its
 * own; the zoom of its width, and its centre. None reopens the whole picture.
 */
internal fun reopenedFraming(rect: FfiCropRect?, width: Int, height: Int): Framing {
    // A crop of no area (from another client, or stored badly) keeps the whole picture.
    if (rect == null || rect.width == 0u || rect.height == 0u) {
        return Framing(FrameShape.Original, 1f, .5f, .5f)
    }
    val crop = CropFrame.of(rect, width, height)
    // A shape whose own framing of this part cuts it within a pixel at every edge is that
    // shape (the edges are rounded one by one, so its sides alone can stray further).
    val shaped =
        listOf(FrameShape.Original, FrameShape.Square, FrameShape.Wide).firstOrNull { shape ->
            val framing = framingOf(crop, width, height, shape)
            val aspect = shape.aspect ?: (width.toFloat() / height)
            val again =
                cropFrame(width, height, aspect, framing.zoom, framing.centerX, framing.centerY)
                    .pixels(width, height)
            again != null && withinAPixel(again, rect)
        }
    return framingOf(crop, width, height, shaped ?: FrameShape.Free)
}

/** Whether every edge of [a] is within a pixel of [b]'s. */
private fun withinAPixel(a: FfiCropRect, b: FfiCropRect): Boolean {
    fun near(one: UInt, other: UInt) = abs(one.toLong() - other.toLong()) <= 1
    return near(a.x, b.x) &&
        near(a.y, b.y) &&
        near(a.x + a.width, b.x + b.width) &&
        near(a.y + a.height, b.y + b.height)
}

/**
 * The framing that shows [crop] (fractions of a picture of [width] × [height]) in [shape]: a Free
 * frame takes the crop's own proportions.
 */
internal fun framingOf(crop: CropFrame, width: Int, height: Int, shape: FrameShape): Framing {
    if (crop.width <= 0f || crop.height <= 0f) return Framing(shape, 1f, .5f, .5f)
    val proportions = crop.width * width / (crop.height * height)
    val aspect =
        shape.aspect ?: if (shape == FrameShape.Free) proportions else width / height.toFloat()
    val widest = cropFrame(width, height, aspect, 1f, .5f, .5f).width
    return Framing(
        shape,
        (widest / crop.width).coerceIn(1f, MOST_ZOOM),
        crop.x + crop.width / 2,
        crop.y + crop.height / 2,
        freeAspect = proportions.takeIf { shape == FrameShape.Free },
    )
}

/** A Free frame's corner, which a drag moves. */
internal enum class FrameCorner {
    TopLeft,
    TopRight,
    BottomLeft,
    BottomRight,
}

/**
 * The part of the picture kept after a Free frame's [corner] moved by ([dx], [dy]) stage points:
 * the picture stays where it is and the corner cuts the sides it is dragged on, never past the
 * picture, never smaller than [smallest] points a side, and never smaller than the most zoom allows
 * ([MOST_ZOOM]: a sixth of the picture a side), so the released frame keeps what was drawn. [crop]
 * is the part under [frame], the frame as drawn on the stage when the drag began.
 */
internal fun resizedCrop(
    crop: CropFrame,
    frame: StageRect,
    corner: FrameCorner,
    dx: Float,
    dy: Float,
    smallest: Float,
): CropFrame {
    // Picture fractions per stage point, the same everywhere under the frame.
    val perX = crop.width / frame.width
    val perY = crop.height / frame.height
    // The picture's own edges, in stage points from the frame's.
    val pictureLeft = frame.left - crop.x / perX
    val pictureTop = frame.top - crop.y / perY
    val pictureRight = pictureLeft + 1 / perX
    val pictureBottom = pictureTop + 1 / perY
    val leastWidth = maxOf(smallest, 1 / MOST_ZOOM / perX)
    val leastHeight = maxOf(smallest, 1 / MOST_ZOOM / perY)
    var left = frame.left
    var top = frame.top
    var right = frame.left + frame.width
    var bottom = frame.top + frame.height
    when (corner) {
        FrameCorner.TopLeft,
        FrameCorner.BottomLeft -> left = within(left + dx, pictureLeft, right - leastWidth)
        FrameCorner.TopRight,
        FrameCorner.BottomRight -> right = within(right + dx, left + leastWidth, pictureRight)
    }
    when (corner) {
        FrameCorner.TopLeft,
        FrameCorner.TopRight -> top = within(top + dy, pictureTop, bottom - leastHeight)
        FrameCorner.BottomLeft,
        FrameCorner.BottomRight -> bottom = within(bottom + dy, top + leastHeight, pictureBottom)
    }
    return CropFrame(
        ((left - pictureLeft) * perX).coerceIn(0f, 1f),
        ((top - pictureTop) * perY).coerceIn(0f, 1f),
        ((right - left) * perX).coerceIn(0f, 1f),
        ((bottom - top) * perY).coerceIn(0f, 1f),
    )
}

/** A rectangle on the stage, in points. */
internal data class StageRect(val left: Float, val top: Float, val width: Float, val height: Float)

/**
 * [value] between [low] and [high]; when there is no room between them, their middle. Never throws,
 * unlike `coerceIn`.
 */
private fun within(value: Float, low: Float, high: Float): Float =
    if (low > high) (low + high) / 2 else value.coerceIn(low, high)
