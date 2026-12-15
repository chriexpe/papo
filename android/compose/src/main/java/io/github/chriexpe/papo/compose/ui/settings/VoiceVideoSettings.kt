// Settings › Voice and video (papo-compose-design §7.7, after docs/design.md §17.9): the preview of
// what others see with Test camera and the camera background; Microphone (Input volume, Level with
// Test microphone, Input mode, then voice activity's Automatic sensitivity or Sensitivity, or push
// to talk's Release delay and Hold to talk's side, then Noise suppression with its level and Echo
// cancellation where the SDK runs them); Speaker (Output volume, Play a test sound); Calls (Join
// with the microphone off). Every value is this phone's (`VoiceSettings`).
//
// Left out on the phone (§7.7): the device menus (the Sound sheet picks the output), Call
// controls, Leaving the call's channel and Shortcuts anywhere.

package io.github.chriexpe.papo.compose.ui.settings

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
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.RELEASE_DELAY_MOST_MS
import io.github.chriexpe.papo.compose.session.RELEASE_DELAY_STEP_MS
import io.github.chriexpe.papo.compose.session.SENSITIVITY_FLOOR_DBOV
import io.github.chriexpe.papo.compose.session.TalkButtonSide
import io.github.chriexpe.papo.compose.session.VOLUME_MOST
import io.github.chriexpe.papo.compose.session.VOLUME_STEP_PERCENT
import io.github.chriexpe.papo.compose.session.VoiceKeys
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.call.callImageState
import io.github.chriexpe.papo.compose.ui.common.ChosenCheck
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.PapoSlider
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.server.labelId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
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
    var choosing by remember { mutableStateOf<VoiceChoice?>(null) }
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
                    ui(R.string.voice_input_mode),
                    end = RowEnd.Choice(ui(inputModeName(settings.pushToTalk))),
                    target = "voice-input-mode",
                    onClick = { choosing = VoiceChoice.InputMode },
                )
            }
            if (settings.pushToTalk) {
                row {
                    PapoSlider(
                        ui(R.string.voice_release_delay),
                        settings.releaseDelayMs.toFloat(),
                        0f..RELEASE_DELAY_MOST_MS.toFloat(),
                        RELEASE_DELAY_STEP_MS.toFloat(),
                        ui(R.string.voice_release_delay_value, settings.releaseDelayMs),
                        onChange = { prefs.set(VoiceKeys.RELEASE_DELAY, it.roundToInt()) },
                        rowModifier("voice-release-delay"),
                    )
                }
                row {
                    SettingRow(
                        ui(R.string.voice_talk_side),
                        summary = ui(R.string.voice_talk_side_sub),
                        end = RowEnd.Choice(ui(settings.talkButtonSide.labelId)),
                        target = "voice-talk-side",
                        onClick = { choosing = VoiceChoice.TalkSide },
                    )
                }
            } else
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
            if (!settings.pushToTalk && !settings.automaticSensitivity)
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
                            onClick = { choosing = VoiceChoice.NoiseLevel },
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
    when (choosing) {
        VoiceChoice.NoiseLevel ->
            ChoiceSheet(
                ui(R.string.voice_noise_level),
                FfiNoiseSuppressionLevel.entries.map { it.label to it },
                settings.noiseLevel,
                "voice-noise-level",
                onDismiss = { choosing = null },
            ) {
                prefs.set(VoiceKeys.NOISE_LEVEL, it.name)
            }
        VoiceChoice.InputMode ->
            ChoiceSheet(
                ui(R.string.voice_input_mode),
                listOf(false, true).map { ui(inputModeName(it)) to it },
                settings.pushToTalk,
                "voice-input-mode",
                onDismiss = { choosing = null },
            ) {
                prefs.set(VoiceKeys.PUSH_TO_TALK, it)
            }
        VoiceChoice.TalkSide ->
            ChoiceSheet(
                ui(R.string.voice_talk_side),
                TalkButtonSide.entries.map { ui(it.labelId) to it },
                settings.talkButtonSide,
                "voice-talk-side",
                onDismiss = { choosing = null },
            ) {
                prefs.set(VoiceKeys.TALK_BUTTON_SIDE, it.value)
            }
        null -> Unit
    }
}

/** The page's lists chosen from in a sheet. */
private enum class VoiceChoice {
    NoiseLevel,
    InputMode,
    TalkSide,
}

private fun inputModeName(pushToTalk: Boolean) =
    if (pushToTalk) R.string.voice_push_to_talk else R.string.voice_activity

/** A sheet of [options] (name and value), [current] ticked; a pick closes it. */
@Composable
private fun <T> ChoiceSheet(
    title: String,
    options: List<Pair<String, T>>,
    current: T,
    tag: String,
    onDismiss: () -> Unit,
    onPick: (T) -> Unit,
) {
    PapoSheet(onDismiss = onDismiss, title = title, rows = true) {
        RowGroup {
            options.forEachIndexed { index, (name, value) ->
                row {
                    SettingRow(
                        name,
                        Modifier.testTag("$tag-$index"),
                        selected = value == current,
                        onClick = {
                            onPick(value)
                            onDismiss()
                        },
                    ) {
                        ChosenCheck(value == current)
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
            "voice-input-mode",
            SettingsPages.VOICE,
            ui(R.string.voice_input_mode),
            "${ui(R.string.voice_activity)} · ${ui(R.string.voice_push_to_talk)}",
            "ptt push talk ${ui(R.string.voice_hold_to_talk)} ${ui(R.string.voice_release_delay)}",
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
