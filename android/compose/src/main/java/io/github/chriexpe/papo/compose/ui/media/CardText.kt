// A link card's own text (papo-link-cards-design §2, §3.2): in the row it is cut at its lines and
// outside any selection, and a tap opens Quick Preview when there is more; in the preview it is
// whole, selectable, and its web addresses are links. Which runs are addresses is the SDK's
// (`cardWebAddresses`, the rule message text uses); where a link opens is the caller's.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withLink
import com.papo.sdk.generated.cardWebAddresses
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/**
 * One card text. In the row ([selectable] false) it stops at [lines] with an ellipsis; [onOpen]
 * (only when the card has more to show) makes a tap open Quick Preview, and [onActions] keeps the
 * card's long press. In the preview it is [selectable], and [onLink] opens its addresses.
 */
@Composable
internal fun CardText(
    text: String,
    style: TextStyle,
    color: Color,
    modifier: Modifier = Modifier,
    lines: Int = Int.MAX_VALUE,
    selectable: Boolean = false,
    /** Whether a cut text ends in an ellipsis; not when it was cut at a paragraph's end. */
    ellipsis: Boolean = true,
    onOpen: (() -> Unit)? = null,
    onActions: (() -> Unit)? = null,
    onLink: ((String) -> Unit)? = null,
) {
    if (selectable) {
        val link = PapoTheme.colors.link
        val linked = remember(text, link, onLink) { linked(text, link, onLink) }
        SelectionContainer(modifier) { Text(linked, style = style, color = color) }
        return
    }
    Text(
        text,
        modifier.then(
            if (onOpen != null)
                Modifier.combinedClickable(
                    onClickLabel = ui(R.string.card_read_more),
                    onClick = onOpen,
                    onLongClick = onActions,
                )
            else Modifier
        ),
        style = style,
        color = color,
        maxLines = lines,
        overflow = if (ellipsis) TextOverflow.Ellipsis else TextOverflow.Clip,
    )
}

/** [text] with each web address the SDK finds as a link in [colour], underlined. */
private fun linked(text: String, colour: Color, onLink: ((String) -> Unit)?): AnnotatedString {
    val addresses = runCatching { cardWebAddresses(text) }.getOrDefault(emptyList())
    if (addresses.isEmpty() || onLink == null) return AnnotatedString(text)
    val style = TextLinkStyles(SpanStyle(color = colour, textDecoration = TextDecoration.Underline))
    return buildAnnotatedString {
        var at = 0
        for (address in addresses) {
            val start = address.range.start.toInt().coerceIn(at, text.length)
            val end = address.range.end.toInt().coerceIn(start, text.length)
            append(text, at, start)
            withLink(LinkAnnotation.Clickable(address.url, style) { onLink(address.url) }) {
                append(text, start, end)
            }
            at = end
        }
        append(text, at, text.length)
    }
}
