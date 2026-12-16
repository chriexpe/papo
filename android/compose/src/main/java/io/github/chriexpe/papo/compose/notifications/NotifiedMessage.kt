package io.github.chriexpe.papo.compose.notifications

import android.content.Context
import android.content.Intent
import android.net.Uri
import com.papo.sdk.generated.FfiAccountId
import io.github.chriexpe.papo.compose.MainActivity

/**
 * What a shown notification opens: the account, its conversation and the message in it. An empty
 * [messageId] opens the conversation as usual (the call notification opens its call's channel so).
 */
internal data class NotifiedMessage(
    val account: FfiAccountId,
    val channelId: String,
    val messageId: String,
) {
    companion object {
        private const val SERVER = "papo.notified.server"
        private const val USER = "papo.notified.user"
        private const val CHANNEL = "papo.notified.channel"
        private const val MESSAGE = "papo.notified.message"

        /** The message a notification's intent names, if it is one. */
        fun of(intent: Intent?): NotifiedMessage? {
            val extras = intent?.extras ?: return null
            val server = extras.getString(SERVER) ?: return null
            val user = extras.getString(USER) ?: return null
            val channel = extras.getString(CHANNEL) ?: return null
            val message = extras.getString(MESSAGE) ?: return null
            return NotifiedMessage(FfiAccountId(server, user), channel, message)
        }
    }

    /** The intent a tap sends, standing on its own after the process is gone. */
    fun intent(context: Context): Intent =
        named(context, Intent(context, MainActivity::class.java))
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)

    /** [intent] naming this message, as [of] reads it back. */
    fun named(context: Context, intent: Intent): Intent =
        intent
            // A distinct address per message, so two notifications keep two intents.
            .setData(
                Uri.Builder()
                    .scheme("papo-notified")
                    .authority(context.packageName)
                    .appendPath(account.serverId)
                    .appendPath(account.userId)
                    .appendPath(channelId)
                    .appendPath(messageId)
                    .build()
            )
            .putExtra(SERVER, account.serverId)
            .putExtra(USER, account.userId)
            .putExtra(CHANNEL, channelId)
            .putExtra(MESSAGE, messageId)
}
