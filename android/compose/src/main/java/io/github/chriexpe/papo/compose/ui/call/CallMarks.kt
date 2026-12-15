package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.avatarShape
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.MicOff
import io.github.chriexpe.papo.compose.ui.icons.ScreenShare
import io.github.chriexpe.papo.compose.ui.icons.Videocam
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The talking ring's width and its gap from the avatar (docs/design.md §17.1, §17.2). */
internal val CALL_RING = 2.dp

/**
 * [person]'s avatar at [size], ringed in `call.speaking` outside it, 2 away, while they talk. The
 * box is the avatar plus the ring's room, so a ring coming and going moves nothing.
 */
@Composable
internal fun CallAvatar(person: CallPerson, size: Dp, modifier: Modifier = Modifier) {
    val shape = avatarShape()
    Box(
        modifier
            .size(size + CALL_RING * 4)
            .then(
                if (person.talking) Modifier.border(CALL_RING, PapoTheme.colors.callSpeaking, shape)
                else Modifier
            ),
        contentAlignment = Alignment.Center,
    ) {
        UserAvatar(person.userId, person.name, Modifier.size(size), shape)
    }
}

/**
 * The marks at the end of a person's row (docs/design.md §17.1): the camera and a share in
 * `text.muted`, the microphone off in `danger`. Spoken through the row's own description.
 */
@Composable
internal fun CallMarks(person: CallPerson, modifier: Modifier = Modifier, iconSize: Dp = 16.dp) {
    Row(
        modifier,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val muted = PapoTheme.colors.textMuted
        if (person.sharing) Mark(Icons.Outlined.ScreenShare, muted, iconSize)
        if (person.cameraOn) Mark(Icons.Outlined.Videocam, muted, iconSize)
        if (person.micOff) Mark(Icons.Outlined.MicOff, PapoTheme.colors.danger, iconSize)
    }
}

@Composable
private fun Mark(icon: androidx.compose.ui.graphics.vector.ImageVector, tint: Color, size: Dp) {
    Icon(icon, null, Modifier.padding(1.dp).size(size), tint = tint)
}

/** How [person] is read aloud: the name, then their marks ("Lia, talking, camera on"). */
@Composable
internal fun spokenPerson(person: CallPerson): String = buildList {
    add(if (person.you) ui(R.string.call_you) else person.name)
    if (person.talking) add(ui(R.string.call_state_talking))
    if (person.micOff) add(ui(R.string.call_state_mic_off))
    if (person.cameraOn) add(ui(R.string.call_state_camera_on))
    if (person.sharing) add(ui(R.string.call_state_sharing))
}
    .joinToString(", ")
