// The composer (papo-compose-design §6) and what floats on it: the opening/catch-up pill,
// completions, typing, then Attach beside the text pill. The pill holds the tray, the reply or edit
// bar, the field (or the recorder), Emoji, GIF and the slot. The draft, sending and recording are
// `ConversationComposer`'s; an edit's draft is `MessageEdit`'s.

package io.github.chriexpe.papo.compose

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Reply
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiTimelineItem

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
    onEmoji: () -> Unit,
    onGif: () -> Unit,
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
    // Back leaves an edit, the chat draft as it was.
    androidx.activity.compose.BackHandler(edit != null) { onEditDone() }
    // An edit fills the field with the message once it is read, and takes the keyboard.
    LaunchedEffect(edit) {
        if (edit != null) {
            edit.load()
            focusRequester.requestFocus()
            keyboard?.show()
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
            composer.canSend -> SlotFace.Send
            appearance.voiceMessages -> SlotFace.Mic
            // Voice messages off and nothing to send: the slot is left out (§6).
            else -> null
        }
    // GIF steps aside while there is text or a tile, and while editing (§6); Emoji stays.
    val showGif = edit == null && draft.text.isEmpty() && composer.tiles.isEmpty()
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
                                                onFocusChange = { focused = it },
                                                animationsAllowed = appearance.animations,
                                                enabled = edit?.busy != true,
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
                                                ui(R.string.emoji_and_stickers),
                                                onEmoji,
                                            )
                                            if (showGif)
                                                ActionButton(
                                                    Icons.Outlined.GifBox,
                                                    ui(R.string.gif_picker),
                                                    onGif,
                                                )
                                        },
                                    )
                            }
                            // The slot stays one control while its face changes, so a hold on
                            // Mic still ends the recording when it lets go.
                            face?.let {
                                // Level with Emoji and GIF, which sit inside the field's inset.
                                Box(Modifier.padding(bottom = dimensions.surfaceInset)) {
                                    ComposerSlot(
                                        it,
                                        enabled = composer.unsettled == 0 && edit?.busy != true,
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

@Composable
private fun ActionButton(icon: ImageVector, label: String, onClick: () -> Unit) {
    IconButton(onClick = onClick, modifier = Modifier.size(ACTION)) {
        Icon(icon, label, Modifier.size(22.dp), tint = PapoTheme.colors.textSecondary)
    }
}

/** A bar on top of the field (reply, edit): its icon, its line, and ✕. */
@Composable
private fun ComposerBar(
    icon: ImageVector,
    text: String,
    closeLabel: String,
    onClose: () -> Unit,
    tag: String,
    modifier: Modifier = Modifier,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Row(
        modifier.fillMaxWidth().testTag(tag).padding(start = 16.dp, top = look.spaceXs),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, Modifier.size(16.dp), tint = colors.link)
        Text(
            text,
            Modifier.weight(1f).padding(start = look.spaceMd),
            style = look.type.smallMedium,
            color = colors.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        IconButton(onClick = onClose) {
            Icon(Icons.Outlined.Close, closeLabel, Modifier.size(18.dp), tint = colors.textMuted)
        }
    }
}

/** The reply bar: "Reply to name: text"; a tap opens the original. */
@Composable
private fun ReplyBar(
    scope: AccountScope,
    composer: ConversationComposer,
    rows: List<FfiTimelineItem>,
    onOpenOriginal: (String) -> Unit,
) {
    val reply = composer.reply ?: return
    val original =
        remember(rows.size, reply) {
            rows.firstNotNullOfOrNull { row ->
                (row as? FfiTimelineItem.Message)
                    ?.takeIf { it.id == reply }
                    ?.let { scope.replyLine(it) }
            }
        }
    ComposerBar(
        Icons.AutoMirrored.Outlined.Reply,
        original ?: ui(R.string.reply_to_message),
        ui(R.string.cancel_reply),
        onClose = { composer.replyTo(null) },
        tag = "composer-reply",
        modifier =
            Modifier.clickable(
                role = Role.Button,
                onClickLabel = ui(R.string.open_original_message),
            ) {
                onOpenOriginal(reply)
            },
    )
}

/** The custom cards waiting with the message, and whether they need attention. */
@Composable
private fun EmbedsChip(composer: ConversationComposer, onOpen: () -> Unit) {
    if (composer.embeds.isEmpty()) return
    val valid = embedIssues(composer.embeds, composer.tiles.embedFiles()).isEmpty()
    val label =
        uiQuantity(
            if (valid) R.plurals.embed_draft_count else R.plurals.embed_draft_needs_attention,
            composer.embeds.size,
        )
    ChipRow(
        Modifier.testTag("composer-embeds"),
        contentPadding = PaddingValues(horizontal = 12.dp),
    ) {
        chip(
            "embeds",
            label = { label },
            selected = false,
            onClick = onOpen,
            size = ChipSize.InPicker,
            leading = {
                Icon(
                    if (valid) Icons.Outlined.ViewAgenda else Icons.Outlined.WarningAmber,
                    null,
                    Modifier.size(16.dp),
                    tint = if (valid) PapoTheme.colors.textSecondary else PapoTheme.colors.warning,
                )
            },
        )
    }
}

/** Loading earlier unread messages, or opening an original: progress with Cancel. */
@Composable
private fun OpeningPill(seeking: Boolean, onCancel: () -> Unit) {
    val look = PapoTheme.look
    GlassPill(Modifier.fillMaxWidth().padding(bottom = 8.dp), shape = look.pillShape) {
        Row(
            Modifier.padding(start = 16.dp, end = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
            Text(
                if (seeking) ui(R.string.loading_earlier_unread_messages)
                else ui(R.string.opening_original_message),
                style = look.type.small,
                modifier = Modifier.weight(1f),
            )
            TextButton(onClick = onCancel) {
                Text(ui(R.string.cancel), color = PapoTheme.colors.link)
            }
        }
    }
}

/** The reply strip's "Reply to name: text" line for a message in this window. */
private fun AccountScope.replyLine(row: FfiTimelineItem.Message): String {
    val item = messageItem(row)
    val author =
        if (item.personAuthor) memberName(item.authorId) ?: ui(R.string.someone) else item.author
    return ui(R.string.reply_to_1_s_2_s, author, snippetText(row.message.snippet(row.content)))
}
