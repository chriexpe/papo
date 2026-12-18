// The post (papo-link-cards-design §4.1), which reads like a message, and the community post
// (§4.2), a post with a headline. Each measures its text at the column's width before placing it,
// so Read more is part of the row's first layout. Shared parts are `CardParts`'.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.dayLabel
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import java.time.ZoneId

/** The author's picture in a post's head row (§4.1). */
private val AUTHOR_PICTURE = 22.dp

/** The width inside a quote block in a column [width] wide: its edge is drawn, not laid out. */
internal fun quoteTextWidth(width: Dp): Dp = width - QUOTE_PADDING_H * 2

/**
 * A post (§4.1): the head row (author's picture, name, handle, provider), the text at body size in
 * `text.primary` up to its lines then Read more, the pictures as an album, a quoted post one level
 * deep, and the post's time.
 */
@Composable
internal fun PostCard(card: FfiLinkCardView, host: CardHost) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val rule = embedRule(card)
    val details = card.details
    CardFrame(card, rule, host.onActions, host.placement) { width, lines ->
        val body = look.type.body
        val quote = details.quote
        val bodyCut = measureCut(card.description, body, lines, width)
        val quoteCut =
            measureCut(quote?.text, look.type.small, card.quoteLines.toInt(), quoteTextWidth(width))
        val open =
            host.preview.offer(
                bodyCut?.clipped == true,
                quoteCut?.clipped == true,
                fieldsClipped(card, width),
            )
        val name = card.authorName
        val handle = details.authorHandle
        val provider = card.providerName
        if (name != null || handle != null || provider != null)
            HeadRow(
                lead = {
                    details.avatar?.let {
                        CardPicture(
                            host.media(it),
                            AUTHOR_PICTURE,
                            RoundedCornerShape(look.avatarRadius(AUTHOR_PICTURE)),
                        )
                    }
                },
                name = {
                    if (name != null)
                        Text(
                            name,
                            style = look.type.bodyStrong,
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
                end = { if (provider != null) ProviderMark(card, provider, rule) },
            )
        if (name == null && handle == null)
            card.title?.let { CardHeadline(card, AnnotatedString(it), look.type.bodyStrong) }
        bodyCut?.let {
            CardText(
                it.text,
                body,
                colors.textPrimary,
                lines = lines,
                ellipsis = it.ellipsis,
                onOpen = open,
                onActions = host.onActions,
            )
        }
        if (quote == null && card.fields.isNotEmpty()) CardFields(card.fields, whole = false)
        if (open != null) ReadMore(name, open)
        // The pictures are the quoted post's when the server says so: they go inside its block.
        val album: @Composable (Dp) -> Unit = { at ->
            if (card.pictures.isNotEmpty() && card.video == null)
                CardAlbum(card.pictures, host.media, at, host.onActions)
            else host.lead(rule)
        }
        val inQuote = details.mediaFromQuote && quote != null
        if (!inQuote && host.placement.tile == null) album(width)
        if (quote != null)
            QuoteBlock(
                quote,
                card.quoteLines.toInt(),
                cut = quoteCut,
                media =
                    if (inQuote && host.placement.tile == null) ({ album(quoteTextWidth(width)) })
                    else null,
            )
        postTime(details.publishedAt)?.let {
            Text(it, style = look.type.caption, color = colors.textMuted)
        }
    }
}

/** The community's mark in the head row: round, to tell it from a person (§4.2). */
private val COMMUNITY_MARK = 22.dp

/**
 * A community post's head row (§4.2): the community's round mark and name, "by {author}" (which
 * gives way first), and [provider] at the end when given. The preview's header names the provider
 * already, so it leaves it out there.
 */
@Composable
internal fun CommunityHead(card: FfiLinkCardView, rule: Color, provider: String?) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val community = card.details.community
    val author = card.authorName
    if (community == null && author == null && provider == null) return
    HeadRow(
        lead = { if (community != null) LetterTile(community, rule, COMMUNITY_MARK, round = true) },
        name = {
            if (community != null)
                Text(
                    community,
                    style = look.type.bodyStrong,
                    color = colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
        },
        giving = {
            if (author != null)
                Text(
                    ui(R.string.card_by, author),
                    style = look.type.small,
                    color = colors.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
        },
        end = { if (provider != null) ProviderMark(card, provider, rule) },
    )
}

/**
 * A community post (§4.2): the community's round mark and name, "by {author}", the provider; the
 * headline one step above body; three lines of body in `text.secondary`; the first picture with "1
 * of {n}"; then Read more and the date.
 */
@Composable
internal fun CommunityPostCard(card: FfiLinkCardView, host: CardHost) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val rule = embedRule(card)
    val details = card.details
    CardFrame(card, rule, host.onActions, host.placement) { width, lines ->
        val body = look.type.body
        val bodyCut = measureCut(card.description, body, lines, width)
        val open =
            host.preview.offer(
                bodyCut?.clipped == true,
                quoteClipped = false,
                fieldsClipped = card.fields.isNotEmpty(),
            )
        CommunityHead(card, rule, card.providerName)
        card.title?.let { CardHeadline(card, AnnotatedString(it), look.type.title) }
        bodyCut?.let {
            CardText(
                it.text,
                body,
                colors.textSecondary,
                lines = lines,
                ellipsis = it.ellipsis,
                onOpen = open,
                onActions = host.onActions,
            )
        }
        val first = card.pictures.firstOrNull()
        if (host.placement.tile == null && first != null && card.video == null) {
            val count = card.pictures.size
            CardLeadPicture(
                first,
                host.media,
                width,
                host.onActions,
                count = count,
                badge = if (count > 1) ui(R.string.card_one_of, count) else null,
            )
        } else if (host.placement.tile == null) host.lead(rule)
        val date =
            cardInstant(details.publishedAt)?.let {
                dayLabel(it.atZone(ZoneId.systemDefault()).toLocalDate())
            }
        if (open != null || date != null)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(look.spaceXs),
            ) {
                if (open != null) ReadMore(card.authorName, open)
                if (open != null && date != null)
                    Text("·", style = look.type.caption, color = colors.textMuted)
                if (date != null) Text(date, style = look.type.caption, color = colors.textMuted)
            }
    }
}
