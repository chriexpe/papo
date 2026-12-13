// A text setting's sheet (papo-compose-design §8.1, Christian 2026-12-12): its field and its own
// Save. It opens with the keyboard up, and the keyboard pushes it up. While the save runs the sheet
// waits; a failure keeps it open with one line in danger, and the row keeps the confirmed value.
// Profile and the server settings use it; what is saved, and how, is the caller's.

package io.github.chriexpe.papo.compose

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * Edits [initial] under [title]. [placeholder] shows while the field is empty and names it; [note]
 * says what the setting does. [multiline] gives the field room for a paragraph. [onDraft] follows
 * the typing, for a preview; [onSave] gets the text and closes the sheet once it returns.
 * [validate] gives a reason the text cannot be saved, or null; Save waits until it is null and the
 * text changed. [stopAt] keeps the sheet under a pinned preview.
 */
@Composable
internal fun TextSettingSheet(
    title: String,
    initial: String,
    placeholder: String,
    onSave: suspend (String) -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    note: String? = null,
    multiline: Boolean = false,
    secret: Boolean = false,
    stopAt: Dp? = null,
    onDraft: (String) -> Unit = {},
    validate: (String) -> String? = { null },
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val coroutines = rememberCoroutineScope()
    val focus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    var draft by remember { mutableStateOf(initial) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val problem = validate(draft)
    // The field takes focus once the sheet is laid out, so the keyboard comes up with it.
    LaunchedEffect(Unit) {
        withFrameNanos {}
        focus.requestFocus()
        keyboard?.show()
    }
    PapoSheet(
        onDismiss = onDismiss,
        title = title,
        stopAt = stopAt,
        dismissible = !busy,
    ) {
        Column(
            modifier.testTag("text-setting-sheet"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            WellField(
                draft,
                {
                    draft = it
                    error = ""
                    onDraft(it)
                },
                placeholder,
                Modifier.focusRequester(focus).testTag("text-setting-field"),
                enabled = !busy,
                password = secret,
                singleLine = !multiline,
                minLines = if (multiline) 3 else 1,
            )
            val line = error.ifBlank { problem.takeIf { draft != initial }.orEmpty() }
            if (line.isNotBlank()) Text(line, style = look.type.small, color = colors.danger)
            else if (note != null) Text(note, style = look.type.small, color = colors.textMuted)
            SheetButton(
                ui(R.string.save),
                onClick = {
                    val chosen = draft
                    busy = true
                    error = ""
                    coroutines.launch {
                        try {
                            onSave(chosen)
                            onDismiss()
                        } catch (cancellation: CancellationException) {
                            throw cancellation
                        } catch (_: Exception) {
                            error = ui(R.string.couldn_t_save_changes)
                        } finally {
                            busy = false
                        }
                    }
                },
                container = colors.accent,
                content = colors.accentOn,
                modifier = Modifier.fillMaxWidth().testTag("text-setting-save"),
                enabled = draft != initial && problem == null && !busy,
                busy = busy,
            )
        }
    }
}
