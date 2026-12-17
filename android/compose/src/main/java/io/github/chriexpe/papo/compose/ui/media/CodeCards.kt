// The repository (papo-link-cards-design §4.3), which borrows the file card's shape, and the issue
// or pull request (§4.4), which leads with its state. The state's colours are the palette's
// (`design/CardStates`); which state a card is, the SDK's.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCardState
import com.papo.sdk.generated.FfiLinkCardView
import com.papo.sdk.generated.FfiMediaSource
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.StateColours
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiQuantity
import io.github.chriexpe.papo.compose.ui.icons.StarBorder
import io.github.chriexpe.papo.compose.ui.icons.StateClosed
import io.github.chriexpe.papo.compose.ui.icons.StateDraft
import io.github.chriexpe.papo.compose.ui.icons.StateMerged
import io.github.chriexpe.papo.compose.ui.icons.StateOpen
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The owner's picture at the end of a repository's first rows (§4.3). */
private val OWNER_THUMBNAIL = 56.dp
private val LANGUAGE_DOT = 9.dp
private val META_ICON = 13.dp
private val META_GAP = 12.dp

/**
 * A repository (§4.3): the provider line, "owner / name" at 600 with the slash muted, the
 * description in mono at 12 in `text.muted`, the owner's picture as a 56 thumbnail at the end of
 * these rows, and a meta row (language, stars, licence, last update), each only when sent.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun RepositoryCard(card: FfiLinkCardView, host: CardHost) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val rule = embedRule(card)
    val details = card.details
    // The owner's picture: the author picture when the server sends one, else the card's
    // thumbnail (how a repository's owner arrives today).
    val owner = details.avatar ?: card.picture?.source
    CardFrame(card, rule, host.onActions) { width ->
        // JetBrains Mono at 12 at the default text size (§15.1), scaled with it.
        val mono =
            look.type.mono.copy(
                fontSize = look.type.body.fontSize * (12f / 14f),
                lineHeight = look.type.body.lineHeight * (12f / 14f),
            )
        val textWidth = if (owner != null) width - OWNER_THUMBNAIL - META_GAP else width
        val bodyCut = measureCut(card.description, mono, card.bodyLines.toInt(), textWidth)
        val open = host.preview.offer(bodyCut?.clipped == true, quoteClipped = false)
        Row(horizontalArrangement = Arrangement.spacedBy(META_GAP)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                card.providerName?.let { ProviderMark(it, rule) }
                (details.repository ?: card.title)?.let {
                    CardHeadline(card, ownerSlashName(it, colors.textMuted), look.type.bodyStrong)
                }
                bodyCut?.let {
                    CardText(
                        it.text,
                        mono,
                        colors.textMuted,
                        lines = card.bodyLines.toInt(),
                        ellipsis = it.ellipsis,
                        onOpen = open,
                        onActions = host.onActions,
                    )
                }
            }
            if (owner != null) OwnerThumbnail(card, host, owner)
        }
        if (open != null) ReadMore(null, open)
        val language = details.language
        val stars = details.stars
        val updated = shortDate(details.updatedAt)
        if (language != null || stars != null || details.license != null || updated != null)
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(META_GAP),
                verticalArrangement = Arrangement.spacedBy(2.dp),
                itemVerticalAlignment = Alignment.CenterVertically,
            ) {
                if (language != null)
                    MetaItem(language) {
                        Box(
                            Modifier.size(LANGUAGE_DOT)
                                .clip(CircleShape)
                                .background(colors.textMuted)
                        )
                    }
                if (stars != null)
                    MetaItem(compactCount(stars)) {
                        Icon(
                            Icons.Outlined.StarBorder,
                            null,
                            Modifier.size(META_ICON),
                            tint = colors.textMuted,
                        )
                    }
                details.license?.let { MetaItem(it) }
                updated?.let { MetaItem(ui(R.string.card_updated, it)) }
            }
    }
}

/**
 * The owner's picture, cropped into the 56 box at the end of the first rows; a press opens the
 * viewer, as a card's picture does, and a long press the card's actions.
 */
@Composable
private fun OwnerThumbnail(card: FfiLinkCardView, host: CardHost, owner: FfiMediaSource) {
    // The card's own picture carries its size and type; an author picture carries neither.
    val picture = card.picture?.takeIf { it.source == owner }
    val (width, height) = picture?.size?.pixels() ?: (0 to 0)
    Box(
        Modifier.size(OWNER_THUMBNAIL)
            .clip(RoundedCornerShape(PapoTheme.look.radiusControl))
            .background(PapoTheme.colors.surfaceHover)
            .testTag("repository-owner")
    ) {
        host.media(owner)?.let {
            MediaImage(
                it,
                card.details.repository ?: card.title.orEmpty(),
                mime = picture?.mime.orEmpty(),
                mediaWidth = width,
                mediaHeight = height,
                mediaSize = picture?.size,
                onActions = host.onActions,
                crop = true,
            )
        }
    }
}

/** "owner / name", the slash in [muted] at 400; a name without an owner as it is. */
private fun ownerSlashName(repository: String, muted: Color): AnnotatedString {
    val slash = repository.indexOf('/')
    if (slash <= 0 || slash == repository.lastIndex) return AnnotatedString(repository)
    return buildAnnotatedString {
        append(repository.substring(0, slash).trim())
        withStyle(SpanStyle(color = muted, fontWeight = FontWeight.Normal)) { append(" / ") }
        append(repository.substring(slash + 1).trim())
    }
}

/** One item of a meta row: its mark, if any, and its words in `type.caption`, `text.muted`. */
@Composable
private fun MetaItem(text: String, mark: (@Composable () -> Unit)? = null) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        mark?.invoke()
        Text(text, style = PapoTheme.look.type.caption, color = PapoTheme.colors.textMuted)
    }
}

/**
 * An issue or pull request (§4.4): its state's pill, "owner/name #number", the provider; the rule
 * in the state's colour; the title at 600; "by {author} · {n} comments" and the labels as neutral
 * chips; its text in `text.secondary` at its lines between the title and the meta row, as on the
 * desktop.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun IssueCard(card: FfiLinkCardView, host: CardHost) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val details = card.details
    val state = details.state?.let { stateLook(it) }
    val rule = state?.colours?.rule ?: embedRule(card)
    CardFrame(card, rule, host.onActions) { width ->
        val small = look.type.small
        val bodyCut = measureCut(card.description, small, card.bodyLines.toInt(), width)
        val open = host.preview.offer(bodyCut?.clipped == true, quoteClipped = false)
        val where =
            listOfNotNull(details.repository, details.number?.let { "#$it" })
                .joinToString(" ")
                .ifEmpty { null }
        val provider = card.providerName
        if (state != null || where != null || provider != null)
            HeadRow(
                lead = { state?.let { StatePill(it) } },
                name = {},
                giving = {
                    if (where != null)
                        Text(
                            where,
                            style = look.type.small,
                            color = colors.textMuted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                },
                end = { if (provider != null) ProviderMark(provider, rule) },
            )
        card.title?.let { CardHeadline(card, AnnotatedString(it), look.type.bodyStrong) }
        bodyCut?.let {
            CardText(
                it.text,
                small,
                colors.textSecondary,
                lines = card.bodyLines.toInt(),
                ellipsis = it.ellipsis,
                onOpen = open,
                onActions = host.onActions,
            )
        }
        if (open != null) ReadMore(null, open)
        val by = card.authorName?.let { ui(R.string.card_by, it) }
        // No count at zero: "0 comments" says nothing.
        val comments =
            details.comments
                ?.takeIf { it > 0u }
                ?.let {
                    uiQuantity(R.plurals.card_comments, it.toInt())
                }
        val meta =
            when {
                by != null && comments != null -> ui(R.string.card_joined, by, comments)
                else -> by ?: comments
            }
        if (meta != null || details.labels.isNotEmpty())
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
                itemVerticalAlignment = Alignment.CenterVertically,
            ) {
                meta?.let { Text(it, style = look.type.caption, color = colors.textMuted) }
                details.labels.forEach { LabelChip(it) }
            }
    }
}

/** A state's word, icon and colours. */
private class StateLook(val word: String, val icon: ImageVector, val colours: StateColours<Color>)

@Composable
private fun stateLook(state: FfiCardState): StateLook {
    val colors = PapoTheme.colors
    return when (state) {
        FfiCardState.OPEN ->
            StateLook(ui(R.string.card_state_open), Icons.Outlined.StateOpen, colors.stateOpen)
        FfiCardState.MERGED ->
            StateLook(
                ui(R.string.card_state_merged),
                Icons.Outlined.StateMerged,
                colors.stateMerged,
            )
        FfiCardState.CLOSED ->
            StateLook(
                ui(R.string.card_state_closed),
                Icons.Outlined.StateClosed,
                colors.stateClosed,
            )
        FfiCardState.DRAFT ->
            StateLook(ui(R.string.card_state_draft), Icons.Outlined.StateDraft, colors.stateDraft)
    }
}

private val PILL_HEIGHT = 22.dp
private val PILL_ICON = 13.dp

/** The state's pill (§4.4): 22 tall, its icon and word in the state's ink on its fill. */
@Composable
private fun StatePill(state: StateLook) {
    Row(
        Modifier.height(PILL_HEIGHT)
            .clip(RoundedCornerShape(PapoTheme.look.radius(7.dp)))
            .background(state.colours.fill)
            .padding(start = 6.dp, end = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Icon(state.icon, null, Modifier.size(PILL_ICON), tint = state.colours.ink)
        Text(
            state.word,
            style = PapoTheme.look.type.captionStrong,
            color = state.colours.ink,
            maxLines = 1,
        )
    }
}

private val CHIP_HEIGHT = 20.dp

/**
 * A label as a small neutral chip (§4.4): 20 tall, a `line.pill` edge; the site's colour unused.
 */
@Composable
private fun LabelChip(label: String) {
    val shape = RoundedCornerShape(PapoTheme.look.radius(6.dp))
    Box(
        Modifier.height(CHIP_HEIGHT)
            .clip(shape)
            .border(1.dp, PapoTheme.colors.linePill, shape)
            .padding(horizontal = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            label,
            style = PapoTheme.look.type.caption,
            color = PapoTheme.colors.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
