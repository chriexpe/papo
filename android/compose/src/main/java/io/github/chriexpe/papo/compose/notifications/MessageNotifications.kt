package io.github.chriexpe.papo.compose.notifications

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.github.chriexpe.papo.compose.ui.conversation.name

/** Notification channel registration and availability check shared across notification flows. */
internal object MessageNotifications {
    const val CHANNEL_ID = "messages"

    /**
     * Updating an existing channel changes its display copy while preserving the user's sound,
     * vibration and importance choices.
     */
    fun ensureChannel(context: Context, name: String, description: String) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val channel =
            NotificationChannel(CHANNEL_ID, name, NotificationManager.IMPORTANCE_DEFAULT).apply {
                this.description = description
            }
        manager.createNotificationChannel(channel)
    }

    fun available(context: Context): Boolean {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                    PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager == null || !manager.areNotificationsEnabled()) {
            return false
        }
        val channel = manager.getNotificationChannel(CHANNEL_ID)
        return channel == null || channel.importance != NotificationManager.IMPORTANCE_NONE
    }
}
