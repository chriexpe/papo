package io.github.chriexpe.papo.compose.call

import com.papo.sdk.generated.FfiAccountId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CallControlTargetTest {
    private val account = FfiAccountId("0123456789abcdef0123456789abcdef", "user-a")

    @Test
    fun an_action_controls_only_the_attempt_it_was_made_for() {
        val target = CallControlTarget(account, 7uL)
        assertTrue(target.isFor(account, 7uL))
        assertFalse("a newer attempt", target.isFor(account, 8uL))
        assertFalse(
            "same user on another server",
            target.isFor(account.copy(serverId = "f".repeat(32)), 7uL),
        )
        assertFalse(
            "another account on the server",
            target.isFor(account.copy(userId = "user-b"), 7uL),
        )
    }

    @Test
    fun the_path_names_the_target_and_reads_back() {
        val target = CallControlTarget(account, ULong.MAX_VALUE)
        val segments = target.segments(CallControl.Leave)
        assertEquals(target, CallControlTarget.fromSegments(segments))
    }

    @Test
    fun a_foreign_or_damaged_path_names_no_target() {
        assertNull(CallControlTarget.fromSegments(listOf("s", "u", "1")))
        assertNull(CallControlTarget.fromSegments(listOf("s", "u", "-1", "Leave")))
        assertNull(CallControlTarget.fromSegments(listOf("s", "u", "1", "Dance")))
    }

    @Test
    fun actions_are_read_only_from_their_own_names() {
        assertEquals(CallControl.ToggleMute, CallControl.of("papo.call.MUTE"))
        assertNull(CallControl.of("papo.call.START"))
        assertNull(CallControl.of(null))
    }
}
