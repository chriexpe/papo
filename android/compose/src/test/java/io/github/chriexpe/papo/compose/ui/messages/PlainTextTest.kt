// Copy text's plain text: blocks on their own lines with no blank lines between, ordered lists
// numbered, mentions named.

package io.github.chriexpe.papo.compose.ui.messages

import com.papo.sdk.generated.FfiBlock
import com.papo.sdk.generated.FfiInline
import com.papo.sdk.generated.FfiListItem
import com.papo.sdk.generated.FfiMentionTarget
import com.papo.sdk.generated.FfiTextStyle
import org.junit.Assert.assertEquals
import org.junit.Test

class PlainTextTest {
    private fun text(value: String) = FfiInline.Text(value, FfiTextStyle(false, false, false), null)

    private fun paragraph(value: String) = FfiBlock.Paragraph(listOf(text(value)))

    @Test
    fun aListAfterAParagraphAddsNoBlankLine() {
        val blocks =
            listOf(
                paragraph("Intro"),
                FfiBlock.ListBlock(
                    null,
                    listOf(
                        FfiListItem(null, listOf(paragraph("a"))),
                        FfiListItem(null, listOf(paragraph("b"))),
                    ),
                ),
            )
        assertEquals("Intro\na\nb", plainText(blocks) { null })
    }

    @Test
    fun anOrderedListKeepsItsNumbers() {
        val blocks =
            listOf(
                FfiBlock.ListBlock(
                    3uL,
                    listOf(
                        FfiListItem(null, listOf(paragraph("a"))),
                        FfiListItem(null, listOf(paragraph("b"))),
                    ),
                )
            )
        assertEquals("3. a\n4. b", plainText(blocks) { null })
    }

    @Test
    fun aQuoteAddsNoBlankLineAndAMentionIsNamed() {
        val blocks =
            listOf(
                paragraph("Before"),
                FfiBlock.Quote(
                    listOf(
                        FfiBlock.Paragraph(
                            listOf(
                                FfiInline.Mention(
                                    FfiMentionTarget.User("u1"),
                                    "<@u1>",
                                    FfiTextStyle(false, false, false),
                                ),
                                text(" said so"),
                            )
                        )
                    )
                ),
            )
        assertEquals("Before\n@lia said so", plainText(blocks) { if (it == "u1") "lia" else null })
    }
}
