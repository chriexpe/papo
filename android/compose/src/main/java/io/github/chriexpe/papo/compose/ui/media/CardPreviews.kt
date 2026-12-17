// Quick Preview's way in from the timeline (papo-link-cards-design §2, §3.1): which cards a screen
// can preview, the cards whose rows showed Read more (for the message sheet's Preview items), the
// card open in the sheet, and the row's measurement of whether its text was cut. Whether a card has
// more to show is the SDK's rule (`FfiLinkCard.canPreview`); the sheet itself is `QuickPreview`'s.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiLinkCard
import com.papo.sdk.generated.FfiLinkPreview
import com.papo.sdk.generated.FfiMessage
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.icons.ChevronRight
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

@Immutable internal data class PreviewKey(val messageId: String, val embedId: String)

/** Resolve from the current timeline projection even when the offering row is recycled. */
@Composable
internal fun rememberPreviews(source: FfiMessage?): List<FfiLinkPreview> =
    remember(source) { runCatching { source?.linkPreviews().orEmpty() }.getOrDefault(emptyList()) }

@Stable
internal class CardPreviews {
    private val offered = mutableStateMapOf<PreviewKey, Unit>()

    var open by mutableStateOf<PreviewKey?>(null)
        private set

    fun show(messageId: String, embedId: String) {
        open = PreviewKey(messageId, embedId)
    }

    fun close() {
        open = null
    }

    fun offer(messageId: String, embedId: String, showing: Boolean) {
        val key = PreviewKey(messageId, embedId)
        if (showing) offered[key] = Unit else offered.remove(key)
    }

    /** The sheet follows edits to this embed and closes if the message or embed disappears. */
    @Composable
    fun currentCard(message: (String) -> FfiMessage?): FfiLinkCard? {
        val key = open ?: return null
        val card = rememberCards(message(key.messageId))[key.embedId]
        if (card == null) LaunchedEffect(key) { if (open == key) close() }
        return card
    }

    /** Keep the message's link order and discard offers for embeds no longer present. */
    @Composable
    fun offeredBy(messageId: String, source: FfiMessage?): List<FfiLinkCard> =
        rememberCards(source).mapNotNull { (id, card) ->
            card.takeIf { PreviewKey(messageId, id) in offered }
        }

    @Composable
    private fun rememberCards(source: FfiMessage?): Map<String, FfiLinkCard> {
        val previews = rememberPreviews(source)
        return remember(previews) {
            previews.filterIsInstance<FfiLinkPreview.Card>().associate {
                it.card.snapshot().embedId to it.card
            }
        }
    }
}

internal val LocalCardPreviews = staticCompositionLocalOf<CardPreviews?> { null }

/**
 * How one card's row offers Quick Preview: [rule] says, from what the row cut, whether the card has
 * more to show; [open] opens the sheet; [offered] hears whether the row shows Read more now.
 */
@Stable
internal class CardPreview(
    private val rule:
        (bodyClipped: Boolean, quoteClipped: Boolean, fieldsClipped: Boolean) -> Boolean,
    val open: () -> Unit,
    private val offered: (Boolean) -> Unit = {},
) {
    fun wants(bodyClipped: Boolean, quoteClipped: Boolean, fieldsClipped: Boolean) =
        rule(bodyClipped, quoteClipped, fieldsClipped)

    fun shown(showing: Boolean) = offered(showing)

    /** The same preview, offered by [rule] instead (a card drawn with its portrait tile). */
    fun withRule(
        rule: (bodyClipped: Boolean, quoteClipped: Boolean, fieldsClipped: Boolean) -> Boolean
    ) = CardPreview(rule, open, offered)
}

/**
 * Whether the row offers the preview, decided once from what its layout cut, before anything is
 * placed (so Read more never arrives a frame late and moves the row). Returns what opens the sheet,
 * or null when there is nothing more to show.
 */
@Composable
internal fun CardPreview?.offer(
    bodyClipped: Boolean,
    quoteClipped: Boolean,
    fieldsClipped: Boolean,
): (() -> Unit)? {
    val preview = this ?: return null
    val offered =
        remember(preview, bodyClipped, quoteClipped, fieldsClipped) {
            preview.wants(bodyClipped, quoteClipped, fieldsClipped)
        }
    DisposableEffect(preview, offered) {
        preview.shown(offered)
        onDispose { preview.shown(false) }
    }
    return if (offered) preview.open else null
}

/**
 * How a card text fits its row: whether its [lines] cut it, and what to draw. When the last line
 * shown ends a paragraph, [text] is those lines alone, trimmed, with no [ellipsis]: Read more says
 * there is more. Otherwise [text] is the whole text, clamped with an ellipsis.
 */
@Immutable internal class TextCut(val text: String, val clipped: Boolean, val ellipsis: Boolean)

/**
 * How [text] in [style] fits [lines] lines at [width]: measured as it will be drawn, during
 * composition, so the row's height is final at its first layout. Null without text.
 */
@Composable
internal fun measureCut(text: String?, style: TextStyle, lines: Int, width: Dp): TextCut? {
    if (text.isNullOrEmpty()) return null
    val measurer = rememberTextMeasurer()
    val widthPx = with(LocalDensity.current) { width.roundToPx() }.coerceAtLeast(1)
    return remember(text, style, lines, widthPx) {
        val laid =
            measurer.measure(
                text,
                style,
                maxLines = lines.coerceAtLeast(1),
                constraints = Constraints(maxWidth = widthPx),
            )
        if (!laid.hasVisualOverflow)
            return@remember TextCut(text, clipped = false, ellipsis = false)
        val end = laid.getLineEnd(laid.lineCount - 1).coerceIn(0, text.length)
        val shown = text.substring(0, end)
        val rest = text.substring(end)
        // The cut falls between paragraphs: the shown lines end one, or the rest starts a new one.
        val paragraphEnd =
            shown.trimEnd(' ', '\t').endsWith('\n') || rest.trimStart(' ', '\t').startsWith('\n')
        if (paragraphEnd && shown.isNotBlank())
            TextCut(shown.trimEnd(), clipped = true, ellipsis = false)
        else TextCut(text, clipped = true, ellipsis = true)
    }
}

/** Read more's drawn height (§2) and the height its press reaches, centred on it. */
private val READ_MORE_HEIGHT = 28.dp
private val READ_MORE_TOUCH = 44.dp

/**
 * Lays its content out [touch] tall but takes only [drawn] of the row's height, centred: a press
 * target taller than what it draws, without moving anything around it.
 */
internal fun Modifier.touchTarget(drawn: Dp, touch: Dp): Modifier =
    layout { measurable, constraints ->
        val touchPx = touch.roundToPx()
        val drawnPx = drawn.roundToPx()
        val placeable =
            measurable.measure(constraints.copy(minHeight = touchPx, maxHeight = touchPx))
        layout(placeable.width, drawnPx) { placeable.place(0, (drawnPx - touchPx) / 2) }
    }

/**
 * Read more (§2): on its own line under the text, `link` at 500 in `type.small` with chevron-right;
 * it opens Quick Preview. Drawn 28 tall, pressed in 44. Spoken "Read the whole post by {author}"
 * when [author] is given (a post or community post), else "Read more".
 */
@Composable
internal fun ReadMore(author: String?, onOpen: () -> Unit, modifier: Modifier = Modifier) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val label = author?.let { ui(R.string.card_read_more_label, it) }
    val mirrored = LocalLayoutDirection.current == LayoutDirection.Rtl
    Row(
        modifier
            .touchTarget(READ_MORE_HEIGHT, READ_MORE_TOUCH)
            .clickable(role = Role.Button, onClick = onOpen)
            .then(
                if (label != null) Modifier.semantics { contentDescription = label } else Modifier
            ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceXs),
    ) {
        Text(ui(R.string.card_read_more), style = look.type.smallMedium, color = colors.link)
        Icon(
            Icons.Outlined.ChevronRight,
            null,
            Modifier.size(14.dp).graphicsLayer { if (mirrored) scaleX = -1f },
            tint = colors.link,
        )
    }
}
