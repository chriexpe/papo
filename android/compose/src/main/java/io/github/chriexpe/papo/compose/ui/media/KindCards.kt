// Which shape a link card takes (papo-link-cards-design §4): the SDK names the kind, and each kind
// borrows a shape the timeline already draws. Owns the dispatch, what a kind's card needs from the
// timeline around it ([CardHost]), the rule in the embed's colour and the headline that opens the
// page. "Anything else" stays today's card (`LinkCardLayout`); the kinds are drawn in `PostCards`,
// and `PlayerCards`.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.clickable
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextOverflow
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.messages.markdownHref
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** A provider track's player: whether it plays now, what starts it, and the player itself. */
internal class TrackPlay(
    val playing: Boolean,
    val play: () -> Unit,
    val player: @Composable () -> Unit,
)

/** What a kind's card needs from the timeline around it. */
internal class CardHost(
    /** Where the card's pictures come from. */
    val media: CardMediaSource,
    /** How the row offers Quick Preview; null where the screen cannot show it. */
    val preview: CardPreview?,
    /** The card's long press: the message's actions. */
    val onActions: () -> Unit,
    /** The card's media as §15 draws it (a picture, a relayed clip, a provider's poster). */
    val lead: @Composable (rule: Color) -> Unit,
    /** The track's player, for a track card. */
    val track: TrackPlay? = null,
)

/**
 * The shape a card is drawn in: the track's bar whenever the card has a track player, whatever its
 * kind (today's server sends some tracks as generic cards), as on the desktop; a track without a
 * player is today's card; any other card its kind's.
 */
internal fun FfiLinkCardView.shape(): FfiCardKind =
    when {
        track != null -> FfiCardKind.TRACK
        kind == FfiCardKind.TRACK -> FfiCardKind.GENERIC
        else -> kind
    }

/**
 * A card in a [shape] of its own (§4.1 to §4.7); the article's and anything else's are today's
 * card, drawn by `LinkCardLayout`.
 */
@Composable
internal fun KindCard(card: FfiLinkCardView, shape: FfiCardKind, host: CardHost) {
    when (shape) {
        FfiCardKind.POST -> PostCard(card, host)
        FfiCardKind.COMMUNITY_POST -> CommunityPostCard(card, host)
        FfiCardKind.VIDEO -> VideoCard(card, host)
        FfiCardKind.TRACK -> TrackCard(card, host)
        FfiCardKind.ARTICLE,
        FfiCardKind.GENERIC -> {}
    }
}

/**
 * The card's rule (§15.1): the embed's own colour moved until it holds 3:1 on the message list,
 * else `line.strong`.
 */
@Composable
internal fun embedRule(card: FfiLinkCardView): Color {
    val surface = MaterialTheme.colorScheme.background
    val strong = MaterialTheme.colorScheme.outline
    return remember(card.colour, surface, strong) {
        card.colour?.let {
            cardRule(Color(it.red.toInt(), it.green.toInt(), it.blue.toInt()), surface)
        } ?: strong
    }
}

/** The provider's name, else the page's host. */
internal val FfiLinkCardView.providerName: String?
    get() = provider ?: page?.host

/** The person a card is by: the post's author, else the card's. */
internal val FfiLinkCardView.authorName: String?
    get() = details.authorName ?: author

/**
 * A card's headline at 600 in `text.primary`. It is the link (§15.1): a tap opens the page by §9's
 * link rules.
 */
@Composable
internal fun CardHeadline(
    card: FfiLinkCardView,
    text: AnnotatedString,
    style: TextStyle,
    maxLines: Int = Int.MAX_VALUE,
) {
    val uriHandler = LocalUriHandler.current
    val page = remember(card.page) { card.page?.address?.let { markdownHref("", it) } }
    Text(
        text,
        modifier =
            if (page != null)
                Modifier.clickable(onClickLabel = ui(R.string.open_original)) {
                    runCatching { uriHandler.openUri(page) }
                }
            else Modifier,
        style = style,
        color = PapoTheme.colors.textPrimary,
        maxLines = maxLines,
        overflow = TextOverflow.Ellipsis,
    )
}
