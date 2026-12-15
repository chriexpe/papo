package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiTrimGrid
import com.papo.sdk.generated.FfiTrimHandle
import com.papo.sdk.generated.FfiTrimRange
import com.papo.sdk.generated.FfiTrimSelection
import com.papo.sdk.generated.formatTrimTime
import com.papo.sdk.generated.parseTrimTime
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.typed
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.filled.Pause
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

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
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val kept = editing.kept
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
    ) {
        IconButton(
            onClick = { if (player.playing) player.stop() else player.play() },
            modifier =
                Modifier.size(PLAY_BUTTON)
                    .clip(CircleShape)
                    .background(colors.accent)
                    .testTag("trim-play"),
        ) {
            Icon(
                if (player.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                ui(if (player.playing) R.string.trim_pause else R.string.trim_play),
                tint = colors.accentOn,
            )
        }
        val played = editing.playheadUs.coerceIn(kept.startUs, kept.endUs) - kept.startUs
        Text(
            "${formatTrimTime(played)} / ${formatTrimTime(kept.endUs - kept.startUs)}",
            style = look.type.mono,
            color = colors.textSecondary,
        )
    }
}

/** Play's circle: the touch target's own size. */
private val PLAY_BUTTON = 44.dp

/** The Start and End fields, and Reset. */
@Composable
internal fun TrimFieldsRow(editing: TrimEditing, player: TrimPlayer) {
    val focus = LocalFocusManager.current
    val look = PapoTheme.look
    // On the rows' backing, as a block of the page, so the wells read against it.
    Row(
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(look.blockOuter))
            .background(PapoTheme.colors.surfaceTile)
            .padding(look.spaceMd),
        verticalAlignment = Alignment.Bottom,
        horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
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
            },
            modifier = Modifier.heightIn(min = 44.dp),
        ) {
            Text(ui(R.string.reset), style = look.type.bodyStrong, color = PapoTheme.colors.accent)
        }
    }
}

/** A Start or End field: its name over a well holding a typed time, taken with Done or at Save. */
@Composable
private fun RowScope.TrimField(
    label: String,
    value: String,
    tag: String,
    onValue: (String) -> Unit,
    onDone: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(look.spaceXs)) {
        Text(
            label,
            Modifier.padding(horizontal = look.spaceMd),
            style = look.type.small,
            color = colors.textMuted,
        )
        WellField(
            value,
            onValue,
            label,
            Modifier.testTag(tag),
            keyboard =
                KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Done),
            actions = KeyboardActions(onDone = { onDone() }),
        )
    }
}
