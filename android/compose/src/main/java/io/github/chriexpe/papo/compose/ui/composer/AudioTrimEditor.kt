package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import com.papo.sdk.generated.FfiTrimGrid
import com.papo.sdk.generated.FfiTrimRange
import com.papo.sdk.generated.formatTrimTime
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.ComposerTile
import io.github.chriexpe.papo.compose.media.attachmentExtension
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.EditorBody
import io.github.chriexpe.papo.compose.ui.common.EditorShell
import io.github.chriexpe.papo.compose.ui.media.TrimFieldsRow
import io.github.chriexpe.papo.compose.ui.media.TrimPlayRow
import io.github.chriexpe.papo.compose.ui.media.TrimStage
import io.github.chriexpe.papo.compose.ui.media.rememberTrimEditing
import io.github.chriexpe.papo.compose.ui.media.rememberTrimPlayer
import io.github.chriexpe.papo.compose.ui.messages.key

/**
 * The audio trim (`docs` §14.10 "A recording's trim"; Christian chose it full screen, as the image
 * editor, 2026-12-12): the waveform on a dark stage with the kept part framed between two handles,
 * Play inside the kept part, Start and End fields and Reset, and a note of what goes. Every time is
 * the SDK's (`FfiTrimSelection`): snapped to the file's frames, so what shows is what is sent. Save
 * hands the kept part (none for the whole) to [onSave]; Back, the arrow and Cancel leave without
 * it.
 */
@Composable
internal fun AudioTrimEditor(
    tile: ComposerTile,
    grid: FfiTrimGrid,
    onDismiss: () -> Unit,
    onSave: (FfiTrimRange?) -> Unit,
) {
    val editing = rememberTrimEditing(tile.key, grid, tile.edit.trim)
    val player = rememberTrimPlayer(tile, editing.selection) { editing.changed() }
    val duration = editing.selection.durationUs()
    EditorShell(
        ui(R.string.trim_audio),
        "audio-trim-editor",
        onDismiss,
        onSave = {
            player.stop()
            onSave(editing.saved())
            onDismiss()
        },
        about = "${tile.filename} · ${formatTrimTime(duration)}",
        note = trimNote(tile, duration, editing.kept),
        saveTag = "trim-save",
    ) {
        EditorBody {
            val levels = rememberTileWaveform(tile)
            TrimStage(editing, onMoved = { player.stop() }) {
                WaveformBars(levels, it, Color.White.copy(alpha = .85f))
            }
            TrimPlayRow(editing, player)
            TrimFieldsRow(editing, player)
        }
    }
}

/**
 * "OGG · 0:09.4 → 0:06.6 · about 27 KB": the size in proportion to the kept part, an estimate until
 * the cut is written; without the size while the file's isn't known.
 */
private fun trimNote(tile: ComposerTile, durationUs: ULong, kept: FfiTrimRange): String {
    val keptUs = kept.endUs - kept.startUs
    val format = attachmentExtension(tile.filename).uppercase().ifEmpty { "AUDIO" }
    val total = formatTrimTime(durationUs)
    val left = formatTrimTime(keptUs)
    if (tile.sizeBytes < 0 || durationUs == 0uL)
        return ui(R.string.trim_note_unsized, format, total, left)
    val estimate = (tile.sizeBytes.toDouble() * keptUs.toDouble() / durationUs.toDouble()).toLong()
    return ui(R.string.trim_note, format, total, left, attachmentSize(estimate))
}
