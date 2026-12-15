package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.settings.label

/*
 * The image editor's frame shapes to choose from: an attachment's (Original, Free, Square, 16:9,
 * the last Android's own) and a server emoji's (Square, Original). One small piece, so the choice's
 * control can change without touching the editor.
 */

/** An attachment's shapes. */
internal val ATTACHMENT_SHAPES =
    listOf(FrameShape.Original, FrameShape.Free, FrameShape.Square, FrameShape.Wide)

/** A server emoji's shapes: square first, as it starts. */
internal val EMOJI_SHAPES = listOf(FrameShape.Square, FrameShape.Original)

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
        FrameShape.Original -> ui(R.string.original)
        FrameShape.Free -> ui(R.string.free_shape)
        FrameShape.Square -> uiLabel("Square")
        FrameShape.Wide -> "16:9"
    }
