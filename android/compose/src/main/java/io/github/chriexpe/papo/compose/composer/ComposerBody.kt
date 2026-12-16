package io.github.chriexpe.papo.compose.composer

import com.papo.sdk.generated.FfiAttachmentPayload
import com.papo.sdk.generated.FfiEmbedInput
import com.papo.sdk.generated.FfiMessageTarget
import com.papo.sdk.generated.FfiOutgoingMessage
import java.util.UUID

/**
 * Everything one conversation's unsent message holds, as one immutable value: the text with its
 * mentions, the reply, the files and the custom embeds. The composer's editor holds exactly this,
 * so every change to any part is an edit the SDK orders and saves.
 */
internal data class ComposerBody(
    val draft: ComposerDraft = ComposerDraft(),
    /** The message being replied to, by its backend id. */
    val reply: String? = null,
    /**
     * The reply bar's @: whether the reply notifies the original's author. Null without a reply, or
     * for a draft saved before the choice existed (the account's setting decides).
     */
    val notifyReply: Boolean? = null,
    /** The files to send with the text, in order. */
    val tiles: List<ComposerTile> = emptyList(),
    /** The custom embeds to send with the text, in order. */
    val embeds: List<FfiEmbedInput> = emptyList(),
) {
    val isEmpty: Boolean
        get() = draft.text.isEmpty() && reply == null && tiles.isEmpty() && embeds.isEmpty()

    /**
     * This body with the reply, files and embeds of [payload] (a saved or refused message), whose
     * file handles are the fresh ones the SDK gave for it. A file that went as a preparation's
     * output (or with its copy still running) comes back as this body's own original, as desktop
     * puts its tiles back: the tray holds originals and their edits, never what was written from
     * them.
     */
    fun withPayloadOf(payload: FfiOutgoingMessage): ComposerBody =
        copy(
            reply = payload.replyId(),
            notifyReply = payload.notifyReply,
            tiles =
                restoredTiles(payload).mapIndexed { index, back ->
                    val own = tiles.getOrNull(index)?.payload
                    if (own != null && !back.payload.holdsOriginal()) {
                        back.payload.releaseSnapshot()
                        back.copy(payload = own)
                    } else back
                },
            embeds = payload.embeds,
        )
}

/** Whether a restored file is an original as staged, not a preparation's output or a copy. */
private fun FfiAttachmentPayload.holdsOriginal(): Boolean {
    val snapshot = (this as? FfiAttachmentPayload.Snapshot)?.file ?: return true
    val staged = runCatching { snapshot.staged() }.getOrNull() ?: return false
    staged.close()
    return true
}

/** Lets go of a restored file not taken; its handle stays open for whoever releases the message. */
private fun FfiAttachmentPayload.releaseSnapshot() {
    (this as? FfiAttachmentPayload.Snapshot)?.file?.release()
}

/** The message a payload replies to, by its backend id. */
internal fun FfiOutgoingMessage.replyId(): String? = (replyTo as? FfiMessageTarget.Remote)?.id

/** A saved or refused message's files, back in the tray without their thumbnails. */
private fun restoredTiles(message: FfiOutgoingMessage): List<ComposerTile> =
    message.attachments.map {
        ComposerTile(
            UUID.randomUUID().toString(),
            it.filename,
            mimeOf(it.filename),
            -1,
            null,
            it.payload,
            it.edit,
            it.spoiler,
        )
    }
