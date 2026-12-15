package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiAttachmentEdit
import com.papo.sdk.generated.FfiFrameRateChoice
import com.papo.sdk.generated.FfiPreparationState
import com.papo.sdk.generated.FfiSizeChoice
import com.papo.sdk.generated.FfiTrimCut
import com.papo.sdk.generated.FfiTrimRange
import com.papo.sdk.generated.attachmentLimitBytes
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.ComposerTile
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.RowGroupScope
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.icons.ContentCut
import io.github.chriexpe.papo.compose.ui.icons.Movie
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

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
 * The editors a sound or a video offers, as rows: Trim audio where the SDK can cut it, Edit video.
 */
internal fun RowGroupScope.mediaEditorRows(tile: ComposerTile, onOpen: (MediaEditor) -> Unit) {
    if (tile.trimming != null && tile.mime.startsWith("audio/"))
        row {
            SettingRow(
                ui(R.string.trim_audio),
                Modifier.testTag("attachment-trim-audio"),
                icon = Icons.Outlined.ContentCut,
                end = RowEnd.Opens(),
                onClick = { onOpen(MediaEditor.Audio) },
            )
        }
    if (tile.mime.startsWith("video/"))
        row {
            SettingRow(
                ui(R.string.edit_video),
                Modifier.testTag("attachment-edit-video"),
                icon = Icons.Outlined.Movie,
                end = RowEnd.Opens(),
                onClick = { onOpen(MediaEditor.Video) },
            )
        }
}

/**
 * A preparation that failed: why, then Try again, and Use original when the file can go as it is.
 * Nothing while it has not failed.
 */
@Composable
internal fun PreparationFailed(
    tile: ComposerTile,
    preparation: FfiPreparationState?,
    onRetry: () -> Unit,
    onUseOriginal: () -> Unit,
) {
    if (preparation !is FfiPreparationState.Failed) return
    SettingsNote(ui(R.string.couldn_t_prepare), color = PapoTheme.colors.danger)
    val fits = tile.sizeBytes in 0..attachmentLimitBytes().toLong()
    RowGroup {
        row {
            SettingRow(
                ui(R.string.preparation_try_again),
                Modifier.testTag("preparation-try-again"),
                onClick = onRetry,
            )
        }
        if (fits)
            row {
                SettingRow(
                    ui(R.string.preparation_use_original),
                    Modifier.testTag("preparation-use-original"),
                    onClick = onUseOriginal,
                )
            }
    }
}
