package io.github.chriexpe.papo.compose

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag

/*
 * The image editor's frame shapes to choose from: an attachment's (Original, Free, Square, 16:9,
 * the last Android's own) and a sticker's (Square, Original). One small piece, so the choice's
 * control can change without touching the editor.
 */

/** An attachment's shapes. */
internal val ATTACHMENT_SHAPES =
    listOf(FrameShape.Original, FrameShape.Free, FrameShape.Square, FrameShape.Wide)

/** A sticker's shapes: square first, as it starts. */
internal val STICKER_SHAPES = listOf(FrameShape.Square, FrameShape.Original)

/**
 * [shapes] as a segmented control (`docs/design.md` §14.10), [chosen] marked; [onChoose] gets the
 * one tapped.
 */
@Composable
internal fun ShapeChoice(
    shapes: List<FrameShape>,
    chosen: FrameShape,
    enabled: Boolean,
    onChoose: (FrameShape) -> Unit,
) {
    SegmentedControl(
        shapes,
        chosen,
        label = { shapeLabel(it) },
        onSelect = onChoose,
        enabled = enabled,
        modifier = Modifier.testTag("crop-shape"),
    )
}

private fun shapeLabel(shape: FrameShape): String =
    when (shape) {
        FrameShape.Original -> ui(R.string.crop_shape_original)
        FrameShape.Free -> ui(R.string.free_shape)
        FrameShape.Square -> uiLabel("Square")
        FrameShape.Wide -> "16:9"
    }
