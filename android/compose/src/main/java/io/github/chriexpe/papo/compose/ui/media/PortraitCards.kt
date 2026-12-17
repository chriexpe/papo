// The portrait tile (papo-link-cards-design §4.8): a card whose one picture or clip is 3 : 4 or
// taller draws it as a 135 dp tile at its left; beside it, from the top, who posted it (the
// picture and name, then the handle and provider in `text.muted`; else the provider line and the
// title at 600), the text in the whole lines that fit, Read more when it is cut, and the time. The
// card is as tall as the tile, from the size the server sent. A column narrower than 120 stacks
// the card: the tile, then the same parts under it. Which cards tile, and the tile's box, are the
// SDK's (`FfiLinkCard.tileBox`); a press on the tile opens the viewer and nothing plays in it.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAttachmentKind
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiCardVideo
import com.papo.sdk.generated.FfiLinkCard
import com.papo.sdk.generated.FfiLinkCardView
import com.papo.sdk.generated.FfiMediaBounds
import com.papo.sdk.generated.FfiMediaBox
import com.papo.sdk.generated.tileBeside
import com.papo.sdk.generated.tileMaxBodyLines
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The tile's width on the phone, and the gap to the column beside it (§4.8). */
private val TILE_WIDTH = 135.dp
private val TILE_GAP = 10.dp

/** The bounds the tile is fitted in: as wide as a card's media may be, and as tall. */
private val TILE_BOUNDS = FfiMediaBounds(maxWidthPt = 480f, maxHeightPt = 360f)

/** Read more's drawn height, which the text leaves room for when the card has more. */
private val READ_MORE_ROOM = 28.dp

/** The head row's picture, as a post's (§4.1). */
private val AUTHOR_PICTURE = 22.dp

/** The space between a card's parts, as [CardFrame] lays them out. */
private val PART_GAP = 4.dp

/** The most lines a title takes beside a tile. */
private const val TITLE_LINES = 2

/** [card]'s portrait tile, or null when it keeps its media under its text. */
internal fun portraitTile(card: FfiLinkCard): FfiMediaBox? = runCatching {
    card.tileBox(TILE_WIDTH.value, TILE_BOUNDS)
}
    .getOrNull()

/** A card drawn with its portrait [tile]. */
@Composable
internal fun PortraitCard(
    card: FfiLinkCardView,
    tile: FfiMediaBox,
    media: CardMediaSource,
    preview: CardPreview?,
    onActions: () -> Unit,
) {
    val rule = embedRule(card)
    CardFrame(card, rule, onActions) { width ->
        val beside = tileBeside(width.value, tile.widthPt, TILE_GAP.value)
        if (beside) {
            Row(horizontalArrangement = Arrangement.spacedBy(TILE_GAP)) {
                TileMedia(card, tile, media, onActions)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(PART_GAP)) {
                    TileColumn(
                        card,
                        rule,
                        width - TILE_WIDTH - TILE_GAP,
                        tile.heightPt.dp,
                        media,
                        preview,
                        onActions,
                    )
                }
            }
        } else {
            TileMedia(card, tile, media, onActions)
            TileColumn(card, rule, width, null, media, preview, onActions)
        }
    }
}

/**
 * The parts beside (or, stacked, under) the tile, at [width]. Beside it, [height] is the tile's,
 * and the text takes the whole lines left once the head, Read more and the time have theirs;
 * stacked ([height] null), the text takes its kind's lines.
 */
@Composable
private fun TileColumn(
    card: FfiLinkCardView,
    rule: androidx.compose.ui.graphics.Color,
    width: Dp,
    height: Dp?,
    media: CardMediaSource,
    preview: CardPreview?,
    onActions: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val post = card.kind == FfiCardKind.POST
    val bodyStyle = if (post) look.type.body else look.type.small
    val name = headName(card)
    val time = postTime(card.details.publishedAt) ?: card.footer
    // Every height is measured as it will be drawn, so the column never outgrows the tile.
    val nameRow = maxOf(AUTHOR_PICTURE, textHeight(name.orEmpty(), look.type.bodyStrong, width, 1))
    val headHeight =
        if (name != null) nameRow + PART_GAP + textHeight("", look.type.small, width, 1)
        else
            listOfNotNull(
                    textHeight("", look.type.small, width, 1).takeIf { card.providerName != null },
                    card.title?.let { textHeight(it, look.type.bodyStrong, width, TITLE_LINES) },
                )
                .let { parts ->
                    parts.fold(0.dp) { sum, part -> sum + part } +
                        PART_GAP * (parts.size - 1).coerceAtLeast(0)
                }
    val timeHeight =
        if (time != null) textHeight(time, look.type.caption, width, 1) + PART_GAP else 0.dp
    // The room the tile leaves the text: under the head and over the time.
    val free = height?.let { it - headHeight - timeHeight - PART_GAP }
    val most = tileMaxBodyLines().toInt()
    val fits =
        free?.let { linesThatFit(card.description, bodyStyle, width, it, most) }
            ?: card.bodyLines.toInt()
    val firstCut = measureCut(card.description, bodyStyle, fits.coerceAtLeast(1), width)
    val open =
        preview.offer(
            firstCut?.clipped == true || (fits == 0 && card.description != null),
            quoteClipped = card.details.quote != null,
            fieldsClipped = card.fields.isNotEmpty(),
        )
    val lines =
        if (open != null && free != null)
            linesThatFit(card.description, bodyStyle, width, free - READ_MORE_ROOM - PART_GAP, most)
        else fits
    val bodyCut = if (lines > 0) measureCut(card.description, bodyStyle, lines, width) else null
    if (name != null) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            CardPicture(
                card.details.avatar?.let(media),
                AUTHOR_PICTURE,
                RoundedCornerShape(look.avatarRadius(AUTHOR_PICTURE)),
            )
            Text(
                name,
                style = look.type.bodyStrong,
                color = colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        val second = listOfNotNull(headDetail(card), card.providerName)
        if (second.isNotEmpty())
            Text(
                second.joinToString(" · "),
                style = look.type.small,
                color = colors.textMuted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
    } else {
        card.providerName?.let { ProviderMark(it, rule) }
        card.title?.let {
            Box(Modifier) {
                CardHeadline(
                    card,
                    AnnotatedString(it),
                    look.type.bodyStrong,
                    maxLines = TITLE_LINES,
                )
            }
        }
    }
    bodyCut?.let {
        CardText(
            it.text,
            bodyStyle,
            if (post) colors.textPrimary else colors.textSecondary,
            lines = lines,
            ellipsis = it.ellipsis,
            onOpen = open,
            onActions = onActions,
        )
    }
    if (open != null) ReadMore(card.authorName.takeIf { post }, open)
    time?.let { Text(it, style = look.type.caption, color = colors.textMuted, maxLines = 1) }
}

/** The tile: the card's one picture, or its relayed clip's poster, which opens the viewer. */
@Composable
private fun TileMedia(
    card: FfiLinkCardView,
    tile: FfiMediaBox,
    media: CardMediaSource,
    onActions: () -> Unit,
) {
    val title = card.title.orEmpty()
    val viewer = LocalMediaViewer.current
    Box(
        Modifier.size(tile.widthPt.dp, tile.heightPt.dp)
            .clip(RoundedCornerShape(PapoTheme.look.radiusCard))
            .testTag("card-tile-${card.embedId}")
    ) {
        val clip = card.video as? FfiCardVideo.Clip
        if (clip != null) {
            val (width, height) = clip.size.pixels()
            val length = lengthLabel(card.details.durationSeconds)
            val author = card.authorName
            val label =
                when {
                    length == null -> title
                    author != null -> ui(R.string.card_video_label, author, length)
                    else -> ui(R.string.card_video_label_untitled, length)
                }
            val relayed = media(clip.source)
            val poster = card.picture?.let { media(it.source) }
            val open = {
                if (relayed != null)
                    viewer(
                        ViewerMedia(
                            relayed.identity,
                            title.ifBlank { label },
                            "video",
                            clip.mime,
                            width,
                            height,
                            media = relayed,
                            poster = poster,
                        )
                    )
            }
            Box(
                Modifier.matchParentSize()
                    .semantics { contentDescription = label }
                    .clickable(onClickLabel = label, onClick = open)
            ) {
                if (poster != null) MediaImage(poster, title, viewer = false, crop = true)
            }
            PosterPlayDisc(label, open)
            length?.let { Badge(it, Modifier.align(Alignment.BottomStart).padding(8.dp)) }
            return@Box
        }
        val picture = card.pictures.singleOrNull() ?: card.picture ?: return@Box
        val (width, height) = picture.size.pixels()
        MediaImage(
            media(picture.source),
            picture.altText ?: title,
            gif = picture.kind == FfiAttachmentKind.GIF,
            mime = picture.mime.orEmpty(),
            mediaWidth = width,
            mediaHeight = height,
            onActions = onActions,
            crop = true,
        )
    }
}

/** The name a head row leads with: a post's author, a community post's community. */
private fun headName(card: FfiLinkCardView): String? =
    when (card.kind) {
        FfiCardKind.POST -> card.details.authorName ?: card.details.authorHandle
        FfiCardKind.COMMUNITY_POST -> card.details.community
        else -> null
    }

/** The muted words on the head's second row: a post's handle, "by {author}". */
private fun headDetail(card: FfiLinkCardView): String? =
    when (card.kind) {
        FfiCardKind.POST -> card.details.authorHandle.takeIf { card.details.authorName != null }
        FfiCardKind.COMMUNITY_POST -> card.author?.let { ui(R.string.card_by, it) }
        else -> null
    }

/** How tall [text] is in [style] at [width], at most [lines] lines; an empty text is one line. */
@Composable
private fun textHeight(text: String, style: TextStyle, width: Dp, lines: Int): Dp {
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val widthPx = with(density) { width.roundToPx() }.coerceAtLeast(1)
    return remember(text, style, widthPx, lines, density) {
        val shown = text.ifEmpty { "Ag" }
        with(density) {
            measurer
                .measure(
                    shown,
                    style,
                    maxLines = lines,
                    constraints = Constraints(maxWidth = widthPx),
                )
                .size
                .height
                .toDp()
        }
    }
}

/** The most whole lines of [text] (up to [most]) whose drawn height fits [room]; none fit, 0. */
@Composable
private fun linesThatFit(text: String?, style: TextStyle, width: Dp, room: Dp, most: Int): Int {
    if (text.isNullOrEmpty()) return 0
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val widthPx = with(density) { width.roundToPx() }.coerceAtLeast(1)
    return remember(text, style, widthPx, room, most, density) {
        val roomPx = with(density) { room.toPx() }
        (most downTo 1).firstOrNull { lines ->
            measurer
                .measure(
                    text,
                    style,
                    maxLines = lines,
                    constraints = Constraints(maxWidth = widthPx),
                )
                .size
                .height <= roomPx
        } ?: 0
    }
}
