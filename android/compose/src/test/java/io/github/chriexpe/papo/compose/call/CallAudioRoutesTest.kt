package io.github.chriexpe.papo.compose.call

import io.github.chriexpe.papo.compose.call.CallAudioOutput.Bluetooth
import io.github.chriexpe.papo.compose.call.CallAudioOutput.Earpiece
import io.github.chriexpe.papo.compose.call.CallAudioOutput.Speaker
import io.github.chriexpe.papo.compose.call.CallAudioOutput.Wired
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CallAudioRoutesTest {
    @Test
    fun a_call_starts_on_a_headset_else_the_speaker_never_the_earpiece() {
        assertEquals(Bluetooth, startingOutput(listOf(Earpiece, Speaker, Wired, Bluetooth)))
        assertEquals(Wired, startingOutput(listOf(Earpiece, Speaker, Wired)))
        assertEquals(Speaker, startingOutput(listOf(Earpiece, Speaker)))
        assertEquals(Earpiece, startingOutput(listOf(Earpiece)))
        assertNull(startingOutput(emptyList()))
    }

    @Test
    fun a_headset_put_on_during_the_call_takes_the_sound() {
        assertEquals(Wired, outputAfterChange(Speaker, listOf(Wired), listOf(Speaker, Wired)))
        assertEquals(
            Bluetooth,
            outputAfterChange(Earpiece, listOf(Bluetooth), listOf(Earpiece, Bluetooth)),
        )
    }

    @Test
    fun losing_the_current_output_falls_back_and_an_unrelated_change_keeps_it() {
        assertEquals(Speaker, outputAfterChange(Bluetooth, emptyList(), listOf(Earpiece, Speaker)))
        assertNull(outputAfterChange(Earpiece, emptyList(), listOf(Earpiece, Speaker)))
        assertNull(outputAfterChange(Wired, listOf(Wired), listOf(Speaker, Wired)))
    }
}
