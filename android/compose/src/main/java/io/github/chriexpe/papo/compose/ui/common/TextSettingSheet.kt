// A text setting's sheet (papo-compose-design §8.1, Christian 2026-12-12): its field and its own
// Save. It opens with the keyboard up, and the keyboard pushes it up. While the save runs the sheet
// waits; a failure keeps it open with one line in danger, and the row keeps the confirmed value.
// Profile and the server settings use it; what is saved, and how, is the caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.composer.EmojiTab
import io.github.chriexpe.papo.compose.ui.composer.composerToken
import io.github.chriexpe.papo.compose.ui.icons.EmojiEmotions
import io.github.chriexpe.papo.compose.ui.messages.emoji
import io.github.chriexpe.papo.compose.ui.messages.token
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * Edits [initial] under [title]. [placeholder] shows while the field is empty and names it; [note]
 * says what the setting does. [multiline] gives the field room for a paragraph. [onDraft] follows
 * the typing, for a preview; [onSave] gets the text and closes the sheet once it returns.
 * [validate] gives a reason the text cannot be saved, or null; Save waits until it is null and the
 * text changed. [stopAt] keeps the sheet under a pinned preview. With [emoji], a 😊 beside the
 * field turns the sheet into that server's emoji picker (one thing at a time, §4), and a pick goes
 * in at the cursor.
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
    emoji: AccountScope? = null,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val coroutines = rememberCoroutineScope()
    val focus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    var field by remember { mutableStateOf(TextFieldValue(initial, TextRange(initial.length))) }
    val draft = field.text
    var picking by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val problem = validate(draft)
    // The field takes focus once the sheet is laid out, so the keyboard comes up with it, and
    // again on the way back from the emoji picker.
    LaunchedEffect(picking) {
        if (picking) return@LaunchedEffect
        withFrameNanos {}
        focus.requestFocus()
        keyboard?.show()
    }
    PapoSheet(
        onDismiss = onDismiss,
        title = if (picking) ui(R.string.emoji) else title,
        onBack = if (picking) ({ picking = false }) else null,
        stopAt = stopAt,
        dismissible = !busy,
    ) {
        if (picking && emoji != null) {
            val window = LocalConfiguration.current.screenHeightDp.dp
            EmojiTab(
                emoji,
                showFavorites = false,
                onPick = { choice ->
                    val token = choice.composerToken(emoji)
                    val start = field.selection.min
                    val end = field.selection.max
                    field =
                        TextFieldValue(
                            field.text.replaceRange(start, end, token),
                            TextRange(start + token.length),
                        )
                    onDraft(field.text)
                    picking = false
                },
                onDetail = {},
                modifier = Modifier.fillMaxWidth().height(window * 0.6f),
            )
            return@PapoSheet
        }
        Column(
            modifier.testTag("text-setting-sheet"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            WellField(
                field,
                {
                    field = it
                    error = ""
                    onDraft(it.text)
                },
                placeholder,
                Modifier.focusRequester(focus).testTag("text-setting-field"),
                enabled = !busy,
                password = secret,
                singleLine = !multiline,
                minLines = if (multiline) 3 else 1,
                trailing =
                    emoji?.let {
                        {
                            IconButton(enabled = !busy, onClick = { picking = true }) {
                                Icon(
                                    Icons.Outlined.EmojiEmotions,
                                    ui(R.string.emoji),
                                    tint = colors.textSecondary,
                                )
                            }
                        }
                    },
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
