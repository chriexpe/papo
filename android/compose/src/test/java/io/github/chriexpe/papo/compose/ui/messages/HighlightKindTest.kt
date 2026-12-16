package io.github.chriexpe.papo.compose.ui.messages

import com.papo.sdk.generated.FfiMessageAttention
import org.junit.Assert.assertEquals
import org.junit.Test

/** docs/design.md §4: one background per row, the strongest reason winning. */
class HighlightKindTest {
    private fun attention(
        mentionsYou: Boolean = false,
        mentionsEveryone: Boolean = false,
        repliesToYou: Boolean = false,
        replyPingsYou: Boolean = false,
    ) = FfiMessageAttention(mentionsYou, mentionsEveryone, repliesToYou, replyPingsYou)

    @Test
    fun aReplyThatPingsYouIsAMentionAndAQuietOneKeepsTheReplyColour() {
        assertEquals("direct", highlightKind(attention(repliesToYou = true, replyPingsYou = true)))
        assertEquals("reply", highlightKind(attention(repliesToYou = true)))
    }

    @Test
    fun aMentionWinsOverAQuietReply() {
        assertEquals("role", highlightKind(attention(mentionsEveryone = true, repliesToYou = true)))
        assertEquals("direct", highlightKind(attention(mentionsYou = true, repliesToYou = true)))
        assertEquals("", highlightKind(attention()))
    }
}
