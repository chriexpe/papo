// Settings › Voice and video (papo-compose-design §7.7, after docs/design.md §17.9): the preview of
// what others see with Test camera and the camera background; Microphone (Input volume, Level with
// Test microphone, Automatic sensitivity or Sensitivity, then Noise suppression with its level and
// Echo cancellation where the SDK runs them); Speaker (Output volume, Play a test sound); Calls
// (Join with the microphone off). Every value is this phone's (`VoiceSettings`).
//
// Left out on the phone (§7.7): push to talk, the device menus (the Sound sheet picks the output),
// Call controls, Leaving the call's channel and Shortcuts anywhere.

package io.github.chriexpe.papo.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiNoiseSuppressionLevel
import com.papo.sdk.generated.defaultCallSettings
import kotlin.math.roundToInt

@Composable
internal fun VoiceVideoSettings(onBack: () -> Unit, feedback: (String) -> Unit) {
    val prefs = LocalClientPreferences.current
    val client = readyClient()
    val defaults = remember { defaultCallSettings() }
    val support = remember(client) { client?.audioSupport() }
    val tests = remember(client) { client?.deviceTests() }
    DisposableEffect(tests) { onDispose { tests?.close() } }
    val settings = prefs.voiceSettings(defaults)
    val call by callImageState()
    var choosingLevel by remember { mutableStateOf(false) }
    SettingsPage(
        ui(R.string.voice_and_video),
        onBack,
        Modifier.testTag("voice-settings"),
        scope = ui(R.string.scope_device),
    ) {
        if (tests != null) RowGroup { row { CameraPreviewBlock(tests, call, feedback) } }
        CameraBackgroundSetting()
        RowGroup(label = ui(R.string.voice_microphone)) {
            row {
                VolumeRow(
                    ui(R.string.voice_input_volume),
                    settings.inputPercent,
                    "voice-input-volume",
                ) {
                    prefs.set(VoiceKeys.INPUT_VOLUME, it)
                }
            }
            if (tests != null)
                row {
                    MicrophoneLevelRow(
                        tests,
                        settings,
                        settings.sensitivityDbov.takeUnless { settings.automaticSensitivity },
                        feedback,
                    )
                }
            row {
                SettingRow(
                    ui(R.string.voice_automatic_sensitivity),
                    summary =
                        ui(
                            if (support?.speechDetection == false)
                                R.string.voice_automatic_sensitivity_unavailable
                            else R.string.voice_automatic_sensitivity_sub
                        ),
                    end =
                        RowEnd.Switch(settings.automaticSensitivity) {
                            prefs.set(VoiceKeys.AUTOMATIC_SENSITIVITY, it)
                        },
                    target = "voice-automatic-sensitivity",
                )
            }
            if (!settings.automaticSensitivity)
                row {
                    PapoSlider(
                        ui(R.string.voice_sensitivity),
                        settings.sensitivityDbov.toFloat(),
                        SENSITIVITY_FLOOR_DBOV.toFloat()..0f,
                        1f,
                        ui(R.string.voice_sensitivity_value, settings.sensitivityDbov),
                        onChange = { prefs.set(VoiceKeys.SENSITIVITY, it.roundToInt()) },
                        rowModifier("voice-sensitivity"),
                    )
                }
            if (support?.processing == true) {
                row {
                    SettingRow(
                        ui(R.string.voice_noise_suppression),
                        end =
                            RowEnd.Switch(settings.noiseSuppression) {
                                prefs.set(VoiceKeys.NOISE_SUPPRESSION, it)
                            },
                        target = "voice-noise-suppression",
                    )
                }
                if (settings.noiseSuppression)
                    row {
                        SettingRow(
                            ui(R.string.voice_noise_level),
                            end = RowEnd.Choice(settings.noiseLevel.label),
                            target = "voice-noise-level",
                            onClick = { choosingLevel = true },
                        )
                    }
                row {
                    SettingRow(
                        ui(R.string.voice_echo_cancellation),
                        end =
                            RowEnd.Switch(settings.echoCancellation) {
                                prefs.set(VoiceKeys.ECHO_CANCELLATION, it)
                            },
                        target = "voice-echo-cancellation",
                    )
                }
            }
        }
        RowGroup(label = ui(R.string.voice_speaker)) {
            row {
                VolumeRow(
                    ui(R.string.voice_output_volume),
                    settings.outputPercent,
                    "voice-output-volume",
                ) {
                    prefs.set(VoiceKeys.OUTPUT_VOLUME, it)
                }
            }
            if (tests != null) row { TestSoundRow(tests, settings.outputPercent, feedback) }
        }
        SettingsNote(ui(R.string.voice_output_volume_sub))
        RowGroup(label = ui(R.string.voice_calls)) {
            row {
                SettingRow(
                    ui(R.string.voice_join_microphone_off),
                    summary = ui(R.string.voice_join_microphone_off_sub),
                    end =
                        RowEnd.Switch(settings.joinMicrophoneOff) {
                            prefs.set(VoiceKeys.JOIN_MICROPHONE_OFF, it)
                        },
                    target = "voice-join-microphone-off",
                )
            }
        }
    }
    if (choosingLevel)
        PapoSheet(
            onDismiss = { choosingLevel = false },
            title = ui(R.string.voice_noise_level),
            rows = true,
        ) {
            RowGroup {
                FfiNoiseSuppressionLevel.entries.forEach { level ->
                    row {
                        SettingRow(
                            level.label,
                            Modifier.testTag("voice-noise-level-${level.name.lowercase()}"),
                            selected = level == settings.noiseLevel,
                            onClick = {
                                prefs.set(VoiceKeys.NOISE_LEVEL, level.name)
                                choosingLevel = false
                            },
                        ) {
                            ChosenCheck(level == settings.noiseLevel)
                        }
                    }
                }
            }
        }
}

/** A volume, 0–200 % on 5 % steps. */
@Composable
private fun VolumeRow(title: String, percent: Int, tag: String, onChange: (Int) -> Unit) {
    PapoSlider(
        title,
        percent.toFloat(),
        0f..VOLUME_MOST.toFloat(),
        VOLUME_STEP_PERCENT.toFloat(),
        "$percent %",
        onChange = { onChange(it.roundToInt()) },
        rowModifier(tag),
    )
}

/** A slider as a row of its block, as the rows around it; [target] is its search target. */
@Composable
private fun rowModifier(target: String): Modifier {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    return Modifier.clip(rowShape())
        .background(colors.surfaceTile)
        .then(settingTarget(target))
        .padding(horizontal = look.spaceLg, vertical = look.spaceMd)
        .testTag(target)
}

/** Voice and video's rows (§7.7). */
internal fun voiceEntries(): List<SettingEntry> =
    listOf(
        SettingEntry(
            "voice-input-volume",
            SettingsPages.VOICE,
            ui(R.string.voice_input_volume),
            ui(R.string.voice_microphone),
            "mic gain",
        ),
        SettingEntry(
            "voice-automatic-sensitivity",
            SettingsPages.VOICE,
            ui(R.string.voice_automatic_sensitivity),
            ui(R.string.voice_automatic_sensitivity_sub),
            "${ui(R.string.voice_sensitivity)} voice activity mic",
        ),
        SettingEntry(
            "voice-noise-suppression",
            SettingsPages.VOICE,
            ui(R.string.voice_noise_suppression),
            ui(R.string.voice_microphone),
            "${ui(R.string.voice_echo_cancellation)} noise echo",
        ),
        SettingEntry(
            "voice-output-volume",
            SettingsPages.VOICE,
            ui(R.string.voice_output_volume),
            ui(R.string.voice_speaker),
            "${ui(R.string.voice_test_sound)} sound",
        ),
        SettingEntry(
            "voice-join-microphone-off",
            SettingsPages.VOICE,
            ui(R.string.voice_join_microphone_off),
            ui(R.string.voice_join_microphone_off_sub),
            "mute join call",
        ),
    )
