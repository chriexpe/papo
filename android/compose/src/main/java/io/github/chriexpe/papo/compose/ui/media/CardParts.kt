// The parts the kinds of link card share (papo-link-cards-design §4): the frame with its rule, the
// letter tile standing in for a favicon, the head row whose middle gives way first, a small relayed
// picture, the provider line, the one-level quote block, and how dates and lengths are
// written. Each kind's layout is `PostCards`' or `PlayerCards`'.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.graphics.ColorUtils
import com.papo.sdk.generated.FfiCardField
import com.papo.sdk.generated.FfiCardQuote
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.MediaImages
import io.github.chriexpe.papo.compose.media.SdkMedia
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.dayLabel
import io.github.chriexpe.papo.compose.ui.conversation.timeLabel
import io.github.chriexpe.papo.compose.ui.messages.markdownHref
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId

/** The inset from the rule to the card's parts, as today's card draws it. */
internal val CARD_INSET = 12.dp

/** A card's spoken name (§15.6): "Link preview, {provider}: {title}". */
internal fun FfiLinkCardView.spokenName(): String {
    val provider = (provider ?: page?.host).orEmpty()
    return title?.let { ui(R.string.link_preview_label, provider, it) }
        ?: ui(R.string.link_preview_label_untitled, provider)
}

/**
 * A kind's card (§2): the 2 dp [rule] on the left and its parts in one column, 4 apart, which
 * [content] lays out knowing the column's width (to measure its text before placing it). A long
 * press anywhere opens the card's actions.
 */
@Composable
internal fun CardFrame(
    card: FfiLinkCardView,
    rule: Color,
    onActions: () -> Unit,
    placement: CardPlacement,
    content: @Composable ColumnScope.(width: Dp, lines: Int) -> Unit,
) {
    val label = card.spokenName()
    Row(
        Modifier.fillMaxWidth()
            .drawBehind { drawRect(rule, size = Size(2.dp.toPx(), size.height)) }
            .testTag("link-card-${card.embedId}")
            .semantics(mergeDescendants = false) { contentDescription = label }
            .combinedClickable(onClick = {}, onLongClick = onActions)
    ) {
        BoxWithConstraints(Modifier.padding(start = CARD_INSET).weight(1f)) {
            val width = maxWidth
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                CardColumns(card, placement, width, content)
                placement.address?.let {
                    CardAddress(it, card.page?.address?.let { url -> markdownHref("", url) })
                }
            }
        }
    }
}

/**
 * A tile with the first letter of [name], standing in for a favicon or a mark the server does not
 * send (design §15.1): a rounded square, or a circle when [round]. 12 dp in the provider line.
 */
@Composable
internal fun LetterTile(name: String, fill: Color, size: Dp = 12.dp, round: Boolean = false) {
    val letter = name.firstOrNull { it.isLetterOrDigit() }?.uppercase().orEmpty()
    val ink =
        if (
            ColorUtils.calculateContrast(android.graphics.Color.WHITE, fill.toArgb()) >=
                ColorUtils.calculateContrast(android.graphics.Color.BLACK, fill.toArgb())
        )
            Color.White
        else Color.Black
    val shape = if (round) CircleShape else RoundedCornerShape(size / 4)
    Box(Modifier.size(size).clip(shape).background(fill), contentAlignment = Alignment.Center) {
        val fontSize = (size.value * 2f / 3f).sp
        Text(
            letter,
            color = ink,
            fontSize = fontSize,
            lineHeight = fontSize,
            fontWeight = FontWeight.SemiBold,
        )
    }
}

/**
 * A small relayed picture (an author, an owner, a cover): its box is held at [size] while it loads,
 * so nothing moves when it arrives. Without a [media] source the box stays empty.
 */
@Composable
internal fun CardPicture(media: SdkMedia?, size: Dp, shape: androidx.compose.ui.graphics.Shape) {
    val context = LocalContext.current
    val loader = remember(context) { MediaImages.loader(context) }
    Box(Modifier.size(size).clip(shape).background(PapoTheme.colors.surfaceHover)) {
        if (media != null)
            ManagedAsyncImage(
                media,
                null,
                imageLoader = loader,
                modifier = Modifier.matchParentSize(),
                contentScale = ContentScale.Crop,
                eager = true,
            )
    }
}

/**
 * A row of four parts whose third gives way first (§4.1: the handle before the name): [lead] and
 * [end] keep their size (the end at most two fifths), [name] takes what it needs of the rest, and
 * [giving] what is left, with its own ellipsis. All are centred on one line, [gap] apart.
 */
@Composable
internal fun HeadRow(
    lead: @Composable () -> Unit,
    name: @Composable () -> Unit,
    giving: @Composable () -> Unit,
    end: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    gap: Dp = 8.dp,
) {
    Layout(listOf(lead, name, giving, end), modifier.fillMaxWidth()) { slots, constraints ->
        val gapPx = gap.roundToPx()
        val loose = constraints.copy(minWidth = 0, minHeight = 0)
        val leadItem = slots[0].firstOrNull()?.measure(loose)
        val endItem = slots[3].firstOrNull()?.measure(loose.copy(maxWidth = loose.maxWidth * 2 / 5))
        var room = loose.maxWidth
        if (leadItem != null) room -= leadItem.width + gapPx
        if (endItem != null) room -= endItem.width + gapPx
        val nameItem = slots[1].firstOrNull()?.measure(loose.copy(maxWidth = room.coerceAtLeast(0)))
        if (nameItem != null) room -= nameItem.width + gapPx
        val givingItem =
            slots[2].firstOrNull()?.measure(loose.copy(maxWidth = room.coerceAtLeast(0)))
        val items = listOfNotNull(leadItem, nameItem, givingItem)
        val height = (items + listOfNotNull(endItem)).maxOfOrNull { it.height } ?: 0
        layout(loose.maxWidth, height) {
            var x = 0
            items.forEach {
                it.place(x, (height - it.height) / 2)
                x += it.width + gapPx
            }
            endItem?.place(loose.maxWidth - endItem.width, (height - endItem.height) / 2)
        }
    }
}

/** Keep the initial visible until the authenticated site icon decodes. */
@Composable
internal fun SiteTile(card: FfiLinkCardView, name: String, fill: Color, size: Dp = 12.dp) {
    val icon = card.details.siteIcon
    val scope = LocalAccountScope.current
    if (icon == null || scope == null) {
        LetterTile(name, fill, size)
        return
    }
    val context = LocalContext.current
    val loaded = remember(scope, icon) { mutableStateOf(false) }
    Box(Modifier.size(size)) {
        if (!loaded.value) LetterTile(name, fill, size)
        ManagedAsyncImage(
            scope.media(icon),
            null,
            imageLoader = remember(context) { MediaImages.loader(context) },
            modifier = Modifier.matchParentSize(),
            onSuccess = { loaded.value = true },
            onError = { loaded.value = false },
            eager = true,
        )
    }
}

/** The provider at a row's end or on its own line: its tile and name in `text.muted`. */
@Composable
internal fun ProviderMark(card: FfiLinkCardView, name: String, tile: Color) {
    val colors = PapoTheme.colors
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        SiteTile(card, name, tile)
        Text(
            name,
            style = PapoTheme.look.type.small,
            color = colors.textMuted,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** At most six fields, three to a row (design §15.1). */
private const val MAX_FIELDS = 6
private const val FIELDS_PER_ROW = 3
private const val FIELD_LINES = 2
private val FIELD_GAP = 14.dp

/** Measure the same equal-width cells as CardFields, including the empty cells in the last row. */
@Composable
internal fun fieldsClipped(card: FfiLinkCardView, width: Dp): Boolean {
    if (card.details.quote != null || card.fields.isEmpty()) return false
    val column = (width - FIELD_GAP * (FIELDS_PER_ROW - 1)) / FIELDS_PER_ROW
    val label = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Medium)
    val value = MaterialTheme.typography.bodySmall
    for (field in card.fields.take(MAX_FIELDS)) {
        if (
            measureCut(field.label, label, 1, column)?.clipped == true ||
                measureCut(field.value, value, FIELD_LINES, column)?.clipped == true
        )
            return true
    }
    return false
}

/**
 * A card's fields (design §15.1): up to six, three to a row, 6 between rows and 14 between columns,
 * the label at 500 over the value. In the row a value wraps to two lines; [whole] (the preview)
 * shows every value whole and lets them be selected.
 */
@Composable
internal fun CardFields(fields: List<FfiCardField>, whole: Boolean) {
    val grid: @Composable () -> Unit = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            fields.take(MAX_FIELDS).chunked(FIELDS_PER_ROW).forEach { line ->
                Row(horizontalArrangement = Arrangement.spacedBy(FIELD_GAP)) {
                    line.forEach { field ->
                        Column(Modifier.weight(1f)) {
                            Text(
                                field.label,
                                style = MaterialTheme.typography.labelSmall,
                                fontWeight = FontWeight.Medium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = if (whole) Int.MAX_VALUE else 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                field.value,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurface,
                                maxLines = if (whole) Int.MAX_VALUE else FIELD_LINES,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                    // A short last row keeps its columns where the full rows have them.
                    repeat(FIELDS_PER_ROW - line.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
    if (whole) SelectionContainer { grid() } else grid()
}

/** Inside a quote block: its edge and its padding on each side, to measure its text (§4.1). */
internal val QUOTE_EDGE = 1.dp
internal val QUOTE_PADDING_H = 10.dp
private val QUOTE_PADDING_V = 8.dp

/**
 * A quoted post, one level deep (§4.1): a block with a 1 dp `line.subtle` edge on
 * `surface.sidebar`, its head (name, muted handle) and its text at `type.small` in
 * `text.secondary`, [lines] at most (all of it in the preview, [selectable], [onLink] opening its
 * addresses). [media] holds the pictures when they are the quote's own.
 */
@Composable
internal fun QuoteBlock(
    quote: FfiCardQuote,
    lines: Int,
    modifier: Modifier = Modifier,
    selectable: Boolean = false,
    /** How the row cut the quote's text ([measureCut]); null shows it as it is. */
    cut: TextCut? = null,
    onLink: ((String) -> Unit)? = null,
    media: (@Composable () -> Unit)? = null,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val shape = RoundedCornerShape(look.radiusCard)
    Column(
        modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.surfaceSidebar)
            .border(QUOTE_EDGE, colors.lineSubtle, shape)
            .padding(horizontal = QUOTE_PADDING_H, vertical = QUOTE_PADDING_V),
        verticalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        val name = quote.authorName
        val handle = quote.authorHandle
        if (name != null || handle != null)
            HeadRow(
                lead = {},
                name = {
                    if (name != null)
                        Text(
                            name,
                            style = look.type.small.copy(fontWeight = FontWeight.SemiBold),
                            color = colors.textPrimary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                },
                giving = {
                    if (handle != null)
                        Text(
                            handle,
                            style = look.type.small,
                            color = colors.textMuted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                },
                end = {},
                gap = 6.dp,
            )
        quote.text?.let {
            CardText(
                cut?.text ?: it,
                look.type.small,
                colors.textSecondary,
                lines = lines,
                selectable = selectable,
                ellipsis = cut?.ellipsis ?: true,
                onLink = onLink,
            )
        }
        media?.invoke()
    }
}

/** A timestamp from the server, or null when it cannot be read: that part is then left out. */
internal fun cardInstant(raw: String?): Instant? {
    val value = raw?.trim()?.takeIf { it.isNotEmpty() } ?: return null
    return runCatching { OffsetDateTime.parse(value).toInstant() }.getOrNull()
        ?: runCatching { Instant.parse(value) }.getOrNull()
        ?: runCatching { LocalDate.parse(value).atStartOfDay(ZoneId.systemDefault()).toInstant() }
            .getOrNull()
}

/** A post's time as the timeline writes it: "14:01 · 16 December 2026" (§4.1). */
internal fun postTime(raw: String?): String? {
    val at = cardInstant(raw) ?: return null
    val day = at.atZone(ZoneId.systemDefault()).toLocalDate()
    return ui(R.string.card_joined, timeLabel(at.toEpochMilli()), dayLabel(day))
}

/** A video's or track's length in seconds as players write it: "3:42", "1:02:03". */
internal fun lengthLabel(seconds: UInt?): String? = seconds?.let { audioTime(it.toLong() * 1000) }
