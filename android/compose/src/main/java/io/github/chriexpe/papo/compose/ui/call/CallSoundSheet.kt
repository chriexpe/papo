package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material.icons.Icons
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallAudioOutput
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.Bluetooth
import io.github.chriexpe.papo.compose.ui.icons.Headphones
import io.github.chriexpe.papo.compose.ui.icons.PhoneInTalk
import io.github.chriexpe.papo.compose.ui.icons.VolumeUp
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/**
 * The call's sound (papo-compose-design §7.6): the call's sound on or off (off turns the microphone
 * off too, as on the desktop), then where it plays, the current output ticked. An output Android
 * does not offer now is left out.
 */
@Composable
internal fun CallSoundSheet(
    soundOff: Boolean,
    outputs: List<CallAudioOutput>,
    current: CallAudioOutput?,
    onSoundOff: (Boolean) -> Unit,
    onOutput: (CallAudioOutput) -> Unit,
    onDismiss: () -> Unit,
) {
    PapoSheet(onDismiss, title = ui(R.string.call_sound), onDone = onDismiss, rows = true) {
        Column(verticalArrangement = Arrangement.spacedBy(PapoTheme.look.spaceLg)) {
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.call_sound_switch),
                        summary = ui(R.string.call_sound_switch_sub),
                        end = RowEnd.Switch(!soundOff) { on -> onSoundOff(!on) },
                    )
                }
            }
            if (outputs.size > 1)
                RowGroup(Modifier) {
                    outputs.forEach { output ->
                        row {
                            SettingRow(
                                ui(output.label),
                                icon = output.icon,
                                selected = output == current,
                                onClick = { onOutput(output) },
                            )
                        }
                    }
                }
        }
    }
}

private val CallAudioOutput.label: Int
    get() =
        when (this) {
            CallAudioOutput.Speaker -> R.string.call_output_speaker
            CallAudioOutput.Earpiece -> R.string.call_output_earpiece
            CallAudioOutput.Wired -> R.string.call_output_wired
            CallAudioOutput.Bluetooth -> R.string.call_output_bluetooth
        }

private val CallAudioOutput.icon: ImageVector
    get() =
        when (this) {
            CallAudioOutput.Speaker -> Icons.Outlined.VolumeUp
            CallAudioOutput.Earpiece -> Icons.Outlined.PhoneInTalk
            CallAudioOutput.Wired -> Icons.Outlined.Headphones
            CallAudioOutput.Bluetooth -> Icons.Outlined.Bluetooth
        }
