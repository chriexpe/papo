package io.github.chriexpe.papo.compose

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.papo.sdk.generated.FfiTrimGrid
import com.papo.sdk.generated.FfiTrimHandle
import com.papo.sdk.generated.FfiTrimRange
import com.papo.sdk.generated.FfiTrimSelection
import com.papo.sdk.generated.formatTrimTime
import com.papo.sdk.generated.parseTrimTime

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
    val selection = remember(tile.key) { FfiTrimSelection(grid, tile.edit.trim) }
    DisposableEffect(selection) { onDispose { selection.close() } }
    // The SDK's selection is not observable: each change counts here, to draw it again.
    var changes by remember { mutableIntStateOf(0) }
    fun changed() {
        changes++
    }
    val kept = remember(changes) { selection.kept() }
    val playhead = remember(changes) { selection.playheadUs() }
    val duration = selection.durationUs()
    var start by remember(tile.key) { mutableStateOf(formatTrimTime(kept.startUs)) }
    var end by remember(tile.key) { mutableStateOf(formatTrimTime(kept.endUs)) }
    fun showKept() {
        val now = selection.kept()
        start = formatTrimTime(now.startUs)
        end = formatTrimTime(now.endUs)
    }
    fun commit(handle: FfiTrimHandle) {
        val typed = if (handle == FfiTrimHandle.START) start else end
        val now = selection.kept()
        val shownUs = if (handle == FfiTrimHandle.START) now.startUs else now.endUs
        // A field left as shown leaves its handle on its frame.
        if (typed != formatTrimTime(shownUs))
            parseTrimTime(typed)?.let { selection.set(handle, it) }
        changed()
        // Only this field shows its handle again; the other keeps what is typed in it.
        val after = selection.kept()
        if (handle == FfiTrimHandle.START) start = formatTrimTime(after.startUs)
        else end = formatTrimTime(after.endUs)
    }
    val player = rememberTrimPlayer(tile, selection) { changed() }
    val focus = LocalFocusManager.current
    Dialog(
        onDismissRequest = onDismiss,
        properties =
            DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Column(
                Modifier.fillMaxSize()
                    .navigationBarsPadding()
                    .imePadding()
                    .testTag("audio-trim-editor")
            ) {
                SettingsHeader(ui(R.string.trim_audio), onDismiss)
                Column(
                    Modifier.weight(1f)
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Text(
                        "${tile.filename} · ${formatTrimTime(duration)}",
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    TrimStage(tile, selection, kept, playhead, duration) {
                        changed()
                        showKept()
                        player.stop()
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        FilledTonalIconButton(
                            onClick = { if (player.playing) player.stop() else player.play() },
                            shape = CircleShape,
                            modifier = Modifier.testTag("trim-play"),
                        ) {
                            Icon(
                                if (player.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                                ui(if (player.playing) R.string.trim_pause else R.string.trim_play),
                            )
                        }
                        val played = playhead.coerceIn(kept.startUs, kept.endUs) - kept.startUs
                        Text(
                            "${formatTrimTime(played)} / ${formatTrimTime(kept.endUs - kept.startUs)}",
                            fontFamily = FontFamily.Monospace,
                            style = MaterialTheme.typography.bodyMedium,
                        )
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        TrimField(ui(R.string.trim_start), start, "trim-start", { start = it }) {
                            commit(FfiTrimHandle.START)
                            focus.clearFocus()
                        }
                        TrimField(ui(R.string.trim_end), end, "trim-end", { end = it }) {
                            commit(FfiTrimHandle.END)
                            focus.clearFocus()
                        }
                        TextButton(
                            onClick = {
                                player.stop()
                                selection.reset()
                                changed()
                                showKept()
                            }
                        ) {
                            Text(ui(R.string.reset))
                        }
                    }
                    Text(
                        trimNote(tile, duration, kept),
                        fontFamily = FontFamily.Monospace,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Row(
                    Modifier.fillMaxWidth().padding(16.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    OutlinedButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) {
                        Text(ui(R.string.cancel))
                    }
                    Button(
                        modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("trim-save"),
                        onClick = {
                            // Typed times count at Save too, as Enter would.
                            commit(FfiTrimHandle.START)
                            commit(FfiTrimHandle.END)
                            player.stop()
                            onSave(selection.saved())
                            onDismiss()
                        },
                    ) {
                        Text(ui(R.string.save))
                    }
                }
            }
        }
    }
}

/** A Start or End field: a typed time, taken with Done or at Save. */
@Composable
private fun RowScope.TrimField(
    label: String,
    value: String,
    tag: String,
    onValue: (String) -> Unit,
    onDone: () -> Unit,
) {
    OutlinedTextField(
        value,
        onValue,
        Modifier.weight(1f).testTag(tag),
        label = { Text(label) },
        singleLine = true,
        textStyle = MaterialTheme.typography.bodyMedium.copy(fontFamily = FontFamily.Monospace),
        keyboardOptions =
            KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { onDone() }),
    )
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
