// A message's sheet (papo-compose-design §5) and its steps (who reacted, Delete's and Retry's
// confirmations), what it asks the screen to do, and setting a reaction. Its rows are
// `MessageSheetParts`'; the SDK calls behind them are `MessageOperations`'.

package io.github.chriexpe.papo.compose.ui.messages

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.sp
import com.papo.sdk.generated.FfiBlock
import com.papo.sdk.generated.FfiDeleteAs
import com.papo.sdk.generated.FfiInline
import com.papo.sdk.generated.FfiLinkPreview
import com.papo.sdk.generated.FfiMessagePresentation
import com.papo.sdk.generated.FfiMessageTarget
import com.papo.sdk.generated.FfiPinChange
import com.papo.sdk.generated.FfiReactionEmoji
import com.papo.sdk.generated.FfiReactionIntent
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ConfirmStep
import io.github.chriexpe.papo.compose.ui.common.Confirmation
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.conversation.dayLabel
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.conversation.timeLabel
import io.github.chriexpe.papo.compose.ui.media.QuickPreview
import io.github.chriexpe.papo.compose.ui.navigation.nowMicros
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import java.util.UUID
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/** A reaction chip's emoji as the SDK names it. */
internal fun MessageReaction.emoji(): FfiReactionEmoji =
    emojiId?.let { FfiReactionEmoji.Custom(it) } ?: FfiReactionEmoji.Unicode(unicode.orEmpty())

/**
 * Adds or removes this account's [emoji] on a message. The SDK queues it durably and coalesces a
 * quick toggle back; the row shows the result when the server confirms it.
 */
internal suspend fun AccountScope.setReaction(
    channelId: String,
    messageId: String,
    emoji: FfiReactionEmoji,
    add: Boolean,
) {
    runCatching {
        session
            .reactions()
            .set(
                FfiReactionIntent(
                    channelId,
                    FfiMessageTarget.Remote(messageId),
                    emoji,
                    add,
                    UUID.randomUUID().toString(),
                    nowMicros(),
                )
            )
    }
}

/** What the sheet asks the screen to do after it closes. */
internal sealed interface MessageSheetResult {
    data class Reply(val id: String) : MessageSheetResult

    data class Edit(val message: MessageItem) : MessageSheetResult

    /** Edit the message's custom cards, starting at the one at [index]. */
    data class EditEmbeds(val message: MessageItem, val index: Int) : MessageSheetResult

    data class MoreReactions(val id: String) : MessageSheetResult
}

/** The steps a row turns the sheet into (§4, one thing at a time). */
private enum class MessageStep {
    Main,
    Reactions,
    Delete,
    Retry,
}

/**
 * A message's sheet (papo-compose-design §5): a caption, seven reaction cells (your six most used
 * and More emoji), up to four tiles (Reply, Edit, Pin, Copy text), the links and copies as rows,
 * and Delete last and apart. An unsent message gets a short sheet: Retry, Copy text, Discard. Only
 * what the SDK says this account may do shows. [standalone] is a message shown outside its
 * conversation (search, pins), which has no reactions, Reply or Edit here.
 */
@Composable
internal fun MessageActionsSheet(
    scope: AccountScope,
    channelId: String,
    message: MessageItem,
    pinned: Boolean?,
    /** The embed whose card was long pressed, if one was. */
    embed: String? = null,
    standalone: Boolean = false,
    onDismiss: () -> Unit,
    onResult: (MessageSheetResult) -> Unit = {},
) {
    // As before: a custom card's long press makes Edit edit that card; a link card is text's.
    val cardIndex =
        remember(message.message, embed) {
            embed?.let { id ->
                message.message
                    ?.snapshot()
                    ?.embeds
                    .orEmpty()
                    .filter { it.sourceType == "custom" }
                    .indexOfFirst { it.id == id }
                    .takeIf { it >= 0 }
            }
        }
    val readers =
        remember(message.message, embed) {
            message.message
                ?.let { runCatching { it.linkPreviews() }.getOrNull() }
                .orEmpty()
                .take(3)
                .filterIsInstance<FfiLinkPreview.Card>()
                .mapNotNull {
                    val card = it.card.snapshot()
                    if (card.opensPreview && (embed == null || embed == card.embedId))
                        it.card to card
                    else null
                }
        }
    var reading by remember(message.id, embed) { mutableStateOf<String?>(null) }
    readers
        .firstOrNull { it.second.embedId == reading }
        ?.let { (source, card) ->
            QuickPreview(scope, source, card, onDismiss)
            return
        }
    val presentation by
        produceState<FfiMessagePresentation?>(null, message.message, pinned) {
            val source = message.message
            value =
                if (source == null || message.pending) null
                else runCatching { scope.session.messagePresentation(source, pinned) }.getOrNull()
        }
    var step by remember(message.id) { mutableStateOf(MessageStep.Main) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val coroutines = rememberCoroutineScope()
    fun finish(result: MessageSheetResult) {
        onDismiss()
        onResult(result)
    }
    val deleteAs = presentation?.actions?.delete?.takeIf { it != FfiDeleteAs.UNSUPPORTED }
    // Pinning waits for the server: the sheet closes once it took it, or says it couldn't.
    fun pin(change: FfiPinChange) {
        if (busy) return
        busy = true
        error = ""
        coroutines.launch {
            try {
                val operations = scope.session.operations()
                if (change == FfiPinChange.PIN) operations.pinMessage(channelId, message.id)
                else operations.unpinMessage(channelId, message.id)
                onDismiss()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                error = ui(R.string.pin_failed)
            } finally {
                busy = false
            }
        }
    }
    PapoSheet(
        onDismiss = onDismiss,
        dismissible = !busy,
        title =
            when (step) {
                MessageStep.Main -> null
                MessageStep.Reactions -> ui(R.string.reactions)
                MessageStep.Delete -> ui(R.string.delete_this_message)
                MessageStep.Retry -> ui(R.string.retry_sending_question)
            },
        onBack = if (step == MessageStep.Main) null else ({ step = MessageStep.Main }),
        rows = step == MessageStep.Main,
    ) {
        when (step) {
            MessageStep.Main ->
                Column(
                    Modifier.verticalScroll(rememberScrollState()).testTag("message-actions"),
                    verticalArrangement = Arrangement.spacedBy(PapoTheme.look.spaceMd),
                ) {
                    Caption(message)
                    if (message.unsent)
                        UnsentActions(
                            scope,
                            message,
                            onRetry = {
                                if (message.operationDelivery == Delivery.Unknown)
                                    step = MessageStep.Retry
                                else {
                                    scope.retrySending(message, acceptDuplicate = false)
                                    onDismiss()
                                }
                            },
                            onDiscard = {
                                message.operationId?.let { operation ->
                                    scope.work.launch {
                                        runCatching { scope.session.outgoing().discard(operation) }
                                    }
                                }
                                onDismiss()
                            },
                            onDone = onDismiss,
                        )
                    else
                        SentActions(
                            scope,
                            channelId,
                            message,
                            presentation,
                            standalone,
                            cardIndex,
                            previews = readers.map { it.second },
                            onPreview = { reading = it },
                            onResult = ::finish,
                            onReactions = { step = MessageStep.Reactions },
                            onDelete = {
                                error = ""
                                step = MessageStep.Delete
                            },
                            onPin = ::pin,
                            pinning = busy,
                            onDone = onDismiss,
                        )
                    if (error.isNotBlank())
                        Text(
                            error,
                            Modifier.padding(horizontal = PapoTheme.look.spaceXs),
                            style = PapoTheme.look.type.small,
                            color = PapoTheme.colors.danger,
                        )
                }
            MessageStep.Reactions ->
                ReactionPeopleList(scope, channelId, message, initial = null, onClose = onDismiss)
            MessageStep.Delete ->
                if (deleteAs != null)
                    ConfirmStep(
                        Confirmation(
                            question = ui(R.string.delete_this_message),
                            message =
                                ui(
                                    R.string.this_removes_the_message_for_everyone_you_can_t_undo_it
                                ),
                            action = ui(R.string.delete),
                        ),
                        onConfirm = {
                            busy = true
                            error = ""
                            coroutines.launch {
                                try {
                                    scope.deleteMessage(channelId, message, deleteAs)
                                    onDismiss()
                                } catch (cancellation: CancellationException) {
                                    throw cancellation
                                } catch (_: Exception) {
                                    error = ui(R.string.delete_message_failed)
                                } finally {
                                    busy = false
                                }
                            }
                        },
                        onCancel = { step = MessageStep.Main },
                        busy = busy,
                        error = error,
                    )
            MessageStep.Retry ->
                ConfirmStep(
                    Confirmation(
                        question = ui(R.string.retry_sending_question),
                        message = ui(R.string.message_retry_confirmation),
                        action = ui(R.string.retry),
                    ),
                    onConfirm = {
                        scope.retrySending(message, acceptDuplicate = true)
                        onDismiss()
                    },
                    onCancel = { step = MessageStep.Main },
                )
        }
    }
}

/** "{author} · {day} at {time}", the day as date separators write it. */
@Composable
private fun Caption(message: MessageItem) {
    val day =
        remember(message.atMillis) {
            java.time.Instant.ofEpochMilli(message.atMillis)
                .atZone(java.time.ZoneId.systemDefault())
                .toLocalDate()
        }
    Text(
        ui(
            R.string.message_caption,
            message.authorName(),
            dayLabel(day),
            timeLabel(message.atMillis),
        ),
        Modifier.padding(horizontal = PapoTheme.look.spaceXs),
        style = PapoTheme.look.type.small,
        color = PapoTheme.colors.textMuted,
    )
}

/** A reaction as text: the glyph, or a custom emoji's :name:. */
internal fun FfiReactionEmoji.token(scope: AccountScope): String =
    when (this) {
        is FfiReactionEmoji.Custom -> scope.emojis[emojiId]?.let { ":${it.name}:" } ?: ":?:"
        is FfiReactionEmoji.Unicode -> glyph
    }

@Composable
internal fun ReactionEmojiGlyph(emoji: FfiReactionEmoji, size: Int) {
    when (emoji) {
        is FfiReactionEmoji.Custom -> CustomEmojiGlyph(emoji.emojiId, ":?:", size)
        is FfiReactionEmoji.Unicode -> Text(emoji.glyph, fontSize = (size * 0.8f).sp)
    }
}

/** Every link target in a message's content, in order. */
internal fun List<FfiBlock>.links(): List<String> = buildList {
    fun inlines(parts: List<FfiInline>) {
        parts.forEach { part ->
            when (part) {
                is FfiInline.Text -> part.link?.let(::add)
                is FfiInline.Spoiler -> inlines(part.children)
                else -> {}
            }
        }
    }
    fun blocks(list: List<FfiBlock>) {
        list.forEach { block ->
            when (block) {
                is FfiBlock.Paragraph -> inlines(block.inlines)
                is FfiBlock.Heading -> inlines(block.inlines)
                is FfiBlock.Quote -> blocks(block.blocks)
                is FfiBlock.ListBlock -> block.items.forEach { blocks(it.blocks) }
                is FfiBlock.Table ->
                    (listOf(block.header) + block.rows).forEach { row ->
                        row.cells.forEach { inlines(it.inlines) }
                    }
                else -> {}
            }
        }
    }
    blocks(this@links)
}
