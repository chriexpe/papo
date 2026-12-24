package io.github.chriexpe.papo.compose.call

import com.papo.sdk.generated.FfiCallParticipantItem
import com.papo.sdk.generated.FfiCameraFacing
import com.papo.sdk.generated.FfiParticipantVideoBinding
import com.papo.sdk.generated.FfiRoomParticipantItem
import com.papo.sdk.generated.FfiScreenTransmission
import com.papo.sdk.generated.FfiVideoKind
import com.papo.sdk.generated.FfiVoiceDeviceState
import com.papo.sdk.generated.displayName
import io.github.chriexpe.papo.compose.ui.conversation.name

/**
 * One person in a call or in a voice room, as the call's surfaces draw them: the channel list's
 * rows, the call row's talkers, the call screen's tiles. Plain values, so every state can be drawn
 * without a call; the SDK's images become these in [roomPerson] and [callPerson].
 */
internal data class CallPerson(
    val userId: String,
    val name: String,
    /** Ringed in `call.speaking`: talking now, or within the SDK's short hold after. */
    val talking: Boolean,
    /** The server's microphone mark; false while unknown (cold presence says nothing). */
    val micOff: Boolean,
    val cameraOn: Boolean,
    val sharing: Boolean,
    /** The signed-in account itself. */
    val you: Boolean,
    /** Their voice as you hear it; known only inside a call you are in. */
    val volume: Volume = Volume(),
)

/** How far the call has got, as the row's line and the call screen say it (§7.5). */
internal enum class CallStatus {
    Connecting,
    Connected,
    Weak,
    Reconnecting,
    Failed,
}

/**
 * The call the client is in, as the screens draw it: which attempt and channel, how it is going,
 * how you are in it and who is there. [people] keep the SDK's order; [talkers] are the pill's
 * talkers (§17.3: talking first, then those who spoke lately, three at most, never you).
 */
internal data class CallImage(
    /** The attempt this image is of; controls made from it act on that attempt only. */
    val target: CallControlTarget,
    val channelId: String,
    val status: CallStatus,
    val microphoneOn: Boolean,
    val soundOff: Boolean,
    val cameraOn: Boolean,
    val people: List<CallPerson>,
    val talkers: List<CallPerson>,
    /** Pictures the call can show: each person's camera and share the engine receives. */
    val videos: List<CallVideo> = emptyList(),
    /** Of [videos], those the server stopped sending for your connection's sake; they resume. */
    val paused: Set<CallVideo>,
    /** What went wrong with your devices, as notices say it (docs/design.md §17.6). */
    val notices: Set<CallNotice> = emptySet(),
    /** Which of the phone's cameras sends; the front one unless you switched. */
    val cameraFacing: FfiCameraFacing = FfiCameraFacing.FRONT,
    /** Your screen share and how it is sent; null while you share none. */
    val share: FfiScreenTransmission? = null,
    /** Push to talk: the microphone is sent only while Hold to talk is held. */
    val pushToTalk: Boolean = false,
    /** The microphone is being sent now (push to talk held, or its release delay). */
    val sending: Boolean = false,
)

/** A device problem a notice tells about (docs/design.md §17.6). */
internal enum class CallNotice {
    NoMicrophone,
    CameraBusy,
    CameraFailed,
    ShareFailed,
}

/** One picture the call carries: whose, and which kind. */
internal data class CallVideo(val userId: String, val kind: FfiVideoKind)

internal fun roomPerson(item: FfiRoomParticipantItem, ringed: Set<String>, you: String) =
    person(item.userId, item.nickname, item.username, item.device, ringed, you)

internal fun callPerson(item: FfiCallParticipantItem, ringed: Set<String>, you: String) =
    person(item.userId, item.nickname, item.username, item.device, ringed, you)
        .copy(
            volume =
                Volume(item.microphonePlayback.gainPercent.toInt(), item.microphonePlayback.muted)
        )

/**
 * The pictures [item] publishes that a surface may ask for: the server's camera and share flags,
 * and any track the call already carries (tracks come only once a picture is asked for).
 */
internal fun videosOf(item: FfiCallParticipantItem): List<CallVideo> {
    val flagged = buildList {
        if (item.device?.cameraOn == true) add(FfiVideoKind.CAMERA)
        if (item.device?.screenSharing == true) add(FfiVideoKind.SCREEN)
    }
    return (flagged + item.videoTracks.map(FfiParticipantVideoBinding::kind)).distinct().map {
        CallVideo(item.userId, it)
    }
}

/** The pictures of [item] the server paused because they don't fit your connection. */
internal fun pausedVideosOf(item: FfiCallParticipantItem): List<CallVideo> =
    item.videoTracks.filter { it.paused }.map { CallVideo(item.userId, it.kind) }

private fun person(
    userId: String,
    nickname: String?,
    username: String?,
    device: FfiVoiceDeviceState?,
    ringed: Set<String>,
    you: String,
): CallPerson {
    val muted = device?.muted == true
    return CallPerson(
        userId = userId,
        name = displayName(nickname, username).orEmpty(),
        // Never a ring on a muted person (docs/design.md §17.2).
        talking = !muted && userId in ringed,
        micOff = muted,
        cameraOn = device?.cameraOn == true,
        sharing = device?.screenSharing == true,
        you = userId == you,
    )
}
