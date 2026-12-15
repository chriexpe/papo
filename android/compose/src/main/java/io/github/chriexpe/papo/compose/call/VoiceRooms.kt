package io.github.chriexpe.papo.compose.call

import android.util.Log
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.papo.sdk.generated.FfiCallView
import com.papo.sdk.generated.FfiRoomParticipantItem
import com.papo.sdk.generated.FfiTalkerView
import com.papo.sdk.generated.FfiTalkers
import com.papo.sdk.generated.FfiVoiceCapability
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * One account's voice rooms as its channel list and call screens show them: who is in each call
 * channel, who is talking (with the SDK's hold, so a ring never flickers between words), and
 * whether this account may join. Fed by the session's call views; each room keeps its own
 * [FfiTalkers], as the SDK asks of one presentation. Main thread.
 */
@Stable
internal class VoiceRooms(private val you: String, private val work: CoroutineScope) :
    AutoCloseable {
    private val talkers = mutableMapOf<String, FfiTalkers>()
    private var participants = emptyMap<String, List<FfiRoomParticipantItem>>()
    private var redraw: Job? = null

    /** Each call channel's people, in the server's order; a channel nobody is in is absent. */
    var rooms by mutableStateOf<Map<String, List<CallPerson>>>(emptyMap())
        private set

    private var access by mutableStateOf<Map<String, FfiVoiceCapability>>(emptyMap())

    /** Who is in [channelId]'s call now. */
    fun people(channelId: String): List<CallPerson> = rooms[channelId].orEmpty()

    /**
     * Whether this account may join [channelId]'s call; unknown counts as allowed, as joining asks
     * the server.
     */
    fun mayJoin(channelId: String): Boolean = access[channelId] != FfiVoiceCapability.DENIED

    fun apply(view: FfiCallView) {
        try {
            val seen = mutableMapOf<String, List<FfiRoomParticipantItem>>()
            val ringed = mutableMapOf<String, Set<String>>()
            var next: Long? = null
            for (room in view.rooms) {
                val channelId = room.channelId()
                val talking = talkers.getOrPut(channelId) { FfiTalkers() }.observeRoom(room)
                seen[channelId] = room.participants()
                ringed[channelId] = talking.ringed.toSet()
                next = sooner(next, talking)
            }
            // A room that emptied starts a fresh history if someone comes back.
            (talkers.keys - seen.keys).forEach { talkers.remove(it)?.close() }
            participants = seen
            access = view.voiceAccess.associate { it.channelId to it.capability }
            publish(ringed)
            schedule(next)
        } catch (failure: Exception) {
            // One unreadable image: the next one from the SDK puts things right.
            Log.w(TAG, "voice rooms not applied: ${failure::class.simpleName}")
        } finally {
            view.destroy()
        }
    }

    private fun publish(ringed: Map<String, Set<String>>) {
        rooms =
            participants
                .filterValues { it.isNotEmpty() }
                .mapValues { (channelId, items) ->
                    items.map { roomPerson(it, ringed[channelId].orEmpty(), you) }
                }
    }

    /** Redraws when a ring's hold ends without any new image from the server. */
    private fun schedule(delayMs: Long?) {
        redraw?.cancel()
        if (delayMs == null) return
        redraw = work.launch {
            delay(delayMs)
            val ringed = mutableMapOf<String, Set<String>>()
            var next: Long? = null
            talkers.forEach { (channelId, history) ->
                val talking = history.snapshot()
                ringed[channelId] = talking.ringed.toSet()
                next = sooner(next, talking)
            }
            publish(ringed)
            schedule(next)
        }
    }

    override fun close() {
        redraw?.cancel()
        talkers.values.forEach { it.close() }
        talkers.clear()
    }

    private companion object {
        const val TAG = "PapoVoiceRooms"

        fun sooner(current: Long?, view: FfiTalkerView): Long? {
            val due = view.nextRingChangeMs?.toLong() ?: return current
            return if (current == null) due else minOf(current, due)
        }
    }
}
