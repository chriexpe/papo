package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.pressScale
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.CallEnd
import io.github.chriexpe.papo.compose.ui.icons.Cameraswitch
import io.github.chriexpe.papo.compose.ui.icons.Mic
import io.github.chriexpe.papo.compose.ui.icons.MicOff
import io.github.chriexpe.papo.compose.ui.icons.ScreenShare
import io.github.chriexpe.papo.compose.ui.icons.StopScreenShare
import io.github.chriexpe.papo.compose.ui.icons.Videocam
import io.github.chriexpe.papo.compose.ui.icons.VideocamOff
import io.github.chriexpe.papo.compose.ui.icons.VolumeOff
import io.github.chriexpe.papo.compose.ui.icons.VolumeUp
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/** The control pill's height and its buttons' (papo-compose-design §7.4). */
private val CONTROL_PILL = 64.dp
private val CONTROL_BUTTON = 48.dp

/**
 * What a call button's tint says (papo-compose-design §7.5): off where you expect on is a washed
 * `danger`, on where you expect off is the accent, Leave the one solid red.
 */
internal enum class CallTone {
    Rest,
    Off,
    On,
    Leave,
}

/**
 * One of the call's buttons: [icon] alone, its state in its [tone], read aloud as [label] (the
 * action it takes, "Turn off microphone"). [text] adds a word beside the icon (Join).
 */
@Composable
internal fun CallButton(
    icon: ImageVector,
    label: String,
    tone: CallTone,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = CONTROL_BUTTON,
    text: String? = null,
) {
    val colors = PapoTheme.colors
    val (fill, ink) =
        when (tone) {
            CallTone.Rest -> colors.surfacePillHover to colors.textSecondary
            CallTone.Off -> colors.callOff to colors.danger
            CallTone.On -> colors.accent to colors.accentOn
            CallTone.Leave -> colors.callLeave to androidx.compose.ui.graphics.Color.White
        }
    val interactions = remember { MutableInteractionSource() }
    Row(
        modifier
            .height(height)
            .pressScale(interactions)
            .clip(PapoTheme.look.pillShape)
            .background(fill)
            .clickable(interactions, indication = null, role = Role.Button, onClick = onClick)
            .semantics(mergeDescendants = true) { contentDescription = label }
            .padding(horizontal = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, Modifier.size(22.dp), tint = ink)
        if (text != null) Text(text, style = PapoTheme.look.type.bodyStrong, color = ink)
    }
}

/** The call screen's control pill: one row of equal buttons on the glass (§7.4). */
@Composable
internal fun CallControlPill(
    modifier: Modifier = Modifier,
    buttons: @Composable RowScope.() -> Unit,
) {
    GlassPill(
        modifier.fillMaxWidth().height(CONTROL_PILL),
        shape =
            androidx.compose.foundation.shape.RoundedCornerShape(
                PapoTheme.look.pillCorner(CONTROL_PILL)
            ),
    ) {
        Row(
            Modifier.fillMaxWidth().padding(8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            buttons()
        }
    }
}

/** The microphone's button: on at rest, off in washed `danger`; sound off shows as off too. */
@Composable
internal fun MicrophoneButton(on: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    CallButton(
        if (on) Icons.Outlined.Mic else Icons.Outlined.MicOff,
        ui(if (on) R.string.call_mic_off else R.string.call_mic_on),
        if (on) CallTone.Rest else CallTone.Off,
        onClick,
        modifier,
    )
}

/** The camera's button: off at rest, on in the accent. */
@Composable
internal fun CameraButton(on: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    CallButton(
        if (on) Icons.Outlined.Videocam else Icons.Outlined.VideocamOff,
        ui(if (on) R.string.call_camera_off else R.string.call_camera_on),
        if (on) CallTone.On else CallTone.Rest,
        onClick,
        modifier,
    )
}

/**
 * Switches between the phone's front and back cameras; shown only while the camera is on (§7.6).
 */
@Composable
internal fun FlipCameraButton(onClick: () -> Unit, modifier: Modifier = Modifier) {
    CallButton(
        Icons.Outlined.Cameraswitch,
        ui(R.string.call_flip_camera),
        CallTone.Rest,
        onClick,
        modifier,
    )
}

/** Share screen: off at rest, on in the accent while you share (docs/design.md §17.2). */
@Composable
internal fun ShareButton(on: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    CallButton(
        if (on) Icons.Outlined.StopScreenShare else Icons.Outlined.ScreenShare,
        ui(if (on) R.string.call_stop_share else R.string.call_share),
        if (on) CallTone.On else CallTone.Rest,
        onClick,
        modifier,
    )
}

/** Sound: on at rest, off in washed `danger`; it opens the sound sheet (§7.6). */
@Composable
internal fun SoundButton(off: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    CallButton(
        if (off) Icons.Outlined.VolumeOff else Icons.Outlined.VolumeUp,
        ui(R.string.call_sound),
        if (off) CallTone.Off else CallTone.Rest,
        onClick,
        modifier,
    )
}

/** Leave: the one solid red, never asking (docs/design.md §17.3). */
@Composable
internal fun LeaveButton(onClick: () -> Unit, modifier: Modifier = Modifier) {
    CallButton(Icons.Outlined.CallEnd, ui(R.string.call_leave), CallTone.Leave, onClick, modifier)
}

/** The square a tile's mic-off badge sits in. */
@Composable
internal fun MicOffBadge(modifier: Modifier = Modifier) {
    Box(
        modifier
            .size(24.dp)
            .clip(PapoTheme.look.pillShape)
            .background(PapoTheme.colors.surfacePill),
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.Outlined.MicOff, null, Modifier.size(14.dp), tint = PapoTheme.colors.danger)
    }
}

/** The camera badge on an avatar whose camera waits for a tile (docs/design.md §17.12). */
@Composable
internal fun CameraBadge(modifier: Modifier = Modifier) {
    Box(
        modifier
            .size(24.dp)
            .clip(PapoTheme.look.pillShape)
            .background(PapoTheme.colors.surfacePill),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            Icons.Outlined.Videocam,
            null,
            Modifier.size(12.dp),
            tint = PapoTheme.colors.textSecondary,
        )
    }
}
