package io.github.chriexpe.papo.compose.ui.call

import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiVideoKind
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallControlTarget
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallStatus
import io.github.chriexpe.papo.compose.call.CallVideo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CallTilesTest {
    private val camera = CallVideo("ana", FfiVideoKind.CAMERA)
    private val screen = CallVideo("ana", FfiVideoKind.SCREEN)

    private fun call(status: CallStatus) =
        CallImage(
            target =
                CallControlTarget(FfiAccountId("0123456789abcdef0123456789abcdef", "user-a"), 7uL),
            channelId = "hangout",
            status = status,
            microphoneOn = true,
            soundOff = false,
            cameraOn = false,
            people = emptyList(),
            talkers = emptyList(),
            videos = listOf(camera, screen),
            paused = setOf(camera),
        )

    @Test
    fun a_paused_picture_says_why_and_the_others_say_nothing() {
        assertEquals(R.string.call_share_paused, pausedWords(call(CallStatus.Weak), camera))
        assertNull(pausedWords(call(CallStatus.Weak), screen))
        assertNull("an avatar", pausedWords(call(CallStatus.Weak), null))
    }

    @Test
    fun a_reconnecting_call_is_said_before_a_pause() {
        assertEquals(R.string.call_reconnecting, pausedWords(call(CallStatus.Reconnecting), camera))
    }
}
