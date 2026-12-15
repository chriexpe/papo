package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Call
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.call.CallStatus
import io.github.chriexpe.papo.compose.call.spotlightNow
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.FeedbackPill
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** A cell in the room of avatars and the avatar in it (docs/design.md §17.12, tall stage). */
private val ROOM_CELL = 104.dp
private val ROOM_AVATAR = 64.dp

/** What the Call side's controls do; each acts on the call the screen shows. */
internal class CallStageActions(
    val onJoinMicrophone: () -> Unit = {},
    val onJoinCamera: () -> Unit = {},
    val onJoin: () -> Unit = {},
    val onMicrophone: () -> Unit = {},
    val onCamera: () -> Unit = {},
    val onSound: () -> Unit = {},
    val onLeave: () -> Unit = {},
    val onTryAgain: () -> Unit = {},
    val onPerson: (String) -> Unit = {},
    val onDismissNotice: () -> Unit = {},
    val onPeople: () -> Unit = {},
    val onFlipCamera: () -> Unit = {},
    val onShare: () -> Unit = {},
)

/**
 * The call screen's Call side (papo-compose-design §7.4, §7.6): a caption with the call's place,
 * who is there, then the control pill. Not joined, the controls are how you arrive (the microphone
 * and camera as [joinMicrophone] and [joinCamera] say) and Join; joined ([call] set), Mic, Camera,
 * Share screen, Sound and Leave. Without video, the people are a room of avatars (§17.12). [top] is
 * the header's height, which the content starts under.
 */
@Composable
internal fun CallStage(
    place: String,
    people: List<CallPerson>,
    call: CallImage?,
    mayJoin: Boolean,
    joinMicrophone: Boolean,
    joinCamera: Boolean,
    notice: String?,
    actions: CallStageActions,
    top: Dp,
    modifier: Modifier = Modifier,
) {
    val colors = PapoTheme.colors
    val type = PapoTheme.look.type
    Column(
        modifier
            .fillMaxSize()
            .padding(top = top)
            .navigationBarsPadding()
            .padding(horizontal = 12.dp)
            .padding(bottom = 12.dp)
            .semantics {
                contentDescription = ui(R.string.call_in_channel, place, people.size)
            },
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        CallStatusLine(place, call, actions.onTryAgain)
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
            val now = call?.let { spotlightNow(it) }
            when {
                people.isEmpty() -> Nobody()
                call != null &&
                    now != null &&
                    (now.spotlit != null || yourPictures(call).isNotEmpty()) ->
                    CallVideoLayout(call, now, actions.onPerson, actions.onPeople)
                else -> RoomOfAvatars(people, actions.onPerson)
            }
        }
        // A notice sits one gap above the controls (docs/design.md §17.6).
        if (notice != null)
            FeedbackPill(notice, actions.onDismissNotice, Modifier.padding(bottom = 8.dp))
        when {
            call != null ->
                CallControlPill {
                    MicrophoneButton(call.microphoneOn, actions.onMicrophone, Modifier.weight(1f))
                    CameraButton(call.cameraOn, actions.onCamera, Modifier.weight(1f))
                    // Beside the camera once it is on (Christian, 2026-12-13).
                    if (call.cameraOn) FlipCameraButton(actions.onFlipCamera, Modifier.weight(1f))
                    ShareButton(call.share != null, actions.onShare, Modifier.weight(1f))
                    SoundButton(call.soundOff, actions.onSound, Modifier.weight(1f))
                    LeaveButton(actions.onLeave, Modifier.weight(1f))
                }
            mayJoin ->
                CallControlPill {
                    MicrophoneButton(joinMicrophone, actions.onJoinMicrophone, Modifier.weight(1f))
                    CameraButton(joinCamera, actions.onJoinCamera, Modifier.weight(1f))
                    CallButton(
                        Icons.Outlined.Call,
                        ui(
                            R.string.call_join_spoken,
                            ui(
                                if (joinMicrophone) R.string.call_state_mic_on
                                else R.string.call_state_mic_off
                            ),
                            ui(
                                if (joinCamera) R.string.call_state_camera_on
                                else R.string.call_state_camera_off
                            ),
                        ),
                        CallTone.On,
                        actions.onJoin,
                        Modifier.weight(2f),
                        text = ui(R.string.call_join),
                    )
                }
            // Without Connect to voice, Join is left out, never greyed (docs/design.md §17.2).
            else ->
                Text(
                    ui(R.string.call_cant_join),
                    Modifier.padding(vertical = 20.dp),
                    style = type.body,
                    color = colors.textMuted,
                )
        }
    }
}

/**
 * The caption over the people: "{channel} · {server}" while all is well; how the call is going in
 * its place otherwise (§7.5), with Try again when it could not connect.
 */
@Composable
private fun CallStatusLine(place: String, call: CallImage?, onTryAgain: () -> Unit) {
    val colors = PapoTheme.colors
    val type = PapoTheme.look.type
    Row(
        Modifier.fillMaxWidth().height(36.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val (line, colour) =
            when (call?.status) {
                CallStatus.Connecting -> ui(R.string.call_connecting) to colors.textMuted
                CallStatus.Weak -> ui(R.string.call_weak) to colors.warning
                CallStatus.Reconnecting -> ui(R.string.call_reconnecting) to colors.warning
                CallStatus.Failed -> ui(R.string.call_failed) to colors.danger
                CallStatus.Connected,
                null -> place to colors.textMuted
            }
        if (call?.status == CallStatus.Connecting || call?.status == CallStatus.Reconnecting)
            CircularProgressIndicator(Modifier.size(14.dp), color = colour, strokeWidth = 2.dp)
        Text(
            line,
            style = type.small,
            color = colour,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        if (call?.status == CallStatus.Failed)
            TextButton(onClick = onTryAgain) {
                Text(ui(R.string.call_try_again), style = type.smallMedium, color = colors.link)
            }
    }
}

@Composable
private fun Nobody() {
    val type = PapoTheme.look.type
    Column(
        Modifier.widthIn(max = 320.dp).padding(horizontal = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(
            ui(R.string.call_nobody),
            style = type.title,
            color = PapoTheme.colors.textPrimary,
            textAlign = TextAlign.Center,
        )
        Text(
            ui(R.string.call_nobody_sub),
            style = type.body,
            color = PapoTheme.colors.textMuted,
            textAlign = TextAlign.Center,
        )
    }
}

/**
 * Everyone as an avatar with the name under it, in cells that fill the width (docs/design.md
 * §17.12: nobody shows video). A cell opens the person's sheet.
 */
@Composable
private fun RoomOfAvatars(people: List<CallPerson>, onPerson: (String) -> Unit) {
    // Rows centred, the last one too, scrolling when the room outgrows the screen.
    FlowRow(
        Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = 12.dp),
        horizontalArrangement = Arrangement.Center,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        people.forEach { person -> key(person.userId) { RoomCell(person, onPerson) } }
    }
}

@Composable
private fun RoomCell(person: CallPerson, onPerson: (String) -> Unit) {
    val spoken = spokenPerson(person)
    Column(
        Modifier.width(ROOM_CELL)
            .clip(RoundedCornerShape(PapoTheme.look.radiusCard))
            .clickable { onPerson(person.userId) }
            .semantics(mergeDescendants = true) { contentDescription = spoken }
            .padding(vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box {
            CallAvatar(person, ROOM_AVATAR)
            if (person.micOff) MicOffBadge(Modifier.align(Alignment.BottomEnd))
        }
        Spacer(Modifier.height(6.dp))
        Text(
            if (person.you) ui(R.string.call_you) else person.name,
            Modifier.widthIn(max = ROOM_CELL - 8.dp),
            style = PapoTheme.look.type.small,
            color = PapoTheme.colors.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
