package io.github.chriexpe.papo.compose.notifications

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Removes a swiped-away card's pictures, which the system no longer reads; the card's delete intent
 * names its account and conversation.
 */
class CardDismissedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val card = NotifiedMessage.of(intent) ?: return
        NotificationPictures.forget(context, card.account, card.channelId)
    }
}
