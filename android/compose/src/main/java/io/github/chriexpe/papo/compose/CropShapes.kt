package io.github.chriexpe.papo.compose

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp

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

/** One chip per shape of [shapes], [chosen] marked; [onChoose] gets the one tapped. */
@Composable
internal fun ShapeChoice(
    shapes: List<FrameShape>,
    chosen: FrameShape,
    enabled: Boolean,
    onChoose: (FrameShape) -> Unit,
) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        shapes.forEach { shape ->
            FilterChip(
                chosen == shape,
                { onChoose(shape) },
                label = { Text(shapeLabel(shape)) },
                enabled = enabled,
            )
        }
    }
}

private fun shapeLabel(shape: FrameShape): String =
    when (shape) {
        FrameShape.Original -> ui(R.string.original_shape)
        FrameShape.Free -> ui(R.string.free_shape)
        FrameShape.Square -> uiLabel("Square")
        FrameShape.Wide -> "16:9"
    }
