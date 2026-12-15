// Settings › Voice and video's values (papo-compose-design §7.7, after docs/design.md §17.9): the
// call settings this phone keeps, one set for every account, as the desktop keeps its own. Only
// what the person changed is stored; every other value is the SDK's default
// (`defaultCallSettings`). A join starts from them, and `AppCalls` hands each change to the running
// call.

package io.github.chriexpe.papo.compose.session

import com.papo.sdk.generated.FfiCallSettings
import com.papo.sdk.generated.FfiCameraFacing
import com.papo.sdk.generated.FfiInputMode
import com.papo.sdk.generated.FfiInputSettings
import com.papo.sdk.generated.FfiLocalAudio
import com.papo.sdk.generated.FfiNoiseSuppressionLevel
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.key

/** The quietest sensitivity the page offers, in dBov: the meter's floor, as the desktop's. */
internal const val SENSITIVITY_FLOOR_DBOV = -60

/** The volumes' highest value, in percent. */
internal const val VOLUME_MOST = 200

/** The volume sliders' step, in percent. */
internal const val VOLUME_STEP_PERCENT = 5

/** The preference keys, in the device preferences file (`PREFERENCES_FILE`). */
internal object VoiceKeys {
    const val INPUT_VOLUME = "call-input-volume"
    const val OUTPUT_VOLUME = "call-output-volume"
    const val NOISE_SUPPRESSION = "call-noise-suppression"
    const val NOISE_LEVEL = "call-noise-level"
    const val ECHO_CANCELLATION = "call-echo-cancellation"
    const val AUTOMATIC_SENSITIVITY = "call-automatic-sensitivity"
    const val SENSITIVITY = "call-sensitivity"
    const val JOIN_MICROPHONE_OFF = "call-join-microphone-off"
    const val PUSH_TO_TALK = "call-push-to-talk"
    const val RELEASE_DELAY = "call-release-delay"
    const val TALK_BUTTON_SIDE = "call-talk-button-side"

    /** Every key whose change a running call follows. */
    val call =
        setOf(
            INPUT_VOLUME,
            OUTPUT_VOLUME,
            NOISE_SUPPRESSION,
            NOISE_LEVEL,
            ECHO_CANCELLATION,
            AUTOMATIC_SENSITIVITY,
            SENSITIVITY,
            PUSH_TO_TALK,
            RELEASE_DELAY,
        )
}

/** The release delay's step on its slider, as the desktop's. */
internal const val RELEASE_DELAY_STEP_MS = 10

/** The longest release delay, as the SDK takes it. */
internal const val RELEASE_DELAY_MOST_MS = 1000

/** Which edge of the screen Hold to talk floats on. */
internal enum class TalkButtonSide(val value: String, val labelId: Int) {
    Right("right", R.string.voice_talk_side_right),
    Left("left", R.string.voice_talk_side_left);

    companion object {
        fun from(value: String?) = entries.firstOrNull { it.value == value } ?: Right
    }
}

/** The page's values. */
internal data class VoiceSettings(
    /** The microphone's gain, 0–200 %. */
    val inputPercent: Int,
    /** The call's sound, 0–200 %. */
    val outputPercent: Int,
    val noiseSuppression: Boolean,
    val noiseLevel: FfiNoiseSuppressionLevel,
    val echoCancellation: Boolean,
    /** The SDK's speech detector decides what is sent; off, [sensitivityDbov] does. */
    val automaticSensitivity: Boolean,
    /** Sound under this level, in dBov, is not sent. */
    val sensitivityDbov: Int,
    /** The join controls start with the microphone off. */
    val joinMicrophoneOff: Boolean,
    /** Push to talk: the microphone is sent only while Hold to talk is held. */
    val pushToTalk: Boolean = false,
    /** How long the microphone stays open after Hold to talk is let go, in milliseconds. */
    val releaseDelayMs: Int = 200,
    val talkButtonSide: TalkButtonSide = TalkButtonSide.Right,
) {
    companion object {
        /** The stored [values] (a preferences file's), over the SDK's [defaults]. */
        fun of(values: Map<String, *>, defaults: FfiCallSettings): VoiceSettings {
            fun int(key: String, default: Int) = values[key] as? Int ?: default
            fun boolean(key: String, default: Boolean) = values[key] as? Boolean ?: default
            val level = values[VoiceKeys.NOISE_LEVEL] as? String
            return VoiceSettings(
                inputPercent =
                    int(VoiceKeys.INPUT_VOLUME, defaults.inputVolumePercent.toInt())
                        .coerceIn(0, VOLUME_MOST),
                outputPercent =
                    int(VoiceKeys.OUTPUT_VOLUME, defaults.outputVolumePercent.toInt())
                        .coerceIn(0, VOLUME_MOST),
                noiseSuppression = boolean(VoiceKeys.NOISE_SUPPRESSION, defaults.noiseSuppression),
                noiseLevel =
                    FfiNoiseSuppressionLevel.entries.firstOrNull { it.name == level }
                        ?: defaults.noiseSuppressionLevel,
                echoCancellation = boolean(VoiceKeys.ECHO_CANCELLATION, defaults.echoCancellation),
                automaticSensitivity =
                    boolean(VoiceKeys.AUTOMATIC_SENSITIVITY, defaults.input.automaticSensitivity),
                sensitivityDbov =
                    int(VoiceKeys.SENSITIVITY, defaults.input.sensitivityDbov.toInt())
                        .coerceIn(SENSITIVITY_FLOOR_DBOV, 0),
                joinMicrophoneOff = boolean(VoiceKeys.JOIN_MICROPHONE_OFF, false),
                pushToTalk =
                    boolean(
                        VoiceKeys.PUSH_TO_TALK,
                        defaults.input.mode == FfiInputMode.PUSH_TO_TALK,
                    ),
                releaseDelayMs =
                    int(VoiceKeys.RELEASE_DELAY, defaults.input.releaseDelayMs.toInt())
                        .coerceIn(0, RELEASE_DELAY_MOST_MS),
                talkButtonSide = TalkButtonSide.from(values[VoiceKeys.TALK_BUTTON_SIDE] as? String),
            )
        }
    }
}

/**
 * How a join starts: the microphone and camera as the join controls say (docs/design.md §17.2), the
 * front camera (§7.6), the rest as this page says over the SDK's [defaults].
 */
internal fun VoiceSettings.joinSettings(
    defaults: FfiCallSettings,
    microphone: Boolean,
    camera: Boolean,
): FfiCallSettings =
    defaults.copy(
        audio = if (microphone) FfiLocalAudio.Live else FfiLocalAudio.MicOff,
        cameraOn = camera,
        cameraFacing = FfiCameraFacing.FRONT,
        inputVolumePercent = inputPercent.toUShort(),
        outputVolumePercent = outputPercent.toUShort(),
        echoCancellation = echoCancellation,
        noiseSuppression = noiseSuppression,
        noiseSuppressionLevel = noiseLevel,
        input = input(defaults.input),
    )

/** Voice activity or push to talk, as this page says. */
internal fun VoiceSettings.input(defaults: FfiInputSettings): FfiInputSettings =
    defaults.copy(
        mode = if (pushToTalk) FfiInputMode.PUSH_TO_TALK else FfiInputMode.VOICE_ACTIVITY,
        automaticSensitivity = automaticSensitivity,
        sensitivityDbov = sensitivityDbov.toByte(),
        releaseDelayMs = releaseDelayMs.toUShort(),
    )

/**
 * How much of the meter [levelDbov] fills: none at the floor or under it, all of it at 0, as the
 * desktop's meter.
 */
internal fun meterShare(levelDbov: Int): Float =
    ((levelDbov - SENSITIVITY_FLOOR_DBOV).toFloat() / -SENSITIVITY_FLOOR_DBOV).coerceIn(0f, 1f)
