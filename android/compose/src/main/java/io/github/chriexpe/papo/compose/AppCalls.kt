package io.github.chriexpe.papo.compose

import android.app.Application
import android.content.Intent
import android.util.Log
import com.papo.sdk.ChannelState
import com.papo.sdk.channelDeliveries
import com.papo.sdk.clientCalls
import com.papo.sdk.generated.FfiActiveCallData
import com.papo.sdk.generated.FfiCall
import com.papo.sdk.generated.FfiCallEndReason
import com.papo.sdk.generated.FfiCallPhase
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiClientCallView
import com.papo.sdk.generated.FfiLocalAudio
import com.papo.sdk.generated.FfiSpeakingState
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

/** The client's call as the notification, the pill and playback need it: one exact attempt. */
internal data class CallLease(
    val target: CallControlTarget,
    val channelId: String,
    val connected: Boolean,
    val microphoneOn: Boolean,
    val people: Int,
    /** The name of whoever the server says is speaking, when someone is. */
    val speaking: String?,
)

/** The names a call is shown under, as far as they are known yet. */
internal data class CallPlace(val channel: String? = null, val server: String? = null)

/** How the last attempt ended, for the words the call screens show. */
internal data class CallEnd(val target: CallControlTarget, val reason: FfiCallEndReason)

/**
 * The process's one follower of the SDK's client call lease (desktop's call owner, for Android):
 * while an attempt runs it holds that attempt's [FfiCall], Android's audio lease ([CallAudio]) and
 * the foreground service, and it refuses any control not made for that exact attempt. The SDK owns
 * joining, switching, leaving and every call fact; this owns only Android's side. Main thread.
 */
internal class AppCalls(private val application: Application, private val sdk: AppSdk) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val audio = CallAudio(application)
    private var started = false
    private var call: FfiCall? = null
    private var placeJob: Job? = null

    private val mutableLease = MutableStateFlow<CallLease?>(null)
    private val mutablePlace = MutableStateFlow(CallPlace())
    private val mutableEnd = MutableStateFlow<CallEnd?>(null)

    /** The attempt running now; null when the client has no call. */
    val lease: StateFlow<CallLease?> = mutableLease.asStateFlow()

    /** The running call's channel and server names. */
    val place: StateFlow<CallPlace> = mutablePlace.asStateFlow()

    /** How the latest attempt ended, until another starts. */
    val end: StateFlow<CallEnd?> = mutableEnd.asStateFlow()

    /** In-app players, which give way while a call runs. */
    val playback = CallPlaybackYield()

    /** Where the call's sound plays and where it could. */
    val output: StateFlow<CallAudioOutput?> = audio.output
    val outputs: StateFlow<List<CallAudioOutput>> = audio.outputs

    /** Starts following the client's call once the SDK profile is open; later calls do nothing. */
    fun start() {
        if (started) return
        started = true
        scope.launch {
            sdk.opening.collectLatest { opening ->
                if (opening is SdkOpening.Ready) follow(opening.client)
            }
        }
    }

    /** Sends the call's sound to [target]. */
    fun route(target: CallAudioOutput): Boolean = audio.route(target)

    /**
     * Runs [control] for the attempt [target] names, and only for it: false when that attempt is no
     * longer the one running, or the SDK refused.
     */
    fun control(target: CallControlTarget, control: CallControl): Boolean {
        val running = runningFor(target) ?: return false
        val lease = mutableLease.value ?: return false
        return attempt("control") {
            when (control) {
                CallControl.ToggleMute -> {
                    // Turning the microphone back on is the moment to ask for focus a phone call
                    // or another app took for good.
                    if (!lease.microphoneOn) audio.reclaim()
                    running.setMuted(lease.microphoneOn)
                }
                CallControl.Leave -> running.leave()
            }
        }
    }

    /** Android ended [target]'s attempt underneath it (the service was destroyed while it ran). */
    fun hostTerminated(target: CallControlTarget) {
        runningFor(target)?.let { running -> attempt("host end") { running.hostTerminated() } }
    }

    private suspend fun follow(client: FfiClient) {
        try {
            client.clientCalls().collect { view ->
                try {
                    apply(client, view)
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (failure: Exception) {
                    // One unreadable image: the next one from the SDK puts things right.
                    Log.w(TAG, "call image not applied: ${failure::class.simpleName}")
                }
            }
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (failure: Exception) {
            // The client closed: no call can run without it.
            Log.w(TAG, "client call observation ended: ${failure::class.simpleName}")
        } finally {
            unbind()
        }
    }

    private fun apply(client: FfiClient, view: FfiClientCallView) {
        when (view) {
            is FfiClientCallView.Active -> {
                val data = view.call.use { it.data() }
                val target = CallControlTarget(data.account, data.attempt)
                val replaced = mutableLease.value?.target != target
                if (replaced) bind(client, target, data)
                else if (call == null) attach(client, target)
                mutableLease.value = lease(target, data)
                if (replaced || !VoiceCallService.running) startService()
            }
            is FfiClientCallView.Ended -> {
                unbind()
                mutableEnd.value =
                    CallEnd(CallControlTarget(view.account, view.attempt), view.reason)
            }
            FfiClientCallView.None,
            FfiClientCallView.Unrecognized -> unbind()
        }
    }

    /**
     * Moves Android's side to a new attempt. The lease is replaced, never cleared on the way, so
     * the service and the screens see one call follow the other rather than an end in between.
     */
    private fun bind(client: FfiClient, target: CallControlTarget, data: FfiActiveCallData) {
        releaseAttempt()
        mutableEnd.value = null
        mutablePlace.value = CallPlace()
        playback.callRunning(true)
        attach(client, target)
        placeJob = scope.launch { followPlace(client, data) }
    }

    /**
     * Takes the SDK's handle for [target] and the audio lease for it. The SDK may publish the lease
     * a moment before the handle is there: then the next image of the same attempt tries again.
     */
    private fun attach(client: FfiClient, target: CallControlTarget) {
        val running =
            client.activeCall()?.let { candidate ->
                if (target.isFor(candidate.account(), candidate.attempt())) candidate
                else {
                    candidate.close()
                    null
                }
            } ?: return
        call = running
        if (!audio.acquire(listenerFor(target))) {
            // A phone call holds focus: the SDK mutes as it does for any focus loss.
            attempt("focus refused") { running.audioFocusLost() }
        }
    }

    private fun unbind() {
        releaseAttempt()
        playback.callRunning(false)
        mutableLease.value = null
        mutablePlace.value = CallPlace()
    }

    private fun releaseAttempt() {
        placeJob?.cancel()
        placeJob = null
        audio.release()
        call?.close()
        call = null
    }

    private fun runningFor(target: CallControlTarget): FfiCall? = call?.takeIf {
        mutableLease.value?.target == target
    }

    private fun listenerFor(target: CallControlTarget) =
        object : CallAudio.Listener {
            override fun focusLost() {
                runningFor(target)?.let { attempt("focus lost") { it.audioFocusLost() } }
            }

            override fun focusRegained() {
                runningFor(target)?.let { attempt("focus regained") { it.audioFocusRegained() } }
            }

            override fun devicesChanged() {
                runningFor(target)?.let { attempt("devices changed") { it.devicesChanged() } }
            }
        }

    private suspend fun followPlace(client: FfiClient, data: FfiActiveCallData) {
        val channels = ChannelState()
        try {
            client.waitForSession(data.account).use { session ->
                coroutineScope {
                    launch {
                        session.serverMetadata().collect { metadata ->
                            mutablePlace.value =
                                mutablePlace.value.copy(server = metadata.server?.name)
                        }
                    }
                    session.channelDeliveries().collect { delivery ->
                        channels.apply(delivery)
                        val name = channels.rows.items.firstOrNull { it.id == data.channelId }?.name
                        mutablePlace.value = mutablePlace.value.copy(channel = name)
                    }
                }
            }
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (failure: Exception) {
            // Names are a nicety: the call goes on under the app's name.
            Log.w(TAG, "call place unavailable: ${failure::class.simpleName}")
        } finally {
            channels.close()
        }
    }

    private fun startService() {
        try {
            application.startForegroundService(Intent(application, VoiceCallService::class.java))
        } catch (refused: IllegalStateException) {
            // Android refuses a foreground start from the background; the call goes on while the
            // app is open, and the next change of the call tries again.
            Log.w(TAG, "call service start refused: ${refused::class.simpleName}")
        }
    }

    private inline fun attempt(what: String, block: () -> Unit): Boolean =
        try {
            block()
            true
        } catch (refused: Exception) {
            Log.w(TAG, "call $what refused: ${refused::class.simpleName}")
            false
        }

    private companion object {
        const val TAG = "PapoCall"

        fun lease(target: CallControlTarget, data: FfiActiveCallData): CallLease {
            val speaking =
                data.participants.firstOrNull { it.speaking == FfiSpeakingState.SELECTED }
            return CallLease(
                target = target,
                channelId = data.channelId,
                connected = data.phase is FfiCallPhase.Connected,
                microphoneOn = data.settings.audio is FfiLocalAudio.Live,
                people = data.participants.size,
                speaking = speaking?.let { it.nickname ?: it.username },
            )
        }
    }
}
