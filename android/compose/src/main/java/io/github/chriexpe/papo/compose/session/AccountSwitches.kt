package io.github.chriexpe.papo.compose.session

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.papo.sdk.generated.FfiAccountNotificationEvent
import com.papo.sdk.generated.FfiAccountNotifications
import kotlinx.coroutines.CancellationException

/**
 * The account's own switches as its server confirmed them (the SDK's account notifications: the
 * notification switches and Mention when replying), following each change, another device's too;
 * null while unknown. Saving one is the SDK's `changeNotificationSwitch`.
 */
@Composable
internal fun rememberAccountSwitches(scope: AccountScope): FfiAccountNotifications? {
    var switches by remember(scope) { mutableStateOf<FfiAccountNotifications?>(null) }
    LaunchedEffect(scope) {
        val notifications = scope.session.notifications()
        val changes = notifications.observeAccountSettings()
        try {
            while (true) {
                val event = changes.next() ?: break
                switches = (event as? FfiAccountNotificationEvent.Known)?.settings
            }
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            switches = null
        } finally {
            changes.cancel()
            notifications.release()
        }
    }
    return switches
}
