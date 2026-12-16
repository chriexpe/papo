package io.github.chriexpe.papo.compose.composer

import com.papo.sdk.generated.FfiMessageTarget
import com.papo.sdk.generated.FfiOutgoingMessage
import org.junit.Assert.assertEquals
import org.junit.Test

/** A reply's @ choice survives a saved draft or a refused message coming back. */
class ComposerReplyTest {
    private fun payload(reply: String?, notifyReply: Boolean?) =
        FfiOutgoingMessage(
            "agreed",
            reply?.let { FfiMessageTarget.Remote(it) },
            emptyList(),
            emptyList(),
            null,
            emptyList(),
            notifyReply,
        )

    @Test
    fun aRestoredReplyKeepsTheSwitchItWasSavedWith() {
        val back = ComposerBody().withPayloadOf(payload("original", false))
        assertEquals("original", back.reply)
        assertEquals(false, back.notifyReply)
    }

    @Test
    fun aDraftFromBeforeTheChoiceLeavesItToTheAccount() {
        val back = ComposerBody().withPayloadOf(payload("original", null))
        assertEquals("original", back.reply)
        assertEquals(null, back.notifyReply)
    }
}
