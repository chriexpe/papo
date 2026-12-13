package io.github.chriexpe.papo.compose

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Cameraswitch
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.OpenInFull
import androidx.compose.material.icons.outlined.Videocam
import androidx.compose.material.icons.outlined.VideocamOff
import androidx.compose.material.icons.outlined.VolumeOff
import androidx.compose.material.icons.outlined.VolumeUp
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCallEndReason
import com.papo.sdk.generated.FfiSession

/** The row's height, its talkers' avatars and its buttons (papo-compose-design §7.1). */
private val ROW = 52.dp
private val TALKER = 26.dp
private val MIC_WIDTH = 44.dp
private val LEAVE_WIDTH = 52.dp
private val BUTTON_HEIGHT = 40.dp

/**
 * Where the call's presses lead: the call's own screen, the account a rejoin goes through, and a
 * direct conversation with someone in the call. The app provides it; without it they are left out.
 */
internal class CallNavigation(
    val openCall: (serverId: String, userId: String, channelId: String) -> Unit,
    val session: (serverId: String, userId: String) -> FfiSession?,
    /** A direct conversation with `person`, as the account (server, user) sees them. */
    val message: (serverId: String, userId: String, person: String) -> Unit,
)

internal val LocalCallNavigation = compositionLocalOf<CallNavigation?> { null }

/**
 * The call's row, as the second row of whichever header pill is on screen (papo-compose-design
 * §2.1, §5, §7.1): the running call, how the last one ended ("You left {channel}" with Rejoin, or
 * "Couldn't connect" with Try again), or nothing. A tap on its body grows the call's actions out of
 * the pill.
 */
@Composable
internal fun CallRowSlot() {
    val calls = appCalls() ?: return
    val devices = LocalCallDevices.current
    val navigation = LocalCallNavigation.current
    val image by calls.image.collectAsState()
    val place by calls.place.collectAsState()
    val end by calls.end.collectAsState()
    var expanded by rememberSaveable { mutableStateOf(false) }
    val call = image
    val rejoin = { ended: CallEnd ->
        val session = navigation?.session?.invoke(ended.target.serverId, ended.target.userId)
        if (session != null)
            devices?.join(session, ended.channelId, microphone = true, camera = false)
    }
    // In a conversation, reading older messages or typing tucks the row into the title row's
    // capsule (§7.2).
    val tuck = LocalCallTuck.current
    val choice = LocalCallVideoChoice.current
    // In a conversation a video card takes the row into its foot (§7.3).
    val spotlit = call?.let { spotlightNow(it).spotlit }
    val carded = tuck != null && call != null && choice?.card(call, spotlit) != null
    val tucked = tuck?.tucked == true || carded
    if (tucked) expanded = false
    if (call != null) {
        AnimatedVisibility(
            !tucked,
            enter = expandVertically(PapoTheme.motion.grow()) + fadeIn(PapoTheme.motion.fade()),
            exit = shrinkVertically(PapoTheme.motion.exit()) + fadeOut(PapoTheme.motion.exit()),
        ) {
            Column {
                CallRow(
                    call,
                    channelName = place.channel.orEmpty(),
                    serverName = place.server.orEmpty(),
                    expanded = expanded,
                    onBody = { expanded = !expanded },
                    onMicrophone = { devices?.microphone(call) },
                    onLeave = {
                        expanded = false
                        devices?.leave(call)
                    },
                )
                AnimatedVisibility(
                    expanded,
                    enter =
                        expandVertically(PapoTheme.motion.grow()) + fadeIn(PapoTheme.motion.fade()),
                    exit =
                        shrinkVertically(PapoTheme.motion.exit()) +
                            fadeOut(PapoTheme.motion.exit()),
                ) {
                    CallActionTiles(
                        call,
                        onCamera = { devices?.camera(call) },
                        onSound = { devices?.sound(call) },
                        onFlipCamera = { devices?.flipCamera(call) },
                        onShowVideo =
                            choice
                                ?.takeIf { tuck != null && it.canShow(call, spotlit) }
                                ?.let { { it.show(call) } },
                        onOpenCall =
                            navigation?.let { nav ->
                                {
                                    expanded = false
                                    nav.openCall(
                                        call.target.serverId,
                                        call.target.userId,
                                        call.channelId,
                                    )
                                }
                            },
                    )
                }
            }
        }
        return
    }
    expanded = false
    val ended = end ?: return
    when (ended.reason) {
        FfiCallEndReason.LocalLeave ->
            CallEndRow(
                ui(R.string.call_left, ended.channelName ?: ui(R.string.voice_channel)),
                PapoTheme.colors.textSecondary,
                action = ui(R.string.call_rejoin),
                onAction = { rejoin(ended) },
                onDismiss = null,
            )
        // A switch is the next call; the host ending it and a reason this app cannot read say
        // nothing.
        FfiCallEndReason.Switched,
        FfiCallEndReason.HostTerminated,
        FfiCallEndReason.Unrecognized -> Unit
        else ->
            CallEndRow(
                ui(R.string.call_failed),
                PapoTheme.colors.danger,
                action = ui(R.string.call_try_again),
                onAction = { rejoin(ended) },
                onDismiss = calls::forgetEnd,
            )
    }
}

/**
 * The running call's row (papo-compose-design §7.1): who is talking, the call's name and one line,
 * then Mic and Leave at the right end, the same place on every screen. A problem replaces the line
 * (§7.5).
 */
@Composable
internal fun CallRow(
    call: CallImage,
    channelName: String,
    serverName: String,
    expanded: Boolean,
    onBody: () -> Unit,
    onMicrophone: () -> Unit,
    onLeave: () -> Unit,
) {
    val colors = PapoTheme.colors
    val type = PapoTheme.look.type
    val talker = call.talkers.firstOrNull()
    val line =
        when (call.status) {
            CallStatus.Connecting -> ui(R.string.call_connecting)
            CallStatus.Weak -> ui(R.string.call_weak)
            CallStatus.Reconnecting -> ui(R.string.call_reconnecting)
            CallStatus.Failed -> ui(R.string.call_failed)
            CallStatus.Connected ->
                when {
                    talker != null -> ui(R.string.call_talking, talker.name, call.people.size)
                    call.people.size <= 1 -> ui(R.string.call_you_here)
                    else -> ui(R.string.call_here, call.people.size)
                }
        }
    val lineColour =
        when (call.status) {
            CallStatus.Connected,
            CallStatus.Connecting -> colors.textMuted
            CallStatus.Weak,
            CallStatus.Reconnecting -> colors.warning
            CallStatus.Failed -> colors.danger
        }
    val spoken = ui(R.string.call_group, channelName, serverName)
    Column(Modifier.semantics { contentDescription = spoken }) {
        HorizontalDivider(thickness = 0.7.dp, color = colors.lineSubtle)
        Row(
            Modifier.fillMaxWidth().heightIn(min = ROW).padding(horizontal = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                Modifier.weight(1f)
                    .heightIn(min = 44.dp)
                    .clip(PapoTheme.look.insidePill(4.dp))
                    .clickable(
                        role = Role.Button,
                        onClickLabel = ui(R.string.call_details),
                        onClick = onBody,
                    )
                    .padding(horizontal = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                if (call.talkers.isNotEmpty())
                    // Neighbours share one ring line, so the faces stay clear (Christian).
                    Row(horizontalArrangement = Arrangement.spacedBy(-CALL_RING)) {
                        call.talkers.forEach { person -> CallAvatar(person, TALKER) }
                    }
                Column(Modifier.weight(1f)) {
                    Text(
                        channelName,
                        style = type.bodyStrong,
                        color = colors.textPrimary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (
                            call.status == CallStatus.Connecting ||
                                call.status == CallStatus.Reconnecting
                        ) {
                            CircularProgressIndicator(
                                Modifier.size(10.dp),
                                color = lineColour,
                                strokeWidth = 1.5.dp,
                            )
                            Spacer(Modifier.width(6.dp))
                        }
                        Text(
                            line,
                            style = type.caption,
                            color = lineColour,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
            MicrophoneButton(
                call.microphoneOn,
                onMicrophone,
                // The outer size wins over the button's own 48 (§7.1: 44 × 40).
                Modifier.width(MIC_WIDTH).height(BUTTON_HEIGHT),
            )
            LeaveButton(
                onLeave,
                Modifier.width(LEAVE_WIDTH).height(BUTTON_HEIGHT),
            )
        }
    }
}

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

/**
 * How the last call ended, in the row's place (docs/design.md §17.3): [text] in [colour], then
 * [action] (Rejoin, Try again), and ✕ when [onDismiss] is given.
 */
@Composable
internal fun CallEndRow(
    text: String,
    colour: androidx.compose.ui.graphics.Color,
    action: String,
    onAction: () -> Unit,
    onDismiss: (() -> Unit)?,
) {
    val type = PapoTheme.look.type
    Column {
        HorizontalDivider(thickness = 0.7.dp, color = PapoTheme.colors.lineSubtle)
        Row(
            Modifier.fillMaxWidth().heightIn(min = ROW).padding(start = 16.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text,
                Modifier.weight(1f),
                style = type.body,
                color = colour,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            TextButton(onClick = onAction) {
                Text(action, style = type.bodyMedium, color = PapoTheme.colors.link)
            }
            if (onDismiss != null)
                IconButton(onClick = onDismiss) {
                    Icon(Icons.Outlined.Close, ui(R.string.call_dismiss), Modifier.size(20.dp))
                }
        }
    }
}
