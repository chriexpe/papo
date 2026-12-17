// What a message's sheet does through the SDK: delete (queued durably for the author, waited on
// for a moderator), send again, and the message as plain text for Copy text. Which actions are
// allowed is the SDK's message presentation; the sheet that offers them is `MessageActionsSheet`.

package io.github.chriexpe.papo.compose.ui.messages

import com.papo.sdk.generated.FfiBlock
import com.papo.sdk.generated.FfiDeleteAs
import com.papo.sdk.generated.FfiInline
import com.papo.sdk.generated.FfiMentionTarget
import com.papo.sdk.generated.FfiMessageTarget
import com.papo.sdk.generated.FfiOperationKind
import com.papo.sdk.generated.FfiRetryDecision
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.ui.navigation.nowMicros
import java.util.UUID
import kotlinx.coroutines.launch

/**
 * Deletes [message]. The author's own delete is queued durably by the SDK (it completes even if the
 * app closes); a moderator's waits for the server. Throws when either cannot be made.
 */
internal suspend fun AccountScope.deleteMessage(
    channelId: String,
    message: MessageItem,
    by: FfiDeleteAs,
) {
    if (by == FfiDeleteAs.MODERATOR)
        session.operations().moderateDeleteMessage(channelId, message.id)
    else
        session
            .outgoing()
            .enqueue(
                channelId,
                UUID.randomUUID().toString(),
                FfiOperationKind.Delete(FfiMessageTarget.Remote(message.id)),
                nowMicros(),
            )
}

/**
 * Sends [message] again. A send that definitely failed is retried as it is; one whose outcome is
 * unknown may already have arrived, so [acceptDuplicate] says the person accepted that.
 */
internal fun AccountScope.retrySending(message: MessageItem, acceptDuplicate: Boolean) {
    val operation = message.operationId ?: return
    val decision =
        if (acceptDuplicate) FfiRetryDecision.ACCEPT_POSSIBLE_DUPLICATE
        else FfiRetryDecision.DEFINITE_FAILURE
    work.launch { runCatching { session.outgoing().retry(operation, decision) } }
}

/** Whether [message]'s send failed or its outcome is unknown: it can be sent again. */
internal val MessageItem.unsent: Boolean
    get() =
        operationId != null &&
            (operationDelivery == Delivery.Failed || operationDelivery == Delivery.Unknown)

/**
 * [blocks] as plain text for Copy text (`docs/design.md` §10): blocks on their own lines, a mention
 * as "@name" ([nameOf], or its raw token when unknown), no Markdown marks.
 */
internal fun plainText(blocks: List<FfiBlock>, nameOf: (String) -> String?): String = buildString {
    fun inlines(parts: List<FfiInline>) {
        for (part in parts) when (part) {
            is FfiInline.Text -> append(part.text)
            is FfiInline.LinkLine -> append(part.text)
            is FfiInline.Code -> append(part.text)
            FfiInline.LineBreak -> append('\n')
            is FfiInline.CustomEmoji -> append(part.raw)
            is FfiInline.Spoiler -> inlines(part.children)
            is FfiInline.Mention ->
                when (val target = part.target) {
                    is FfiMentionTarget.User ->
                        append(nameOf(target.userId)?.let { "@$it" } ?: part.raw)
                    FfiMentionTarget.Everyone -> append(part.raw)
                }
        }
    }
    // Only a leaf block starts a line, so a quote, a list or a table adds no blank line of its own.
    fun newLine() {
        if (isNotEmpty()) append('\n')
    }
    fun walk(list: List<FfiBlock>, prefix: String = "") {
        for (block in list) {
            when (block) {
                is FfiBlock.Paragraph -> {
                    newLine()
                    append(prefix)
                    inlines(block.inlines)
                }
                is FfiBlock.Heading -> {
                    newLine()
                    append(prefix)
                    inlines(block.inlines)
                }
                is FfiBlock.Code -> {
                    newLine()
                    append(block.text.trimEnd('\n'))
                }
                is FfiBlock.Quote -> walk(block.blocks, prefix)
                // An ordered list keeps its numbers; the first block of an item carries it.
                is FfiBlock.ListBlock ->
                    block.items.forEachIndexed { index, item ->
                        val start = block.start
                        val marker = if (start != null) "${start + index.toULong()}. " else ""
                        walk(item.blocks.take(1), marker)
                        walk(item.blocks.drop(1))
                    }
                is FfiBlock.Table ->
                    (listOf(block.header) + block.rows).forEach { row ->
                        newLine()
                        row.cells.forEachIndexed { index, cell ->
                            if (index > 0) append('\t')
                            inlines(cell.inlines)
                        }
                    }
                else -> {}
            }
        }
    }
    walk(blocks)
}
