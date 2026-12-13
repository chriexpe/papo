package io.github.chriexpe.papo.compose

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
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

/*
 * What the audio and video editors share (`docs` §14.10): the trim being edited (the SDK's
 * `FfiTrimSelection`, drawn again on each change), its Start and End fields and Reset, the Play
 * row, and the full-screen frame with its header and Cancel / Save footer (Back, the arrow and
 * Cancel all leave without saving). The stage and the rest are each editor's own.
 */

/**
 * One trim being edited: the SDK's selection, and the Start and End fields as typed. The selection
 * is not observable, so each change counts in [changes] for the screen to read again.
 */
@Stable
internal class TrimEditing(val selection: FfiTrimSelection) {
    var changes by mutableIntStateOf(0)
        private set

    var start by mutableStateOf(formatTrimTime(selection.kept().startUs))
    var end by mutableStateOf(formatTrimTime(selection.kept().endUs))

    val kept: FfiTrimRange
        get() = changes.let { selection.kept() }

    val playheadUs: ULong
        get() = changes.let { selection.playheadUs() }

    /** The kept part as it would be saved now, none for the whole (typed times not taken). */
    val trim: FfiTrimRange?
        get() = changes.let { selection.saved() }

    /** Something changed the selection: draw it again. */
    fun changed() {
        changes++
    }

    /** A drag or Reset moved the handles: both fields show them. */
    fun showKept() {
        val now = selection.kept()
        start = formatTrimTime(now.startUs)
        end = formatTrimTime(now.endUs)
        changed()
    }

    /**
     * Takes the time typed in [handle]'s field; a field left as shown leaves its handle on its
     * frame. Only this field shows its handle again; the other keeps what is typed in it.
     */
    fun commit(handle: FfiTrimHandle) {
        val typed = if (handle == FfiTrimHandle.START) start else end
        val now = selection.kept()
        val shownUs = if (handle == FfiTrimHandle.START) now.startUs else now.endUs
        if (typed != formatTrimTime(shownUs))
            parseTrimTime(typed)?.let { selection.set(handle, it) }
        val after = selection.kept()
        if (handle == FfiTrimHandle.START) start = formatTrimTime(after.startUs)
        else end = formatTrimTime(after.endUs)
        changed()
    }

    /** Both typed times taken, as Save does; the kept part, none for the whole. */
    fun saved(): FfiTrimRange? {
        commit(FfiTrimHandle.START)
        commit(FfiTrimHandle.END)
        return selection.saved()
    }

    fun reset() {
        selection.reset()
        showKept()
    }
}

/** A [TrimEditing] of [grid] from [initial], for [key]'s editor; closed when it leaves. */
@Composable
internal fun rememberTrimEditing(
    key: String,
    grid: FfiTrimGrid,
    initial: FfiTrimRange?,
): TrimEditing {
    val editing = remember(key, grid) { TrimEditing(FfiTrimSelection(grid, initial)) }
    DisposableEffect(editing) { onDispose { editing.selection.close() } }
    return editing
}

/** Play or Pause, and how far into the kept part it is of how long. */
@Composable
internal fun TrimPlayRow(editing: TrimEditing, player: TrimPlayer) {
    val kept = editing.kept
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
        val played = editing.playheadUs.coerceIn(kept.startUs, kept.endUs) - kept.startUs
        Text(
            "${formatTrimTime(played)} / ${formatTrimTime(kept.endUs - kept.startUs)}",
            fontFamily = FontFamily.Monospace,
            style = MaterialTheme.typography.bodyMedium,
        )
    }
}

/** The Start and End fields, and Reset. */
@Composable
internal fun TrimFieldsRow(editing: TrimEditing, player: TrimPlayer) {
    val focus = LocalFocusManager.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        TrimField(ui(R.string.trim_start), editing.start, "trim-start", { editing.start = it }) {
            editing.commit(FfiTrimHandle.START)
            focus.clearFocus()
        }
        TrimField(ui(R.string.trim_end), editing.end, "trim-end", { editing.end = it }) {
            editing.commit(FfiTrimHandle.END)
            focus.clearFocus()
        }
        TextButton(
            onClick = {
                player.stop()
                editing.reset()
            }
        ) {
            Text(ui(R.string.reset))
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
 * A full-screen editor: the header titled [title] (its arrow leaves, as Back and Cancel do),
 * [content] filling the middle, and Cancel / Save at the foot; Save waits while not [canSave].
 */
@Composable
internal fun FullScreenEditor(
    title: String,
    tag: String,
    onDismiss: () -> Unit,
    canSave: Boolean = true,
    onSave: () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    Dialog(
        onDismissRequest = onDismiss,
        properties =
            DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Column(Modifier.fillMaxSize().navigationBarsPadding().imePadding().testTag(tag)) {
                SettingsHeader(title, onDismiss)
                Column(Modifier.weight(1f), content = content)
                Row(
                    Modifier.fillMaxWidth().padding(16.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    OutlinedButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) {
                        Text(ui(R.string.cancel))
                    }
                    Button(
                        modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("trim-save"),
                        enabled = canSave,
                        onClick = onSave,
                    ) {
                        Text(ui(R.string.save))
                    }
                }
            }
        }
    }
}
