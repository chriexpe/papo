// The composer (papo-compose-design §6) and what floats on it: the opening/catch-up pill,
// completions, typing, then Attach beside the text pill. The pill holds the tray, the reply or edit
// bar, the field (or the recorder), Emoji, GIF and the slot. The draft, sending and recording are
// `ConversationComposer`'s; an edit's draft is `MessageEdit`'s.

package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiTimelineItem
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.ConversationComposer
import io.github.chriexpe.papo.compose.composer.MessageEdit
import io.github.chriexpe.papo.compose.composer.embedFiles
import io.github.chriexpe.papo.compose.composer.embedIssues
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.conversation.TypingIndicator
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.GifBox
import io.github.chriexpe.papo.compose.ui.icons.SentimentSatisfiedAlt
import io.github.chriexpe.papo.compose.ui.media.activity
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** A button beside the field: Emoji and GIF are each this wide. */
private val ACTION = 44.dp

/** The text pill's least height (§6). */
private val PILL_MIN = 48.dp

@Composable
internal fun BoxScope.ConversationComposerBar(
    scope: AccountScope,
    channelId: String,
    channelName: String,
    direct: Boolean,
    composer: ConversationComposer,
    rows: List<FfiTimelineItem>,
    opening: Boolean,
    seeking: Boolean,
    focusRequester: FocusRequester,
    /** The message being edited in the composer, if one is. */
    edit: MessageEdit?,
    onEditDone: () -> Unit,
    onCancelOpening: () -> Unit,
    onOpenOriginal: (String) -> Unit,
    onSent: () -> Unit,
    /** The picker's open tab, if it is open; its buttons show it. */
    pickerTab: PickerTab?,
    onPicker: (PickerTab) -> Unit,
    onFieldFocus: () -> Unit,
    onHeight: (Dp) -> Unit,
) {
    val dimensions = LocalUiDimensions.current
    val density = LocalDensity.current
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    val appearance = LocalClientPreferences.current
    val context = LocalContext.current
    val focusManager = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    var focused by remember(channelId) { mutableStateOf(false) }
    var options by remember(channelId) { mutableStateOf<String?>(null) }
    var embedEditor by remember(channelId) { mutableStateOf(false) }
    val recording = composer.recorder.shown
    val draft = edit?.draft ?: composer.draft
    // As before: cards that break the backend's rules open the editor instead of sending.
    fun requestSend() {
        if (embedIssues(composer.embeds, composer.tiles.embedFiles()).isNotEmpty())
            embedEditor = true
        else composer.send(onSent)
    }
    val microphone =
        androidx.activity.compose.rememberLauncherForActivityResult(
            androidx.activity.result.contract.ActivityResultContracts.RequestPermission()
        ) { allowed ->
            if (allowed) composer.recorder.start()
            else composer.note(ui(R.string.microphone_permission_description))
        }
    fun record() {
        val granted =
            context.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) ==
                android.content.pm.PackageManager.PERMISSION_GRANTED
        if (granted) composer.recorder.start()
        else microphone.launch(android.Manifest.permission.RECORD_AUDIO)
    }
    // The keyboard goes away while the recorder takes the field's place.
    LaunchedEffect(recording != null) {
        if (recording != null) {
            focusManager.clearFocus()
            keyboard?.hide()
        }
    }
    // An edit fills the field with the message once it is read, and takes the keyboard.
    LaunchedEffect(edit) {
        if (edit != null) {
            edit.load()
            // While recording the field is the recorder: nothing to focus. The field is enabled
            // again only once the text is in, so focus waits one frame for it.
            withFrameNanos {}
            if (composer.recorder.shown == null) {
                focusRequester.requestFocus()
                keyboard?.show()
            }
        }
    }
    if (embedEditor)
        EmbedDraftEditor(
            composer.embeds,
            composer.tiles.embedFiles(),
            onApply = {
                composer.replaceEmbeds(it)
                embedEditor = false
            },
            onDismiss = { embedEditor = false },
        )
    options?.let { key ->
        val tile = composer.tiles.firstOrNull { it.key == key }
        if (tile == null) options = null
        else
            AttachmentOptions(
                tile,
                composer,
                onApply = { changed -> composer.change(key) { changed } },
                onDismiss = { options = null },
            )
    }
    val face =
        when {
            recording != null -> SlotFace.Stop
            edit != null -> SlotFace.Save
            // Send stays, with its progress, while files are still being read in.
            composer.canSend || composer.unsettled > 0 -> SlotFace.Send
            appearance.voiceMessages -> SlotFace.Mic
            // Voice messages off and nothing to send: the slot is left out (§6).
            else -> null
        }
    // GIF stays beside Emoji, with or without text (Christian, 2026-12-12); an edit cannot take a
    // GIF, so it steps aside while editing (§6).
    val showGif = edit == null
    Column(
        Modifier.align(Alignment.BottomCenter)
            .fillMaxWidth()
            .onSizeChanged { onHeight(with(density) { it.height.toDp() }) }
            .testTag("chat-composer")
            .padding(dimensions.composerPadding)
    ) {
        if (opening || seeking) OpeningPill(seeking, onCancelOpening)
        if (focused)
            ComposerSuggestions(draft, scope, channelId) {
                if (edit != null) edit.draft = it else composer.update(it)
            }
        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(dimensions.composerGap),
            verticalAlignment = Alignment.Bottom,
        ) {
            // While editing only the text is edited: no Attach (§6).
            if (edit == null)
                AttachButton(
                    composer,
                    enabled = composer.unsettled == 0 && recording == null,
                    onEmbed = { embedEditor = true },
                )
            Column(Modifier.weight(1f)) {
                TypingIndicator(scope.typingNames(channelId), "")
                GlassPill(shape = RoundedCornerShape(look.pillCorner(PILL_MIN))) {
                    Column {
                        when {
                            edit != null ->
                                ComposerBar(
                                    Icons.Outlined.Edit,
                                    ui(R.string.editing_message),
                                    ui(R.string.cancel_edit),
                                    onClose = onEditDone,
                                    tag = "composer-edit",
                                    // A save in flight finishes first: its end clears the edit.
                                    closeEnabled = !edit.busy,
                                )
                            composer.reply != null ->
                                ReplyBar(scope, composer, rows, onOpenOriginal)
                        }
                        if (edit == null) {
                            PendingAttachments(
                                composer.tiles,
                                enabled = composer.unsettled == 0,
                                edit = { options = it.key },
                                remove = { composer.remove(it.key) },
                                preparation = { composer.preparation(it.key) },
                            )
                            EmbedsChip(composer) { embedEditor = true }
                        }
                        Row(
                            Modifier.fillMaxWidth().heightIn(min = PILL_MIN),
                            verticalAlignment = Alignment.Bottom,
                        ) {
                            Box(Modifier.weight(1f)) {
                                if (recording != null)
                                    RecorderField(
                                        composer.recorder,
                                        recording,
                                        Modifier.fillMaxWidth()
                                            .heightIn(min = PILL_MIN)
                                            .padding(start = look.spaceXs),
                                    )
                                else
                                    AdaptiveComposer(
                                        draft = draft,
                                        editor = { inputModifier, markdown ->
                                            ComposerInput(
                                                draft,
                                                scope,
                                                placeholder(composer, edit, direct, channelName),
                                                onChange = {
                                                    if (edit != null) edit.draft = it
                                                    else composer.update(it)
                                                },
                                                modifier =
                                                    inputModifier.focusRequester(focusRequester),
                                                markdown = markdown,
                                                // Enter keeps a newline while editing.
                                                onSubmit =
                                                    if (appearance.enterToSend && edit == null)
                                                        ({ requestSend() })
                                                    else null,
                                                onFocusChange = {
                                                    focused = it
                                                    if (it) onFieldFocus()
                                                },
                                                animationsAllowed = appearance.animations,
                                                // An edit's field waits for the message's text,
                                                // and holds still while it saves.
                                                enabled =
                                                    edit == null || (edit.loaded && !edit.busy),
                                                // As before: only where everyone can be
                                                // mentioned, never in a direct conversation.
                                                highlightEveryone =
                                                    !direct && scope.everyoneMessage,
                                            )
                                        },
                                        actionWidth = ACTION * (if (showGif) 2 else 1),
                                        actions = {
                                            ActionButton(
                                                Icons.Outlined.SentimentSatisfiedAlt,
                                                ui(R.string.picker_emoji),
                                                open = pickerTab == PickerTab.Emoji,
                                            ) {
                                                onPicker(PickerTab.Emoji)
                                            }
                                            if (showGif)
                                                ActionButton(
                                                    Icons.Outlined.GifBox,
                                                    ui(R.string.picker_gifs),
                                                    open = pickerTab == PickerTab.Gif,
                                                ) {
                                                    onPicker(PickerTab.Gif)
                                                }
                                        },
                                    )
                            }
                            // The slot stays one control while its face changes, so a hold on
                            // Mic still ends the recording when it lets go.
                            face?.let {
                                Box {
                                    ComposerSlot(
                                        it,
                                        enabled =
                                            when {
                                                recording != null -> true
                                                edit != null -> edit.canSave
                                                else -> composer.unsettled == 0
                                            },
                                        busy = composer.unsettled > 0,
                                        onSend = ::requestSend,
                                        onSave = { edit?.save(onEditDone) },
                                        onRecord = ::record,
                                        onStop = { composer.recorder.stop() },
                                    )
                                }
                            }
                        }
                        val problem = edit?.error?.ifBlank { null } ?: composer.problem
                        if (problem.isNotBlank())
                            Text(
                                problem,
                                color = colors.danger,
                                style = look.type.small,
                                modifier = Modifier.padding(start = 18.dp, bottom = 8.dp),
                            )
                        // A refused message newer typing kept the editor from taking back.
                        if (edit == null && composer.refusedCount > 0)
                            Row(
                                Modifier.padding(start = 10.dp, bottom = 4.dp),
                                horizontalArrangement = Arrangement.spacedBy(4.dp),
                            ) {
                                TextButton(onClick = composer::restoreRefused) {
                                    Text(ui(R.string.restore_unsent_message), color = colors.link)
                                }
                                TextButton(onClick = composer::discardRefused) {
                                    Text(ui(R.string.discard_unsent_message), color = colors.link)
                                }
                            }
                    }
                }
            }
        }
    }
}

/** The field's hint: "Message #channel", or "Add a message" beside tiles (§6). */
@Composable
private fun placeholder(
    composer: ConversationComposer,
    edit: MessageEdit?,
    direct: Boolean,
    channelName: String,
): String =
    when {
        edit != null -> ui(R.string.message)
        composer.tiles.isNotEmpty() -> ui(R.string.composer_add)
        else -> ui(R.string.message_to, if (direct) channelName else "#$channelName")
    }

/** Emoji or GIF: a picker tab. The open one is the link colour on accent.soft (§16.1). */
@Composable
private fun ActionButton(icon: ImageVector, label: String, open: Boolean, onClick: () -> Unit) {
    val colors = PapoTheme.colors
    Box(
        Modifier.size(ACTION)
            .clip(PapoTheme.look.pillShape)
            .background(
                if (open) colors.accentSoft else androidx.compose.ui.graphics.Color.Transparent
            )
            .clickable(role = Role.Tab, onClick = onClick)
            .semantics {
                contentDescription = label
                selected = open
            },
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            icon,
            null,
            Modifier.size(22.dp),
            tint = if (open) colors.link else colors.textSecondary,
        )
    }
}
