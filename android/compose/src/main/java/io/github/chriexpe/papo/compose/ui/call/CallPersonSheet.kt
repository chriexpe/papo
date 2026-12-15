package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.call.Volume
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.PapoSlider
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ChatBubbleOutline
import io.github.chriexpe.papo.compose.ui.icons.PersonOutline
import io.github.chriexpe.papo.compose.ui.settings.CameraBackgroundSetting
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlin.math.roundToInt

/** How far the volume moves per step, in percent. */
private const val VOLUME_STEP = 5f

/**
 * A person in the call (papo-compose-design §7.6, after docs/design.md §17.6): their avatar, name
 * and marks; then, for anyone but you inside a call you are in ([onVolume] given), their volume for
 * you (0 to 200 %) and Mute for me; then View profile and, for others, Message.
 */
@Composable
internal fun CallPersonSheet(
    person: CallPerson,
    onVolume: ((Volume) -> Unit)?,
    onProfile: () -> Unit,
    onMessage: (() -> Unit)?,
    onDismiss: () -> Unit,
) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    PapoSheet(onDismiss, rows = true) {
        Column(verticalArrangement = Arrangement.spacedBy(look.spaceLg)) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = look.spaceMd),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
            ) {
                CallAvatar(person, 48.dp)
                Text(
                    if (person.you) ui(R.string.call_you) else person.name,
                    Modifier.weight(1f),
                    style = look.type.sheetTitle,
                    color = colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                CallMarks(person, iconSize = 20.dp)
            }
            if (person.you) CameraBackgroundSetting()
            if (onVolume != null && !person.you) {
                RowGroup {
                    row {
                        PapoSlider(
                            ui(R.string.call_volume),
                            person.volume.percent.toFloat(),
                            0f..Volume.MOST.toFloat(),
                            VOLUME_STEP,
                            "${person.volume.percent} %",
                            onChange = { onVolume(person.volume.copy(percent = it.roundToInt())) },
                            // A row of the block, as the rows around it.
                            Modifier.clip(rowShape())
                                .background(colors.surfaceTile)
                                .padding(horizontal = look.spaceLg, vertical = look.spaceMd),
                        )
                    }
                    row {
                        SettingRow(
                            ui(R.string.call_mute_for_me),
                            summary = ui(R.string.call_volume_sub),
                            end =
                                RowEnd.Switch(person.volume.muted) { muted ->
                                    onVolume(person.volume.copy(muted = muted))
                                },
                        )
                    }
                }
            }
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.call_view_profile),
                        icon = Icons.Outlined.PersonOutline,
                        end = RowEnd.Opens(),
                        onClick = onProfile,
                    )
                }
                if (onMessage != null && !person.you)
                    row {
                        SettingRow(
                            ui(R.string.message),
                            icon = Icons.Outlined.ChatBubbleOutline,
                            end = RowEnd.Opens(),
                            onClick = onMessage,
                        )
                    }
            }
        }
    }
}
