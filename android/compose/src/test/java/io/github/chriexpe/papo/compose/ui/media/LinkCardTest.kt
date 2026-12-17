package io.github.chriexpe.papo.compose.ui.media

import io.github.chriexpe.papo.compose.ui.common.MediaFrameState
import org.junit.Assert.assertEquals
import org.junit.Test

class LinkCardTest {
    @Test
    fun fixed_card_geometry_survives_poster_and_player_decode() {
        val frame = MediaFrameState(1.91f)
        frame.reportImageRatio(1f)
        frame.reportVideoRatio(16f / 9f)
        assertEquals(1.91f, frame.ratio)
    }

    @Test
    fun provider_clock_keeps_minutes_and_seconds_padded() {
        assertEquals("0:08", clockLabel(8u))
        assertEquals("1:02:03", clockLabel(3723u))
    }
}
