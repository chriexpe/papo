package io.github.chriexpe.papo.compose.ui.settings

import com.papo.sdk.generated.FfiMicrophoneLevel
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Test

class MicrophoneLevelsTest {
    private fun follow(vararg readings: FfiMicrophoneLevel?): List<Int?> {
        val queue = ArrayDeque(readings.toList())
        val shown = mutableListOf<Int?>()
        runBlocking { followLevels({ queue.removeFirstOrNull() }) { shown += it } }
        return shown
    }

    @Test
    fun aReadingWithNothingMeasuredYetKeepsTheMeterFollowing() {
        val shown =
            follow(
                FfiMicrophoneLevel(null),
                FfiMicrophoneLevel(-30),
                FfiMicrophoneLevel(-12),
            )
        assertEquals(listOf(null, -30, -12), shown)
    }

    @Test
    fun theMeterStopsFollowingWhenTheTestStops() {
        val shown = follow(FfiMicrophoneLevel(-20), null, FfiMicrophoneLevel(-5))
        assertEquals(listOf(-20), shown)
    }
}
