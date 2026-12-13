package io.github.chriexpe.papo.compose

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ContentCut
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAttachmentEdit
import com.papo.sdk.generated.FfiFrameRateChoice
import com.papo.sdk.generated.FfiPreparationState
import com.papo.sdk.generated.FfiSizeChoice
import com.papo.sdk.generated.FfiTrimCut
import com.papo.sdk.generated.FfiTrimRange
import com.papo.sdk.generated.attachmentLimitBytes

/*
 * A sound's or video's part of a tile's options (`docs` §14.10): the choices its editors make
 * (held until Apply, as every option), the button opening the audio trim or the video editor, and
 * for a preparation that failed, Try again and Use original (desktop's tray menu). The editors
 * are their own screens; this only opens them and holds what they return.
 */

/** A file's trim and video choices as the options hold them until Apply. */
internal data class MediaChoice(
    val trim: FfiTrimRange?,
    val cut: FfiTrimCut,
    val size: FfiSizeChoice,
    val allowHeight: UInt?,
    val frameRate: FfiFrameRateChoice,
) {
    /** [edit] with these choices; its name, cleaning and framing stay. */
    fun applyTo(edit: FfiAttachmentEdit) =
        edit.copy(
            trim = trim,
            cut = cut,
            size = size,
            allowHeight = allowHeight,
            frameRate = frameRate,
        )

    companion object {
        fun of(edit: FfiAttachmentEdit) =
            MediaChoice(edit.trim, edit.cut, edit.size, edit.allowHeight, edit.frameRate)

        /** As it is: no trim, no size (Use original). */
        fun original(edit: FfiAttachmentEdit) =
            of(edit)
                .copy(
                    trim = null,
                    cut = FfiTrimCut.LOSSLESS,
                    size = FfiSizeChoice.Original,
                    allowHeight = null,
                )
    }
}

/** The most [this] size choice lets a file come to, in bytes; none for Original. */
internal fun FfiSizeChoice.ceilingBytes(): Long? =
    when (this) {
        is FfiSizeChoice.FitTo -> maxBytes.toLong()
        is FfiSizeChoice.Automatic -> maxBytes.toLong()
        is FfiSizeChoice.Smaller -> maxBytes.toLong()
        else -> null
    }

/** Which of a file's editors is open over its options. */
internal enum class MediaEditor {
    Audio,
    Video,
}

/**
 * The buttons a sound or a video offers: Trim audio where the SDK can cut it, Edit video for any
 * video; and under a failed preparation, Try again, and Use original when the file can go as it is.
 */
@Composable
internal fun AttachmentMediaActions(
    tile: ComposerTile,
    preparation: FfiPreparationState?,
    onOpen: (MediaEditor) -> Unit,
    onRetry: () -> Unit,
    onUseOriginal: () -> Unit,
) {
    if (tile.trimming != null && tile.mime.startsWith("audio/"))
        MediaButton(Icons.Outlined.ContentCut, R.string.trim_audio, "attachment-trim-audio") {
            onOpen(MediaEditor.Audio)
        }
    if (tile.mime.startsWith("video/"))
        MediaButton(Icons.Outlined.Movie, R.string.edit_video, "attachment-edit-video") {
            onOpen(MediaEditor.Video)
        }
    if (preparation !is FfiPreparationState.Failed) return
    Text(
        ui(R.string.couldn_t_prepare),
        color = MaterialTheme.colorScheme.error,
        style = MaterialTheme.typography.bodySmall,
    )
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        OutlinedButton(onClick = onRetry, modifier = Modifier.testTag("preparation-try-again")) {
            Text(ui(R.string.preparation_try_again))
        }
        val fits = tile.sizeBytes in 0..attachmentLimitBytes().toLong()
        if (fits)
            OutlinedButton(
                onClick = onUseOriginal,
                modifier = Modifier.testTag("preparation-use-original"),
            ) {
                Text(ui(R.string.preparation_use_original))
            }
    }
}

@Composable
private fun MediaButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: Int,
    tag: String,
    onClick: () -> Unit,
) {
    OutlinedButton(modifier = Modifier.fillMaxWidth().testTag(tag), onClick = onClick) {
        Icon(icon, null, Modifier.size(20.dp))
        Spacer(Modifier.width(8.dp))
        Text(ui(label))
    }
}
