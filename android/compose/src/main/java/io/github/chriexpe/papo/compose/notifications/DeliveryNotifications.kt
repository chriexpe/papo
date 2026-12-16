package io.github.chriexpe.papo.compose.notifications

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.content.LocusIdCompat
import androidx.core.graphics.drawable.IconCompat
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiChronologicalPoint
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui

/** One message to add to its conversation's card. */
internal data class CardMessage(
    /** What a tap opens: this message. */
    val message: NotifiedMessage,
    /** The message's place in its conversation; null when the SDK never learned it. */
    val at: FfiChronologicalPoint?,
    val words: NotificationWords,
    val direct: Boolean,
    /** The sender as the card draws them: name, a stable key and their avatar. */
    val sender: Person,
    /** The card's picture: the server's for a channel, the sender's avatar for a direct message. */
    val conversationIcon: IconCompat?,
    /** The message's picture, readable by the system; null for none. */
    val picture: Uri?,
    val sound: Boolean,
)

/**
 * Shows the SDK's deliveries as Android's conversation cards: one card per conversation (an
 * account's channel or direct message), which grows by a line per message with its sender's avatar
 * and its picture, private on the lock screen, under a conversation shortcut. Takes a card down
 * when its conversation opens or is read past its newest message. Which messages notify, and with
 * what, is the SDK's policy; this only presents. A card keeps its own messages (Android stores them
 * with it), so nothing here outlives the process.
 */
internal object DeliveryNotifications {
    /** The newest message on a card, kept in its extras for the read check. */
    private const val NEWEST_AT_US = "papo.newest.at_us"
    private const val NEWEST_ID = "papo.newest.id"

    /** The most lines a card keeps. */
    private const val MAX_LINES = 10

    private fun accountPrefix(account: FfiAccountId) =
        "papo-conversation:${account.serverId}:${account.userId}:"

    /** The card's tag, which is also its conversation shortcut's id. */
    private fun tag(account: FfiAccountId, channelId: String) = accountPrefix(account) + channelId

    /** The channel, named in the app's language; the person's own sound and importance stay. */
    fun ensureChannel(context: Context) {
        MessageNotifications.ensureChannel(
            context,
            ui(R.string.notification_channel_name),
            ui(R.string.notification_channel_description),
        )
    }

    /** Whether Android lets the app show them (permission, app switch, channel not off). */
    fun available(context: Context): Boolean = MessageNotifications.available(context)

    /** Adds [added] to its conversation's card, putting the card up if there is none. */
    fun post(context: Context, added: CardMessage) {
        ensureChannel(context)
        if (!available(context)) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val account = added.message.account
        val tag = tag(account, added.message.channelId)
        val shown = manager.activeNotifications.firstOrNull { it.tag == tag && it.id == 0 }
        val style =
            shown
                ?.notification
                ?.let(NotificationCompat.MessagingStyle::extractMessagingStyleFromNotification)
                ?: NotificationCompat.MessagingStyle(self(account))
        style.conversationTitle = added.words.conversation
        style.isGroupConversation = !added.direct
        val time = added.at?.let { it.createdAtUs / 1000 } ?: System.currentTimeMillis()
        if (added.picture == null || added.words.written) {
            style.addMessage(added.words.body, time, added.sender)
        }
        if (added.picture != null) {
            // Android draws a picture in place of its line's words, so written words get their
            // own line: a folded card shows them beside the picture's thumbnail, an open one the
            // picture. The media word ("Image") stays the picture's own fallback.
            val fallback = if (added.words.written) ui(R.string.image) else added.words.body
            style.addMessage(
                NotificationCompat.MessagingStyle.Message(fallback, time, added.sender)
                    .setData("image/png", added.picture)
            )
        }
        // Every line carries its sender's avatar, and the whole card crosses into the system on
        // each update: only the newest lines are kept.
        while (style.messages.size > MAX_LINES) style.messages.removeAt(0)
        val label = added.words.conversation ?: added.words.sender
        val opens = added.message.copy(messageId = "").intent(context)
        ConversationShortcuts.publish(
            context,
            tag,
            label,
            added.conversationIcon,
            opens,
            added.sender.takeIf { added.direct },
        )
        val open =
            PendingIntent.getActivity(
                context,
                tag.hashCode() and 0x7fffffff,
                added.message.intent(context),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        val dismissed =
            PendingIntent.getBroadcast(
                context,
                tag.hashCode() and 0x7fffffff,
                added.message.named(context, Intent(context, CardDismissedReceiver::class.java)),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        val notification =
            NotificationCompat.Builder(context, MessageNotifications.CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_message_notification)
                .setStyle(style)
                .setShortcutId(tag)
                .setLocusId(LocusIdCompat(tag))
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setPublicVersion(lockScreen(context))
                .setWhen(time)
                .setShowWhen(true)
                .setAutoCancel(true)
                .setSilent(!added.sound)
                .setContentIntent(open)
                .setDeleteIntent(dismissed)
                .addExtras(newest(shown, added))
                .build()
        manager.notify(tag, 0, notification)
    }

    /** Takes down the card of [account]'s conversation [channelId]. */
    fun clear(context: Context, account: FfiAccountId, channelId: String) {
        context
            .getSystemService(NotificationManager::class.java)
            ?.cancel(tag(account, channelId), 0)
        NotificationPictures.forget(context, account, channelId)
    }

    /**
     * Takes down the cards of [account] whose conversation is now read at or past their newest
     * message; [reads] gives each conversation's read point by its id.
     */
    fun clearRead(
        context: Context,
        account: FfiAccountId,
        reads: Map<String, FfiChronologicalPoint>,
    ) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val prefix = accountPrefix(account)
        manager.activeNotifications
            .filter { it.id == 0 && it.tag?.startsWith(prefix) == true }
            .forEach { card ->
                val channelId = card.tag.removePrefix(prefix)
                val read = reads[channelId] ?: return@forEach
                val newest = newestOf(card) ?: return@forEach
                if (!read.isBefore(newest)) clear(context, account, channelId)
            }
    }

    /** Takes down everything [account] left: its cards, its shortcuts and its pictures. */
    fun forget(context: Context, account: FfiAccountId) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val prefix = accountPrefix(account)
        manager
            ?.activeNotifications
            ?.filter { it.tag?.startsWith(prefix) == true }
            ?.forEach { manager.cancel(it.tag, it.id) }
        ConversationShortcuts.forget(context, prefix)
        NotificationPictures.forget(context, account)
    }

    /** The account itself, as the card's own lines (a reply sent from it) name it. */
    private fun self(account: FfiAccountId) =
        Person.Builder().setName(ui(R.string.you)).setKey(account.userId).build()

    /** A locked phone shows only that a message came. */
    private fun lockScreen(context: Context) =
        NotificationCompat.Builder(context, MessageNotifications.CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_message_notification)
            .setContentTitle(ui(R.string.notification_new_message))
            .build()

    /** The later of the card's newest message and [added]'s, as the card's extras. */
    private fun newest(shown: StatusBarNotification?, added: CardMessage): Bundle {
        val before = shown?.let(::newestOf)
        val at = added.at
        val newest = if (at == null || (before != null && at.isBefore(before))) before else at
        return Bundle().apply {
            if (newest != null) {
                putLong(NEWEST_AT_US, newest.createdAtUs)
                putString(NEWEST_ID, newest.messageId)
            }
        }
    }

    private fun newestOf(card: StatusBarNotification): FfiChronologicalPoint? {
        val extras = card.notification.extras
        val id = extras.getString(NEWEST_ID) ?: return null
        return FfiChronologicalPoint(extras.getLong(NEWEST_AT_US), id)
    }
}

/**
 * Message order, as the SDK keeps it: the time, then the id (canonical lowercase UUID text, whose
 * order is its bytes' order).
 */
internal fun FfiChronologicalPoint.isBefore(other: FfiChronologicalPoint): Boolean =
    createdAtUs < other.createdAtUs ||
        (createdAtUs == other.createdAtUs && messageId < other.messageId)
