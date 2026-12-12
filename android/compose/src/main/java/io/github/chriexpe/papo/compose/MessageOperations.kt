// What a message's sheet does through the SDK: delete (queued durably for the author, waited on
// for a moderator), send again, and the message as plain text for Copy text. Which actions are
// allowed is the SDK's message presentation; the sheet that offers them is `MessageActionsSheet`.

package io.github.chriexpe.papo.compose

import com.papo.sdk.generated.FfiBlock
import com.papo.sdk.generated.FfiDeleteAs
import com.papo.sdk.generated.FfiInline
import com.papo.sdk.generated.FfiMentionTarget
import com.papo.sdk.generated.FfiMessageTarget
import com.papo.sdk.generated.FfiOperationKind
import com.papo.sdk.generated.FfiRetryDecision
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
    fun walk(list: List<FfiBlock>) {
        for (block in list) {
            if (isNotEmpty()) append('\n')
            when (block) {
                is FfiBlock.Paragraph -> inlines(block.inlines)
                is FfiBlock.Heading -> inlines(block.inlines)
                is FfiBlock.Quote -> walk(block.blocks)
                is FfiBlock.ListBlock -> block.items.forEach { walk(it.blocks) }
                is FfiBlock.Code -> append(block.text.trimEnd('\n'))
                is FfiBlock.Table ->
                    (listOf(block.header) + block.rows).forEach { row ->
                        if (isNotEmpty()) append('\n')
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
