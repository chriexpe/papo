// A message's text as Activity shows it (papo-compose-design §9): the SDK's parse of the inbox's
// stored content, flattened into one run of text, a mention as a name chip rather than its raw
// token, spoilers kept hidden. Owns the flattening; the row lays it out in two lines at most.

package io.github.chriexpe.papo.compose.ui.navigation

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import com.papo.sdk.generated.FfiBlock
import com.papo.sdk.generated.FfiInline
import com.papo.sdk.generated.FfiMentionTarget
import com.papo.sdk.generated.parseMessageContent
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.background

/** How a preview draws a mention and a hidden spoiler. */
internal data class PreviewInk(val mention: Color, val mentionChip: Color, val concealed: Color)

/** [source] parsed by the SDK, once per message: [previewText] lays it out. */
internal fun previewBlocks(source: String): List<FfiBlock> = parseMessageContent(source).blocks()

/**
 * [blocks] as one run of text: blocks joined by spaces, a user mention as "@name" ([nameOf], or
 * "Someone" when unknown) on [ink]'s chip, custom emoji by their `:name:`, spoilers concealed.
 * Cheap: names are read each time, so a member list that arrives later names the mention.
 */
internal fun previewText(
    blocks: List<FfiBlock>,
    nameOf: (String) -> String?,
    ink: PreviewInk,
): AnnotatedString = buildAnnotatedString {
    fun inlines(parts: List<FfiInline>, hidden: Boolean) {
        val hiding =
            if (hidden) SpanStyle(color = Color.Transparent, background = ink.concealed)
            else SpanStyle()
        for (part in parts) when (part) {
            is FfiInline.Text -> withStyle(hiding) { append(part.text) }
            is FfiInline.LinkLine -> withStyle(hiding) { append(part.text) }
            is FfiInline.Code -> withStyle(hiding) { append(part.text) }
            FfiInline.LineBreak -> append(' ')
            is FfiInline.CustomEmoji -> withStyle(hiding) { append(part.raw) }
            is FfiInline.Spoiler -> inlines(part.children, hidden = true)
            is FfiInline.Mention -> {
                val text =
                    when (val target = part.target) {
                        is FfiMentionTarget.User ->
                            "@" + (nameOf(target.userId) ?: ui(R.string.someone))
                        FfiMentionTarget.Everyone -> part.raw
                    }
                val chip =
                    SpanStyle(
                        color = ink.mention,
                        background = ink.mentionChip,
                        fontWeight = FontWeight.Medium,
                    )
                withStyle(if (hidden) hiding else chip) { append(text) }
            }
        }
    }
    // Blocks after the first are set apart by one space.
    var started = false
    fun walk(list: List<FfiBlock>) {
        for (block in list) {
            if (started) append(' ')
            started = true
            when (block) {
                is FfiBlock.Paragraph -> inlines(block.inlines, hidden = false)
                is FfiBlock.Heading -> inlines(block.inlines, hidden = false)
                is FfiBlock.Quote -> walk(block.blocks)
                is FfiBlock.ListBlock -> block.items.forEach { walk(it.blocks) }
                is FfiBlock.Code -> append(block.text.replace('\n', ' '))
                else -> {}
            }
        }
    }
    walk(blocks)
}
