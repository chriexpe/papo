package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import dev.chrisbanes.haze.HazeState
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.SettingsPageHeader
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop

/**
 * The shell every media editor shares (`docs/design.md` §14.10's dialog shell, as a phone page):
 * the page's glass header with [title] and, at its end, [about] (the file and its size); [content];
 * then the foot, [note] in mono saying what will be sent, and Cancel and [saveLabel] across the
 * width. Back, ← and Cancel leave through [onDismiss], except while [busy]; Save waits while [busy]
 * or not [canSave]. The content arranges its own scrolling, so a stage can stay put.
 */
@Composable
internal fun EditorShell(
    title: String,
    tag: String,
    onDismiss: () -> Unit,
    onSave: () -> Unit,
    about: String? = null,
    note: String? = null,
    canSave: Boolean = true,
    busy: Boolean = false,
    saveLabel: String = ui(R.string.save),
    saveTag: String,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val leave = { if (!busy) onDismiss() }
    Dialog(
        onDismissRequest = leave,
        properties =
            DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        // The header's glass reads what scrolls under it, as a settings page's does.
        val haze = remember { HazeState() }
        CompositionLocalProvider(LocalHaze provides haze) {
            Column(
                Modifier.fillMaxSize()
                    .background(colors.surfacePanel)
                    .navigationBarsPadding()
                    .imePadding()
                    .testTag(tag)
            ) {
                SettingsPageHeader(title, about, leave)
                Column(
                    Modifier.weight(1f).fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(look.spaceMd),
                    content = content,
                )
                Column(Modifier.padding(horizontal = look.spaceLg, vertical = look.spaceMd)) {
                    if (note != null) SettingsNote(note, mono = true)
                    SheetButtonPair(
                        saveLabel,
                        onAction = onSave,
                        onCancel = leave,
                        container = colors.accent,
                        content = colors.accentOn,
                        busy = busy,
                        actionEnabled = canSave,
                        actionTag = saveTag,
                    )
                }
            }
        }
    }
}

/** An editor's scrolling middle: the page's side margins and spacing. */
@Composable
internal fun ColumnScope.EditorBody(content: @Composable ColumnScope.() -> Unit) {
    val look = PapoTheme.look
    Column(
        Modifier.weight(1f)
            .fillMaxWidth()
            .glassBackdrop(LocalHaze.current)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = look.spaceLg),
        verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        content = content,
    )
}
