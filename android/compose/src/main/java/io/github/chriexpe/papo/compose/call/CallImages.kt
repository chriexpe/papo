package io.github.chriexpe.papo.compose.call

import com.papo.sdk.generated.FfiActiveCallData
import com.papo.sdk.generated.FfiCallPhase
import com.papo.sdk.generated.FfiCallWarning
import com.papo.sdk.generated.FfiConnectionQuality
import com.papo.sdk.generated.FfiInputMode
import com.papo.sdk.generated.FfiLocalAudio
import com.papo.sdk.generated.FfiMediaTransportState
import com.papo.sdk.generated.FfiMicTransmission
import com.papo.sdk.generated.FfiSpeakingState
import com.papo.sdk.generated.FfiTalkerView
import io.github.chriexpe.papo.compose.session.input

/** The pill's talkers: at most this many (docs/design.md §17.3). */
private const val MAX_TALKERS = 3

/**
 * The call screens' image of one attempt: [data] as the SDK published it, with [heard] (the SDK's
 * talking holds and recent talkers) deciding the rings and the row's talkers.
 */
internal fun callImage(
    target: CallControlTarget,
    data: FfiActiveCallData,
    heard: FfiTalkerView,
): CallImage {
    val ringed = heard.ringed.toSet()
    val people = data.participants.map { callPerson(it, ringed, data.account.userId) }
    val byId = people.associateBy(CallPerson::userId)
    // Talking first, then those who spoke lately; never you.
    val talkers =
        (heard.ringed + heard.recent)
            .distinct()
            .mapNotNull { byId[it] }
            .filterNot(CallPerson::you)
            .take(MAX_TALKERS)
    return CallImage(
        target = target,
        channelId = data.channelId,
        status = callStatus(data),
        microphoneOn = data.settings.audio is FfiLocalAudio.Live,
        soundOff = data.settings.audio is FfiLocalAudio.SoundOff,
        cameraOn = data.settings.cameraOn,
        people = people,
        talkers = talkers,
        videos = data.participants.flatMap(::videosOf),
        paused = data.participants.flatMap(::pausedVideosOf).toSet(),
        notices = data.warnings.mapNotNull(::noticeOf).toSet(),
        cameraFacing = data.settings.cameraFacing,
        share = data.screenShare,
        pushToTalk = data.settings.input.mode == FfiInputMode.PUSH_TO_TALK,
        sending = data.microphoneTransmission == FfiMicTransmission.SENDING,
    )
}

private fun noticeOf(warning: FfiCallWarning): CallNotice? =
    when (warning) {
        FfiCallWarning.MicrophoneUnavailable -> CallNotice.NoMicrophone
        FfiCallWarning.CameraBusy -> CallNotice.CameraBusy
        FfiCallWarning.CameraUnavailable -> CallNotice.CameraFailed
        FfiCallWarning.ScreenShareFailed -> CallNotice.ShareFailed
        else -> null
    }

/** §7.5's states, from the attempt's phase, its media transport and the server's quality. */
internal fun callStatus(data: FfiActiveCallData): CallStatus =
    when (data.phase) {
        FfiCallPhase.Connected ->
            when {
                data.transport == FfiMediaTransportState.FAILED -> CallStatus.Failed
                data.transport == FfiMediaTransportState.DISCONNECTED -> CallStatus.Reconnecting
                data.connectionQuality == FfiConnectionQuality.WEAK -> CallStatus.Weak
                else -> CallStatus.Connected
            }
        is FfiCallPhase.Ended -> CallStatus.Failed
        else -> CallStatus.Connecting
    }

/** The notification's and the service's view of one attempt (see [CallLease]). */
internal fun callLease(target: CallControlTarget, data: FfiActiveCallData): CallLease {
    val speaking = data.participants.firstOrNull { it.speaking == FfiSpeakingState.SELECTED }
    return CallLease(
        target = target,
        channelId = data.channelId,
        connected = data.phase is FfiCallPhase.Connected,
        microphoneOn = data.settings.audio is FfiLocalAudio.Live,
        cameraOn = data.settings.cameraOn,
        people = data.participants.size,
        speaking = speaking?.let { it.nickname ?: it.username },
    )
}
