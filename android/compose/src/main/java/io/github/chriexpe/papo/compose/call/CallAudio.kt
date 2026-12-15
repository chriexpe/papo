package io.github.chriexpe.papo.compose.call

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Android's side of a call's sound: exclusive transient audio focus for voice communication,
 * communication mode, and the communication device (earpiece, speaker, wired or USB, Bluetooth).
 * One lease at a time, held for one call attempt; focus and device changes are told to that
 * attempt's [Listener] only. What a focus loss means (the microphone goes off, and a regain never
 * turns it back on) is the SDK's. Main thread only.
 */
internal class CallAudio(context: Context) {
    /** The attempt holding the lease. */
    interface Listener {
        fun focusLost()

        fun focusRegained()

        fun devicesChanged()
    }

    private val audio = checkNotNull(context.getSystemService(AudioManager::class.java))
    private val main = Handler(Looper.getMainLooper())
    private val mainExecutor = context.mainExecutor
    private var focus: AudioFocusRequest? = null
    private var listener: Listener? = null
    private var focusHeld = false

    private val mutableOutput = MutableStateFlow<CallAudioOutput?>(null)
    private val mutableOutputs = MutableStateFlow<List<CallAudioOutput>>(emptyList())

    /** Where the call's sound plays now; null while no call holds the lease. */
    val output: StateFlow<CallAudioOutput?> = mutableOutput.asStateFlow()

    /** The outputs a call can choose now. */
    val outputs: StateFlow<List<CallAudioOutput>> = mutableOutputs.asStateFlow()

    private val devices =
        object : AudioDeviceCallback() {
            override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) {
                devicesChanged(added.mapNotNull { callAudioOutput(it.type) })
            }

            override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) {
                devicesChanged(emptyList())
            }
        }

    private val communicationDevice = AudioManager.OnCommunicationDeviceChangedListener { device ->
        if (focus != null) mutableOutput.value = device?.let { callAudioOutput(it.type) }
    }

    /**
     * Takes the lease for [listener]'s attempt: communication mode, the starting output and focus.
     * A lease held for another attempt is given up first. False when Android withholds focus for
     * now (a phone call is ringing or running): the lease is held all the same, and [listener]
     * hears [Listener.focusRegained] once Android hands focus over.
     */
    fun acquire(listener: Listener): Boolean {
        release()
        lateinit var request: AudioFocusRequest
        request =
            AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
                .setAudioAttributes(VOICE)
                .setAcceptsDelayedFocusGain(true)
                // A change posted for an earlier request never reaches a later attempt.
                .setOnAudioFocusChangeListener(
                    { change -> if (focus === request) focusChanged(listener, change) },
                    main,
                )
                .build()
        focus = request
        this.listener = listener
        audio.mode = AudioManager.MODE_IN_COMMUNICATION
        audio.registerAudioDeviceCallback(devices, main)
        audio.addOnCommunicationDeviceChangedListener(mainExecutor, communicationDevice)
        refreshOutputs()
        startingOutput(mutableOutputs.value)?.let(::route)
        focusHeld = audio.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return focusHeld
    }

    /**
     * Asks again for focus another app or a phone call took for good (the person turns the
     * microphone back on). Nothing happens when focus is held or no call holds the lease.
     */
    fun reclaim() {
        val request = focus ?: return
        if (focusHeld) return
        if (audio.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            focusHeld = true
            listener?.focusRegained()
        }
    }

    /** Gives the lease up: focus, communication mode and the chosen device. Idempotent. */
    fun release() {
        val request = focus ?: return
        focus = null
        listener = null
        focusHeld = false
        audio.unregisterAudioDeviceCallback(devices)
        audio.removeOnCommunicationDeviceChangedListener(communicationDevice)
        audio.clearCommunicationDevice()
        audio.mode = AudioManager.MODE_NORMAL
        audio.abandonAudioFocusRequest(request)
        mutableOutput.value = null
        mutableOutputs.value = emptyList()
    }

    /**
     * Sends the call's sound to [target]; false when no such device is there or no call holds it.
     */
    fun route(target: CallAudioOutput): Boolean {
        if (focus == null) return false
        val device =
            audio.availableCommunicationDevices.firstOrNull { callAudioOutput(it.type) == target }
                ?: return false
        val routed =
            try {
                audio.setCommunicationDevice(device)
            } catch (gone: IllegalArgumentException) {
                // The device left between the list and the choice.
                Log.w(TAG, "communication device refused: ${gone::class.simpleName}")
                false
            }
        if (routed) mutableOutput.value = target
        return routed
    }

    private fun focusChanged(holder: Listener, change: Int) {
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                focusHeld = false
                holder.focusLost()
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                focusHeld = true
                holder.focusRegained()
            }
        }
    }

    private fun devicesChanged(added: List<CallAudioOutput>) {
        val holder = listener ?: return
        refreshOutputs()
        outputAfterChange(mutableOutput.value, added, mutableOutputs.value)?.let(::route)
        holder.devicesChanged()
    }

    private fun refreshOutputs() {
        mutableOutputs.value =
            audio.availableCommunicationDevices.mapNotNull { callAudioOutput(it.type) }.distinct()
    }

    private companion object {
        const val TAG = "PapoCall"

        val VOICE: AudioAttributes =
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
    }
}
