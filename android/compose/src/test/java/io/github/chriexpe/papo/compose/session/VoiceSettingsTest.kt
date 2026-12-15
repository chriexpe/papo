package io.github.chriexpe.papo.compose.session

import com.papo.sdk.generated.FfiCallSettings
import com.papo.sdk.generated.FfiCameraFacing
import com.papo.sdk.generated.FfiInputMode
import com.papo.sdk.generated.FfiInputSettings
import com.papo.sdk.generated.FfiLocalAudio
import com.papo.sdk.generated.FfiNoiseSuppressionLevel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class VoiceSettingsTest {
    // The SDK's defaults stand in here: `defaultCallSettings` is native.
    private val defaults =
        FfiCallSettings(
            audio = FfiLocalAudio.Live,
            cameraOn = false,
            cameraFacing = FfiCameraFacing.FRONT,
            inputVolumePercent = 100u,
            outputVolumePercent = 100u,
            echoCancellation = true,
            noiseSuppression = true,
            noiseSuppressionLevel = FfiNoiseSuppressionLevel.LOW,
            input =
                FfiInputSettings(
                    mode = FfiInputMode.VOICE_ACTIVITY,
                    automaticSensitivity = true,
                    sensitivityDbov = (-52).toByte(),
                    releaseDelayMs = 200u,
                ),
        )

    @Test
    fun nothing_stored_is_the_sdk_defaults_with_the_microphone_on_at_join() {
        val settings = VoiceSettings.of(emptyMap<String, Any>(), defaults)
        assertEquals(100, settings.inputPercent)
        assertTrue(settings.noiseSuppression)
        assertTrue(settings.automaticSensitivity)
        assertEquals(-52, settings.sensitivityDbov)
        assertFalse(settings.joinMicrophoneOff)
        assertEquals(defaults, settings.joinSettings(defaults, microphone = true, camera = false))
    }

    @Test
    fun a_join_carries_what_the_page_changed() {
        val stored =
            mapOf(
                VoiceKeys.INPUT_VOLUME to 150,
                VoiceKeys.OUTPUT_VOLUME to 40,
                VoiceKeys.NOISE_LEVEL to "HIGH",
                VoiceKeys.ECHO_CANCELLATION to false,
                VoiceKeys.AUTOMATIC_SENSITIVITY to false,
                VoiceKeys.SENSITIVITY to -30,
            )
        val join =
            VoiceSettings.of(stored, defaults)
                .joinSettings(defaults, microphone = false, camera = true)
        assertEquals(FfiLocalAudio.MicOff, join.audio)
        assertTrue(join.cameraOn)
        assertEquals(150.toUShort(), join.inputVolumePercent)
        assertEquals(40.toUShort(), join.outputVolumePercent)
        assertEquals(FfiNoiseSuppressionLevel.HIGH, join.noiseSuppressionLevel)
        assertFalse(join.echoCancellation)
        assertFalse(join.input.automaticSensitivity)
        assertEquals((-30).toByte(), join.input.sensitivityDbov)
        assertEquals(FfiInputMode.VOICE_ACTIVITY, join.input.mode)
    }

    @Test
    fun stored_values_out_of_range_are_brought_back_into_it() {
        val stored =
            mapOf(
                VoiceKeys.INPUT_VOLUME to 900,
                VoiceKeys.SENSITIVITY to -127,
                VoiceKeys.NOISE_LEVEL to "LOUDEST",
            )
        val settings = VoiceSettings.of(stored, defaults)
        assertEquals(VOLUME_MOST, settings.inputPercent)
        assertEquals(SENSITIVITY_FLOOR_DBOV, settings.sensitivityDbov)
        assertEquals(FfiNoiseSuppressionLevel.LOW, settings.noiseLevel)
    }

    @Test
    fun the_meter_fills_from_the_floor_to_full_scale() {
        assertEquals(0f, meterShare(-127), 0f)
        assertEquals(0f, meterShare(SENSITIVITY_FLOOR_DBOV), 0f)
        assertEquals(0.5f, meterShare(-30), 0.0001f)
        assertEquals(1f, meterShare(0), 0f)
    }

    @Test
    fun push_to_talk_reaches_the_call_with_its_release_delay() {
        val stored = mapOf(VoiceKeys.PUSH_TO_TALK to true, VoiceKeys.RELEASE_DELAY to 2_000)
        val input = VoiceSettings.of(stored, defaults).input(defaults.input)
        assertEquals(FfiInputMode.PUSH_TO_TALK, input.mode)
        assertEquals(RELEASE_DELAY_MOST_MS.toUShort(), input.releaseDelayMs)
        val unset = VoiceSettings.of(emptyMap<String, Any>(), defaults)
        assertFalse(unset.pushToTalk)
        assertEquals(TalkButtonSide.Right, unset.talkButtonSide)
    }
}
