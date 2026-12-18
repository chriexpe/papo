package io.github.chriexpe.papo.compose.notifications

import android.app.Application
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiNotificationSettings
import com.papo.sdk.generated.FfiPushRegistration
import com.papo.sdk.generated.FfiSession
import com.papo.sdk.sdkObservation
import io.github.chriexpe.papo.compose.BuildConfig
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

internal enum class PushStatus {
    Periodic,
    Retryable,
    Registered,
    Uncertain,
    OtherAccount,
}

private data class PushInputs(
    val selected: Boolean,
    val allowed: Boolean,
    val tokenGeneration: Long,
    val retry: Long,
)

/**
 * One FCM token can belong to only one account per server. The SDK owns remote transfers, rotation
 * and cleanup. No provider token is put in preferences, work requests or UI state.
 */
internal class PushRegistration(private val application: Application) {
    private val token = PushToken(application)
    private val transfers = PushTransfers()
    private val owners = MutableStateFlow(emptySet<FfiAccountId>())
    private val permitted = MutableStateFlow(DeliveryNotifications.available(application))
    private val generation = MutableStateFlow(0L)
    private val retries = MutableStateFlow(emptyMap<FfiAccountId, Long>())
    val status = MutableStateFlow<Map<FfiAccountId, PushStatus>>(emptyMap())

    suspend fun prepare() {
        if (!BuildConfig.FIREBASE_CONFIGURED) return
        try {
            token.prepare()
        } catch (stopped: CancellationException) {
            throw stopped
        } catch (_: Exception) {
            // Offline upgrades retry before the next registration.
        }
    }

    fun select(accounts: Set<FfiAccountId>) {
        owners.value = accounts
    }

    fun refreshPermission() {
        permitted.value = DeliveryNotifications.available(application)
    }

    fun retry(account: FfiAccountId) {
        retries.update { it + (account to ((it[account] ?: 0L) + 1)) }
    }

    fun tokenChanged() {
        generation.update { it + 1 }
    }

    /**
     * Finish an admitted mutation before processing a newer input. Cancelling it on a settings
     * change would leave the remote result ambiguous.
     */
    suspend fun follow(session: FfiSession) {
        if (!BuildConfig.FIREBASE_CONFIGURED) return
        val account = session.account()
        val notifications = session.notifications()
        try {
            val enabled =
                sdkObservation<_, FfiNotificationSettings>(
                        open = { notifications.observeSettings() },
                        next = { it.next() },
                        cancel = { it.cancel() },
                    )
                    .map { it.enabled }
            combine(owners, permitted, generation, enabled, retries) {
                    selected,
                    allowed,
                    version,
                    on,
                    attempts ->
                    PushInputs(account in selected, allowed && on, version, attempts[account] ?: 0L)
                }
                .distinctUntilChanged()
                .collect { input ->
                    transfers.serial(account.serverId) {
                        val result =
                            try {
                                if (
                                    account in owners.value &&
                                        permitted.value &&
                                        notifications.settings().enabled
                                ) {
                                    val device = token.currentDevice()
                                    if (
                                        account !in owners.value ||
                                            !permitted.value ||
                                            input.tokenGeneration != generation.value ||
                                            !notifications.settings().enabled
                                    )
                                        return@serial
                                    if (device == null) PushStatus.Retryable
                                    else registrationStatus(notifications.registerPush(device))
                                } else {
                                    val removed = notifications.unregisterPush()
                                    if (account !in owners.value) PushStatus.OtherAccount
                                    else if (removed == FfiPushRegistration.REMOVED)
                                        PushStatus.Periodic
                                    else PushStatus.Uncertain
                                }
                            } catch (stopped: CancellationException) {
                                throw stopped
                            } catch (_: Exception) {
                                PushStatus.Retryable
                            }
                        status.update { it + (account to result) }
                    }
                }
        } finally {
            status.update { it - account }
            retries.update { it - account }
            notifications.release()
        }
    }
}

internal fun registrationStatus(result: FfiPushRegistration): PushStatus =
    when (result) {
        FfiPushRegistration.REGISTERED -> PushStatus.Registered
        FfiPushRegistration.UNKNOWN,
        FfiPushRegistration.CLEANUP_PENDING,
        FfiPushRegistration.TOKEN_FENCED -> PushStatus.Uncertain
        else -> PushStatus.Periodic
    }

/**
 * Main-thread callers serialize ownership from token lookup through SDK settlement. Other servers
 * can still make progress while a provider or backend is slow.
 */
internal class PushTransfers {
    private val pending = mutableMapOf<String, Mutex>()

    suspend fun serial(server: String, action: suspend () -> Unit) {
        val mutex = pending.getOrPut(server) { Mutex() }
        try {
            mutex.withLock { action() }
        } finally {
            if (!mutex.isLocked) pending.remove(server, mutex)
        }
    }
}
