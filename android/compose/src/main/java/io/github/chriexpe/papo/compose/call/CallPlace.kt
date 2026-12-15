package io.github.chriexpe.papo.compose.call

import android.util.Log
import com.papo.sdk.ChannelState
import com.papo.sdk.channelDeliveries
import com.papo.sdk.generated.FfiActiveCallData
import com.papo.sdk.generated.FfiClient
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.server.serverMetadata
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

/** The names a call is shown under, as far as they are known yet. */
internal data class CallPlace(val channel: String? = null, val server: String? = null)

/**
 * Follows the names of [data]'s call (its channel's and its server's) through the account's own
 * session, giving each change to [update] as a change of the current [CallPlace]. Names are a
 * nicety: without them the call goes on under the app's name. Ends when cancelled.
 */
internal suspend fun followCallPlace(
    client: FfiClient,
    data: FfiActiveCallData,
    update: ((CallPlace) -> CallPlace) -> Unit,
) {
    val channels = ChannelState()
    try {
        client.waitForSession(data.account).use { session ->
            coroutineScope {
                launch {
                    session.serverMetadata().collect { metadata ->
                        update { it.copy(server = metadata.server?.name) }
                    }
                }
                session.channelDeliveries().collect { delivery ->
                    channels.apply(delivery)
                    val name = channels.rows.items.firstOrNull { it.id == data.channelId }?.name
                    update { it.copy(channel = name) }
                }
            }
        }
    } catch (cancellation: CancellationException) {
        throw cancellation
    } catch (failure: Exception) {
        Log.w("PapoCall", "call place unavailable: ${failure::class.simpleName}")
    } finally {
        channels.close()
    }
}
