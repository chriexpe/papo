// A paragraph holding a link drawn on one line (papo-link-cards-design §2.1, One line): the SDK
// marks a link that has a card and stands alone on its line as `FfiInline.LinkLine`; that line is
// drawn by itself, cut at its end with an ellipsis, and the paragraph's other lines around it as
// they are. Which links are marked is the SDK's (`FfiContent.cardLinkBlocks`).

package io.github.chriexpe.papo.compose.ui.messages

import androidx.compose.foundation.layout.Column
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import com.papo.sdk.generated.FfiInline

/** One line of a paragraph: its inlines, or a link that takes the line alone. */
private sealed interface ParagraphLine {
    data class Words(val inlines: List<FfiInline>) : ParagraphLine

    data class Link(val link: FfiInline.LinkLine) : ParagraphLine
}

/**
 * [inlines] split at each [FfiInline.LinkLine]: the line breaks around one are its line's edges,
 * not text, so they go with it.
 */
private fun paragraphLines(inlines: List<FfiInline>): List<ParagraphLine> = buildList {
    val pending = mutableListOf<FfiInline>()
    var afterLink = false
    for (inline in inlines) {
        when {
            inline is FfiInline.LinkLine -> {
                if (pending.lastOrNull() == FfiInline.LineBreak) pending.removeAt(pending.lastIndex)
                if (pending.isNotEmpty()) add(ParagraphLine.Words(pending.toList()))
                pending.clear()
                add(ParagraphLine.Link(inline))
                afterLink = true
            }
            inline == FfiInline.LineBreak && afterLink && pending.isEmpty() -> afterLink = false
            else -> {
                afterLink = false
                pending.add(inline)
            }
        }
    }
    if (pending.isNotEmpty()) add(ParagraphLine.Words(pending.toList()))
}

/**
 * A paragraph with links on their own lines, one under the other with no gap: [words] draws the
 * other lines (the first with [prefix], when the paragraph leads with words), each link is one line
 * in [style], cut at its end.
 */
@Composable
internal fun LinkLines(
    inlines: List<FfiInline>,
    style: TextStyle,
    prefix: MessageTextPrefix?,
    words: @Composable (List<FfiInline>, MessageTextPrefix?) -> Unit,
) {
    val lines = paragraphLines(inlines)
    val color = MaterialTheme.colorScheme.primary
    Column {
        // A prefix (the compact layout's author) leads the paragraph even when a link does.
        if (prefix != null && lines.firstOrNull() is ParagraphLine.Link) MarkdownPrefix(prefix)
        lines.forEachIndexed { index, line ->
            when (line) {
                is ParagraphLine.Words -> words(line.inlines, prefix.takeIf { index == 0 })
                is ParagraphLine.Link -> {
                    val part = line.link
                    val href = markdownHref("", part.link)
                    val text = buildAnnotatedString {
                        withStyle(
                            SpanStyle(
                                fontWeight = if (part.style.bold) FontWeight.Bold else null,
                                fontStyle = if (part.style.italic) FontStyle.Italic else null,
                                textDecoration =
                                    if (part.style.strikethrough) TextDecoration.LineThrough
                                    else null,
                            )
                        ) {
                            if (href != null)
                                withLink(
                                    LinkAnnotation.Url(
                                        href,
                                        TextLinkStyles(SpanStyle(color = color)),
                                    )
                                ) {
                                    append(part.text)
                                }
                            else append(part.text)
                        }
                    }
                    Text(text, style = style, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}
