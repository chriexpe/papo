package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.Cameraswitch
import io.github.chriexpe.papo.compose.ui.icons.OpenInFull
import io.github.chriexpe.papo.compose.ui.icons.Videocam
import io.github.chriexpe.papo.compose.ui.icons.VideocamOff
import io.github.chriexpe.papo.compose.ui.icons.VolumeOff
import io.github.chriexpe.papo.compose.ui.icons.VolumeUp
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/**
 * The call's actions, grown out of the row (papo-compose-design §7.1): equal tiles, Show video
 * (only while someone's camera or share is on and its card is folded away), Camera, Sound and Open
 * call. Show video and Open call are left out where they have nowhere to lead.
 */
@Composable
internal fun CallActionTiles(
    call: CallImage,
    onCamera: () -> Unit,
    onSound: () -> Unit,
    onOpenCall: (() -> Unit)?,
    onShowVideo: (() -> Unit)? = null,
    onFlipCamera: (() -> Unit)? = null,
) {
    Row(
        Modifier.fillMaxWidth().padding(start = 8.dp, end = 8.dp, bottom = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        // Only while someone's camera or share is on and folded away (§7.1).
        if (onShowVideo != null)
            ActionTile(
                Icons.Outlined.Videocam,
                ui(R.string.call_show_video),
                ui(R.string.call_show_video),
                CallTone.Rest,
                onShowVideo,
                Modifier.weight(1f),
            )
        ActionTile(
            if (call.cameraOn) Icons.Outlined.Videocam else Icons.Outlined.VideocamOff,
            ui(R.string.camera),
            ui(if (call.cameraOn) R.string.call_camera_off else R.string.call_camera_on),
            if (call.cameraOn) CallTone.On else CallTone.Rest,
            onCamera,
            Modifier.weight(1f),
        )
        if (call.cameraOn && onFlipCamera != null)
            ActionTile(
                Icons.Outlined.Cameraswitch,
                ui(R.string.call_flip_camera),
                ui(R.string.call_flip_camera),
                CallTone.Rest,
                onFlipCamera,
                Modifier.weight(1f),
            )
        ActionTile(
            if (call.soundOff) Icons.Outlined.VolumeOff else Icons.Outlined.VolumeUp,
            ui(R.string.call_sound),
            ui(R.string.call_sound),
            if (call.soundOff) CallTone.Off else CallTone.Rest,
            onSound,
            Modifier.weight(1f),
        )
        if (onOpenCall != null)
            ActionTile(
                Icons.Outlined.OpenInFull,
                ui(R.string.call_open),
                ui(R.string.call_open),
                CallTone.Rest,
                onOpenCall,
                Modifier.weight(1f),
            )
    }
}

/** One action tile: its button, then its name under it. */
@Composable
private fun ActionTile(
    icon: ImageVector,
    name: String,
    label: String,
    tone: CallTone,
    onClick: () -> Unit,
    modifier: Modifier,
) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        CallButton(icon, label, tone, onClick, Modifier.fillMaxWidth(), height = 44.dp)
        Text(
            name,
            Modifier.padding(top = 4.dp),
            style = PapoTheme.look.type.caption,
            color = PapoTheme.colors.textSecondary,
            maxLines = 1,
        )
    }
}
