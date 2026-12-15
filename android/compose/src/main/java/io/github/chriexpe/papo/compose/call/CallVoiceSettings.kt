// The running call's side of Settings › Voice and video (papo-compose-design §7.7): a join starts
// from the page's values, and the call in progress follows each change of them. The values are
// `VoiceSettings`'; the call is `AppCalls`', which hands it over as it attaches. Main thread.

package io.github.chriexpe.papo.compose.call

import android.app.Application
import android.content.SharedPreferences
import android.util.Log
import com.papo.sdk.generated.FfiCall
import com.papo.sdk.generated.FfiCallSettings
import com.papo.sdk.generated.defaultCallSettings
import io.github.chriexpe.papo.compose.session.PREFERENCES_FILE
import io.github.chriexpe.papo.compose.session.VoiceKeys
import io.github.chriexpe.papo.compose.session.VoiceSettings
import io.github.chriexpe.papo.compose.session.input
import io.github.chriexpe.papo.compose.session.joinSettings
import io.github.chriexpe.papo.compose.ui.messages.key

internal class CallVoiceSettings(application: Application, private val running: () -> FfiCall?) {
    private val preferences = application.getSharedPreferences(PREFERENCES_FILE, 0)
    private val defaults by lazy { defaultCallSettings() }
    // Held in a field: preferences keep their listeners only weakly.
    private val changed = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key in VoiceKeys.call) running()?.let(::give)
    }

    /** Starts following the page; the call running then gets each change. */
    fun start() {
        preferences.registerOnSharedPreferenceChangeListener(changed)
    }

    /** How a join starts, with the microphone and camera as the join controls say. */
    fun joinSettings(microphone: Boolean, camera: Boolean): FfiCallSettings =
        current().joinSettings(defaults, microphone, camera)

    /**
     * Gives [call] the page's values: as it attaches (a change made while it connected), and on
     * each change after.
     */
    fun give(call: FfiCall) {
        val settings = current()
        // Each on its own: one the SDK refuses leaves the others applied.
        attempt("input volume") { call.setInputVolume(settings.inputPercent.toUShort()) }
        attempt("output volume") { call.setOutputVolume(settings.outputPercent.toUShort()) }
        attempt("noise suppression") { call.setNoiseSuppression(settings.noiseSuppression) }
        attempt("noise level") { call.setNoiseSuppressionLevel(settings.noiseLevel) }
        attempt("echo cancellation") { call.setEchoCancellation(settings.echoCancellation) }
        attempt("input") { call.setInput(settings.input(defaults.input)) }
    }

    private fun current() = VoiceSettings.of(preferences.all, defaults)

    private inline fun attempt(what: String, block: () -> Unit) {
        try {
            block()
        } catch (refused: Exception) {
            Log.w(TAG, "call $what refused: ${refused::class.simpleName}")
        }
    }

    private companion object {
        const val TAG = "PapoCall"
    }
}
