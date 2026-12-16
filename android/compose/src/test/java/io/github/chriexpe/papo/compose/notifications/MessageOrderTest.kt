package io.github.chriexpe.papo.compose.notifications

import com.papo.sdk.generated.FfiChronologicalPoint
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MessageOrderTest {
    private fun at(us: Long, id: String) = FfiChronologicalPoint(us, id)

    @Test
    fun a_card_s_message_is_read_once_the_read_point_reaches_it() {
        val newest = at(2_000, "70000000-0000-4000-8000-000000000002")
        assertTrue(at(1_999, "70000000-0000-4000-8000-0000000000ff").isBefore(newest))
        assertFalse(newest.isBefore(newest))
        assertFalse(at(2_001, "70000000-0000-4000-8000-000000000001").isBefore(newest))
    }

    @Test
    fun at_the_same_time_the_id_decides() {
        assertTrue(
            at(5, "70000000-0000-4000-8000-000000000001")
                .isBefore(at(5, "70000000-0000-4000-8000-00000000000a"))
        )
    }
}
