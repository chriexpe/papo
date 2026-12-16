package io.github.chriexpe.papo.compose.notifications

import com.papo.sdk.generated.FfiNotificationPlace
import com.papo.sdk.generated.FfiNotificationText
import com.papo.sdk.generated.FfiSnippet
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.messages.snippetLine

/**
 * A message card's words, from the SDK's facts: who sent it, the conversation's title and the
 * message's line.
 *
 * @property sender the sender's name, or "Someone".
 * @property conversation "#{channel}", with " ({server})" while two or more servers are saved; for
 *   a channel without a name, the server's name; null for a direct message, which its sender names.
 * @property body the message's one line, or "New message" ("Direct message") when it is not shown.
 * @property written whether [body] is the message's own text, rather than a word for its media
 *   ("Image") or for a hidden message.
 */
internal data class NotificationWords(
    val sender: String,
    val conversation: String?,
    val body: String,
    val written: Boolean,
) {
    companion object {
        /** The words of [text]; [nameOf] names a mentioned person. */
        fun of(
            text: FfiNotificationText,
            severalServers: Boolean,
            nameOf: (String) -> String?,
        ): NotificationWords {
            val place = text.place
            val server = text.server
            val channel =
                (place as? FfiNotificationPlace.Channel)?.name?.let {
                    ui(R.string.notification_conversation_channel, it)
                }
            val conversation =
                when {
                    place is FfiNotificationPlace.Direct -> null
                    channel != null && server != null && severalServers ->
                        ui(R.string.notification_title_server, channel, server)
                    else -> channel ?: server
                }
            val line = text.body?.let { snippetLine(it, nameOf) }?.takeIf { it.isNotBlank() }
            val body =
                line
                    ?: if (place is FfiNotificationPlace.Direct)
                        ui(R.string.notification_direct_message)
                    else ui(R.string.notification_new_message)
            return NotificationWords(
                sender = text.sender ?: ui(R.string.someone),
                conversation = conversation,
                body = body,
                written = line != null && text.body is FfiSnippet.Text,
            )
        }
    }
}
