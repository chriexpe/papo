package io.github.chriexpe.papo.compose.call

import android.app.Application
import android.content.Intent
import android.util.Log
import com.papo.sdk.NativeVideo
import com.papo.sdk.clientCalls
import com.papo.sdk.generated.FfiActiveCallData
import com.papo.sdk.generated.FfiCall
import com.papo.sdk.generated.FfiCallSlots
import com.papo.sdk.generated.FfiCameraFacing
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiClientCallView
import com.papo.sdk.generated.FfiPlaced
import com.papo.sdk.generated.FfiSession
import com.papo.sdk.generated.FfiSlotContender
import com.papo.sdk.generated.FfiTalkerView
import com.papo.sdk.generated.FfiTalkers
import io.github.chriexpe.papo.compose.composer.attach
import io.github.chriexpe.papo.compose.session.AppSdk
import io.github.chriexpe.papo.compose.session.SdkOpening
import io.github.chriexpe.papo.compose.session.joinSettings
import io.github.chriexpe.papo.compose.ui.call.contenders
import io.github.chriexpe.papo.compose.ui.conversation.name
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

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
    private var turnsJob: Job? = null
    // The attempt's talking history (rings and recent talkers), and the redraw a hold's end needs.
    private var heard: FfiTalkers? = null
    private var shown: Pair<CallControlTarget, FfiActiveCallData>? = null
    private var redraw: Job? = null
    // Each person's kept volume, given to the attempt once when they are first seen in it.
    private val volumes =
        CallVolumes(application.getSharedPreferences(VOLUMES, android.content.Context.MODE_PRIVATE))
    // Voice and video's settings (§7.7): joins start from them, the running call follows them.
    private val voice = CallVoiceSettings(application) { call }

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

    /** Which picture the call screen spotlights (the SDK's rule). */
    val spotlight = CallSpotlight(scope)

    /** The pictures the screens show, and their surfaces. */
    val videos = CallVideos(scope) { target -> runningFor(target) }

    /** The phone's screen shared in the running call (docs/design.md §17.2). */
    val shares = CallShares(application, scope) { target -> runningFor(target) }

    /** In-app players, which give way while a call runs. */
    val playback = CallPlaybackYield()

    /** Where the call's sound plays and where it could. */
    val output: StateFlow<CallAudioOutput?> = audio.output
    val outputs: StateFlow<List<CallAudioOutput>> = audio.outputs

    /** Starts following the client's call once the SDK profile is open; later calls do nothing. */
    fun start() {
        if (started) return
        started = true
        voice.start()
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
        attempt("join") {
            session.joinCall(channelId, voice.joinSettings(microphone, camera)).close()
        }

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

    /**
     * Hold to talk pressed ([held]) or let go on [target]'s call; a let-go starts the release
     * delay. [lost] lets go at once (the app left the screen): nothing is sent unseen.
     */
    fun holdToTalk(target: CallControlTarget, held: Boolean, lost: Boolean = false): Boolean =
        withCall(target, "push to talk") { running ->
            when {
                held -> running.pressPushToTalk(TALK_BUTTON)
                lost -> running.cancelPushToTalk(TALK_BUTTON)
                else -> running.releasePushToTalk(TALK_BUTTON)
            }
        }

    /** Turns [target]'s camera on or off. The caller holds the camera permission. */
    fun setCamera(target: CallControlTarget, on: Boolean): Boolean =
        withCall(target, "camera") { it.setCamera(on) }

    /**
     * Sets how loud [userId]'s voice is for you in [target]'s call, and keeps it on this phone for
     * every later call they are in.
     */
    fun setVolume(target: CallControlTarget, userId: String, volume: Volume): Boolean {
        volumes.set(userId, volume)
        return withCall(target, "volume") { volumes.play(it, userId, volume) }
    }

    /**
     * Who of [contenders] fills [room] places of one surface of [target]'s call, by the SDK's slot
     * rule (docs/design.md §17.12), which reads the call's own talking history. Null when that
     * attempt is not the running one.
     */
    fun place(
        target: CallControlTarget,
        slots: FfiCallSlots,
        contenders: List<FfiSlotContender>,
        room: Int,
    ): FfiPlaced? {
        if (runningFor(target) == null) return null
        val talkers = heard ?: return null
        return try {
            slots.place(contenders, room.coerceAtLeast(0).toUInt(), talkers)
        } catch (refused: Exception) {
            Log.w(TAG, "slot placement refused: ${refused::class.simpleName}")
            null
        }
    }

    /** Sends [target]'s camera from the phone's front or back camera. */
    fun setCameraFacing(target: CallControlTarget, facing: FfiCameraFacing): Boolean =
        withCall(target, "camera facing") { it.setCameraFacing(facing) }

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
            // The camera is turned on only with its permission, which is asked for in the app.
            CallControl.ToggleCamera ->
                (lease.cameraOn || cameraAllowed()) && setCamera(target, !lease.cameraOn)
        }
    }

    /** Whether the app may open the phone's camera. */
    fun cameraAllowed(): Boolean =
        application.checkSelfPermission(android.Manifest.permission.CAMERA) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED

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
                val active = view.call
                // The spotlight keeps the latest view, to look again when its hold ends; it closes
                // the one before. So the view is handed over, not closed here.
                try {
                    val data = active.data()
                    val target = CallControlTarget(data.account, data.attempt)
                    val replaced = mutableLease.value?.target != target
                    if (replaced) bind(client, target, data)
                    else if (call == null) attach(client, target)
                    mutableLease.value = callLease(target, data)
                    runningFor(target)?.let { running ->
                        attempt("volumes") { volumes.give(running, data.participants) }
                    }
                    val history = heard ?: FfiTalkers().also { heard = it }
                    show(target, data, history.observeActive(active))
                    spotlight.observe(active, history)
                    if (replaced || !VoiceCallService.running) startService()
                } finally {
                    spotlight.keep(active)
                }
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
        // The screen turned: the engine reopens an open camera the right way up.
        turnsJob = scope.launch {
            NativeVideo.cameraTurns.collect {
                runningFor(target)?.let { running -> attempt("turn") { running.devicesChanged() } }
            }
        }
        placeJob = scope.launch {
            followCallPlace(client, data) { mutablePlace.value = it(mutablePlace.value) }
        }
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
        // A change of the settings while the call connected reaches it now.
        voice.give(running)
        // Pictures shown before the handle came are asked for and bound now.
        videos.callArrived(target)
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

    private fun releaseAttempt() {
        videos.reset()
        spotlight.reset()
        volumes.forgetGiven()
        redraw?.cancel()
        redraw = null
        shown = null
        heard?.close()
        heard = null
        placeJob?.cancel()
        turnsJob?.cancel()
        turnsJob = null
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
        // Push to talk's one input on the phone: the floating Hold to talk button.
        val TALK_BUTTON: ULong = 1u
    }
}
