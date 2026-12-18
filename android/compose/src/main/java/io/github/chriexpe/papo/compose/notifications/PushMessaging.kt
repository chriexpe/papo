package io.github.chriexpe.papo.compose.notifications

import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.workDataOf
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.canonicalServerAddress
import io.github.chriexpe.papo.compose.BuildConfig
import io.github.chriexpe.papo.compose.PapoApplication
import java.security.MessageDigest
import java.util.UUID

internal const val CHANNEL_HINT = "channel_hint"
internal const val MESSAGE_HINT = "message_hint"
internal const val PUSH_WAKE = "push_wake"
internal const val ACCOUNT_HINT = "account_hint"

/**
 * A wake hint never supplies notification text, permissions or credentials. WorkManager persists
 * only an opaque account match key and validated UUIDs, never text, addresses or tokens.
 */
class PapoMessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        (application as PapoApplication).notifications.push.tokenChanged()
    }

    override fun onMessageReceived(message: RemoteMessage) {
        if (!BuildConfig.FIREBASE_CONFIGURED || message.notification != null) return
        if (!DeliveryNotifications.available(this)) return
        val request =
            OneTimeWorkRequestBuilder<BackgroundSyncWorker>()
                .setConstraints(
                    Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
                )
        val address = message.data["server_url"]
        val user = message.data["recipient_id"]
        // Hidden previews and servers without PUBLIC_URL omit both. Schedule the same
        // all-account catch-up as periodic work, never guess the foreground account.
        val match =
            if (address != null || user != null) {
                if (address.isNullOrBlank() || user.isNullOrBlank()) return
                val server =
                    runCatching { canonicalServerAddress(address).id }.getOrNull() ?: return
                accountHint(FfiAccountId(server, user))
            } else null
        val channel = pushId(message.data["channel_id"])
        val id = pushId(message.data["message_id"])
        request.setInputData(
            workDataOf(
                PUSH_WAKE to true,
                ACCOUNT_HINT to match,
                CHANNEL_HINT to channel,
                MESSAGE_HINT to id,
            )
        )
        if (message.priority == RemoteMessage.PRIORITY_HIGH) {
            request.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
        }
        val work = WorkManager.getInstance(this)
        if (id == null) {
            work.enqueue(request.build())
        } else {
            // Suppress concurrent redelivery of the same hint without cancelling a
            // different message whose claim may already have committed.
            val key =
                MessageDigest.getInstance("SHA-256")
                    .apply {
                        if (match != null) update(match)
                        update(id.encodeToByteArray())
                    }
                    .digest()
                    .joinToString("") { "%02x".format(it) }
            work.enqueueUniqueWork("papo-push-$key", ExistingWorkPolicy.KEEP, request.build())
        }
    }
}

internal fun accountHint(account: FfiAccountId): ByteArray =
    MessageDigest.getInstance("SHA-256")
        .digest((account.serverId + "\u0000" + account.userId).encodeToByteArray())

internal fun matchingAccount(accounts: List<FfiAccountId>, hint: ByteArray): FfiAccountId? =
    accounts.singleOrNull {
        accountHint(it).contentEquals(hint)
    }

internal fun pushId(raw: String?): String? {
    if (raw == null || raw.length != 36) return null
    return runCatching { UUID.fromString(raw).toString() }
        .getOrNull()
        ?.takeIf { it.equals(raw, ignoreCase = true) }
}
