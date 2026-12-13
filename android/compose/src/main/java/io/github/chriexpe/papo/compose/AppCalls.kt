package io.github.chriexpe.papo.compose

import android.app.Application
import android.content.Intent
import android.util.Log
import com.papo.sdk.ChannelState
import com.papo.sdk.channelDeliveries
import com.papo.sdk.clientCalls
import com.papo.sdk.generated.FfiActiveCallData
import com.papo.sdk.generated.FfiAudioSource
import com.papo.sdk.generated.FfiCall
import com.papo.sdk.generated.FfiCallEndReason
import com.papo.sdk.generated.FfiCallPhase
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiClientCallView
import com.papo.sdk.generated.FfiLocalAudio
import com.papo.sdk.generated.FfiSession
import com.papo.sdk.generated.FfiSpeakingState
import com.papo.sdk.generated.FfiTalkerView
import com.papo.sdk.generated.FfiTalkers
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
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
    /** The call's camera is on: the service then keeps the camera type. */
    val cameraOn: Boolean,
    val people: Int,
    /** The name of whoever the server says is speaking, when someone is. */
    val speaking: String?,
)

/** The names a call is shown under, as far as they are known yet. */
internal data class CallPlace(val channel: String? = null, val server: String? = null)

/**
 * How the last attempt ended, for the words the call screens show: which call it was ([channelId],
 * and its name when it was known) and why it ended.
 */
internal data class CallEnd(
    val target: CallControlTarget,
    val reason: FfiCallEndReason,
    val channelId: String,
    val channelName: String?,
)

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
    // The attempt's talking history (rings and recent talkers), and the redraw a hold's end needs.
    private var heard: FfiTalkers? = null
    private var shown: Pair<CallControlTarget, FfiActiveCallData>? = null
    private var redraw: Job? = null
    // Each person's kept volume, given to the attempt once when they are first seen in it.
    private val volumes =
        CallVolumes(application.getSharedPreferences(VOLUMES, android.content.Context.MODE_PRIVATE))
    private val volumesGiven = mutableSetOf<String>()

    private val mutableLease = MutableStateFlow<CallLease?>(null)
    private val mutablePlace = MutableStateFlow(CallPlace())
    private val mutableEnd = MutableStateFlow<CallEnd?>(null)
    private val mutableImage = MutableStateFlow<CallImage?>(null)

    /** The attempt running now; null when the client has no call. */
    val lease: StateFlow<CallLease?> = mutableLease.asStateFlow()

    /** The running call's channel and server names. */
    val place: StateFlow<CallPlace> = mutablePlace.asStateFlow()

    /** How the latest attempt ended, until another starts. */
    val end: StateFlow<CallEnd?> = mutableEnd.asStateFlow()

    /** The running call as the call row and the call screen draw it; null without a call. */
    val image: StateFlow<CallImage?> = mutableImage.asStateFlow()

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

    /** Forgets how the last call ended, once the person has moved on from it. */
    fun forgetEnd() {
        mutableEnd.value = null
    }

    /** Sends the call's sound to [target]. */
    fun route(target: CallAudioOutput): Boolean = audio.route(target)

    /**
     * Joins [channelId]'s call as [session]'s account, arriving with the microphone and camera as
     * the join controls say (docs/design.md §17.2). The SDK leaves any other call first. False when
     * the SDK refused; the call itself then follows through [image] and [end].
     */
    fun join(
        session: FfiSession,
        channelId: String,
        microphone: Boolean,
        camera: Boolean,
    ): Boolean =
        attempt("join") { session.joinCall(channelId, joinSettings(microphone, camera)).close() }

    /** Turns [target]'s microphone on or off; on asks for audio focus again first. */
    fun setMicrophone(target: CallControlTarget, on: Boolean): Boolean =
        withCall(target, "microphone") { running ->
            // Turning the microphone back on is the moment to ask for focus a phone call or
            // another app took for good.
            if (on) audio.reclaim()
            running.setMuted(!on)
        }

    /** Turns [target]'s sound off (the microphone with it) or back on (§7.5). */
    fun setSoundOff(target: CallControlTarget, off: Boolean): Boolean =
        withCall(target, "sound") { it.setSoundOff(off) }

    /** Turns [target]'s camera on or off. The caller holds the camera permission. */
    fun setCamera(target: CallControlTarget, on: Boolean): Boolean =
        withCall(target, "camera") { it.setCamera(on) }

    /**
     * Sets how loud [userId]'s voice is for you in [target]'s call, and keeps it on this phone for
     * every later call they are in.
     */
    fun setVolume(target: CallControlTarget, userId: String, volume: Volume): Boolean {
        volumes.set(userId, volume)
        return withCall(target, "volume") { it.play(userId, volume) }
    }

    /** Leaves [target]'s call; never asks (docs/design.md §17.3). */
    fun leave(target: CallControlTarget): Boolean = withCall(target, "leave") { it.leave() }

    /**
     * Runs [control] for the attempt [target] names, and only for it: false when that attempt is no
     * longer the one running, or the SDK refused.
     */
    fun control(target: CallControlTarget, control: CallControl): Boolean {
        val lease = mutableLease.value?.takeIf { it.target == target } ?: return false
        return when (control) {
            CallControl.ToggleMute -> setMicrophone(target, !lease.microphoneOn)
            CallControl.Leave -> leave(target)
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
            is FfiClientCallView.Active ->
                view.call.use { active ->
                    val data = active.data()
                    val target = CallControlTarget(data.account, data.attempt)
                    val replaced = mutableLease.value?.target != target
                    if (replaced) bind(client, target, data)
                    else if (call == null) attach(client, target)
                    mutableLease.value = lease(target, data)
                    giveVolumes(target, data)
                    val history = heard ?: FfiTalkers().also { heard = it }
                    show(target, data, history.observeActive(active))
                    if (replaced || !VoiceCallService.running) startService()
                }
            is FfiClientCallView.Ended -> {
                // The name goes with the attempt: keep it for "You left {channel}".
                val target = CallControlTarget(view.account, view.attempt)
                val name =
                    mutablePlace.value.channel
                        ?: mutableEnd.value?.takeIf { it.target == target }?.channelName
                unbind()
                mutableEnd.value =
                    CallEnd(
                        target,
                        view.reason,
                        view.channelId,
                        name,
                    )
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
        mutableImage.value = null
        mutablePlace.value = CallPlace()
    }

    /** Publishes the attempt's image, and redraws it when a talking hold ends on its own. */
    private fun show(target: CallControlTarget, data: FfiActiveCallData, talking: FfiTalkerView) {
        shown = target to data
        mutableImage.value = callImage(target, data, talking)
        redraw?.cancel()
        val due = talking.nextChangeMs ?: return
        redraw = scope.launch {
            delay(due.toLong())
            val (latest, latestData) = shown ?: return@launch
            heard?.let { show(latest, latestData, it.snapshot()) }
        }
    }

    /** Gives the attempt the kept volume of each person it shows for the first time. */
    private fun giveVolumes(target: CallControlTarget, data: FfiActiveCallData) {
        val running = runningFor(target) ?: return
        for (person in data.participants) {
            if (!volumesGiven.add(person.userId)) continue
            val kept = volumes.of(person.userId)
            if (!kept.plain) attempt("volume") { running.play(person.userId, kept) }
        }
    }

    private fun releaseAttempt() {
        volumesGiven.clear()
        redraw?.cancel()
        redraw = null
        shown = null
        heard?.close()
        heard = null
        placeJob?.cancel()
        placeJob = null
        audio.release()
        call?.close()
        call = null
    }

    private fun runningFor(target: CallControlTarget): FfiCall? = call?.takeIf {
        mutableLease.value?.target == target
    }

    private inline fun withCall(
        target: CallControlTarget,
        what: String,
        control: (FfiCall) -> Unit,
    ): Boolean {
        val running = runningFor(target) ?: return false
        return attempt(what) { control(running) }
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
        const val VOLUMES = "call-volumes"

        fun FfiCall.play(userId: String, volume: Volume) =
            setPlayback(
                userId,
                FfiAudioSource.MICROPHONE,
                volume.percent.toUShort(),
                volume.muted,
            )

        fun lease(target: CallControlTarget, data: FfiActiveCallData): CallLease {
            val speaking =
                data.participants.firstOrNull { it.speaking == FfiSpeakingState.SELECTED }
            return CallLease(
                target = target,
                channelId = data.channelId,
                connected = data.phase is FfiCallPhase.Connected,
                microphoneOn = data.settings.audio is FfiLocalAudio.Live,
                cameraOn = data.settings.cameraOn,
                people = data.participants.size,
                speaking = speaking?.let { it.nickname ?: it.username },
            )
        }
    }
}
