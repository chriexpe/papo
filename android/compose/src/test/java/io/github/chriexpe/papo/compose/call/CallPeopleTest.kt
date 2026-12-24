package io.github.chriexpe.papo.compose.call

import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiCallParticipantItem
import com.papo.sdk.generated.FfiParticipantVideoBinding
import com.papo.sdk.generated.FfiPlaybackSettings
import com.papo.sdk.generated.FfiSpeakingState
import com.papo.sdk.generated.FfiVideoKind
import org.junit.Assert.assertEquals
import org.junit.Test

class CallPeopleTest {
    private fun ana(vararg tracks: FfiParticipantVideoBinding) =
        FfiCallParticipantItem(
            account = FfiAccountId("0123456789abcdef0123456789abcdef", "user-a"),
            attempt = 7uL,
            userId = "ana",
            username = "ana",
            nickname = null,
            avatarFormat = null,
            device = null,
            speaking = FfiSpeakingState.UNKNOWN,
            microphonePlayback = FfiPlaybackSettings(100u, false),
            screenPlayback = FfiPlaybackSettings(100u, false),
            videoTracks = tracks.toList(),
        )

    private fun track(kind: FfiVideoKind, paused: Boolean) =
        FfiParticipantVideoBinding("papo-video-0", kind, null, paused)

    @Test
    fun only_the_pictures_the_server_paused_are_paused() {
        val item = ana(track(FfiVideoKind.CAMERA, false), track(FfiVideoKind.SCREEN, true))
        assertEquals(listOf(CallVideo("ana", FfiVideoKind.SCREEN)), pausedVideosOf(item))
        assertEquals(
            "a paused picture is still one the call can show",
            listOf(CallVideo("ana", FfiVideoKind.CAMERA), CallVideo("ana", FfiVideoKind.SCREEN)),
            videosOf(item),
        )
    }
}
