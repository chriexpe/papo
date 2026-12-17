// The provider video (papo-link-cards-design §4.5), §15.3's poster with its title and channel
// under it, and the track (§4.6), the audio player's bar as the poster of the provider's player. A
// press plays at once, as Android always has; the player itself is `ProviderPlayer`'s.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/**
 * A provider video (§4.5): the poster as §15.3 draws it (provider chip, play disc, length), then
 * the title at 600, the channel in `text.muted`, and its description in two lines of `type.small`
 * in `text.secondary` with Read more when they are cut (§15.1's card as it stands).
 */
@Composable
internal fun VideoCard(card: FfiLinkCardView, host: CardHost) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val rule = embedRule(card)
    CardFrame(card, rule, host.onActions, host.placement) { width, lines ->
        val small = look.type.small
        val bodyCut = measureCut(card.description, small, lines, width)
        val open =
            host.preview.offer(
                bodyCut?.clipped == true,
                quoteClipped = false,
                fieldsClipped = card.fields.isNotEmpty(),
            )
        if (host.placement.tile == null) host.lead(rule)
        card.title?.let { CardHeadline(card, AnnotatedString(it), look.type.bodyStrong) }
        card.author?.let {
            Text(
                it,
                style = small,
                color = colors.textMuted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        bodyCut?.let {
            CardText(
                it.text,
                small,
                colors.textSecondary,
                lines = lines,
                ellipsis = it.ellipsis,
                onOpen = open,
                onActions = host.onActions,
            )
        }
        if (open != null) ReadMore(null, open)
    }
}

/** The strip the provider's player takes once a track plays (`docs/design.md` §15.4). */
private val TRACK_STRIP = 152.dp
private val TRACK_COVER = 56.dp
private val PLAY_DISC = 38.dp
private val PLAY_TOUCH = 44.dp

/**
 * A track (§4.6): the audio player's bar on `surface.sidebar` with a `line.subtle` edge (a 56
 * cover, the title at 600, the artist, a thin line with the length in mono, a 38 play disc in
 * `text.primary`), then the provider line and the footer. It draws no description, so it never
 * offers Quick Preview (as on the desktop). Play swaps the bar for the provider's player in its 152
 * strip, as the desktop does.
 */
@Composable
internal fun TrackCard(card: FfiLinkCardView, host: CardHost) {
    val look = PapoTheme.look
    val rule = embedRule(card)
    val track = host.track
    CardFrame(card, rule, host.onActions, host.placement) { _, _ ->
        if (track != null && track.playing)
            Box(
                Modifier.fillMaxWidth()
                    .height(TRACK_STRIP)
                    .clip(RoundedCornerShape(look.radiusCard))
            ) {
                track.player()
            }
        else TrackBar(card, host, track?.play)
        card.providerName?.let { ProviderMark(card, it, rule) }
        card.footer?.let {
            Text(it, style = look.type.caption, color = PapoTheme.colors.textMuted)
        }
    }
}

@Composable
private fun TrackBar(card: FfiLinkCardView, host: CardHost, play: (() -> Unit)?) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val shape = RoundedCornerShape(look.radiusPill)
    val title = card.title
    Row(
        Modifier.fillMaxWidth()
            .clip(shape)
            .background(colors.surfaceSidebar)
            .border(1.dp, colors.lineSubtle, shape)
            .padding(start = 8.dp, top = 8.dp, bottom = 8.dp, end = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        card.picture?.let {
            CardPicture(host.media(it.source), TRACK_COVER, RoundedCornerShape(look.radiusCard))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            title?.let {
                Text(
                    it,
                    style = look.type.bodyStrong,
                    color = colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            card.author?.let {
                Text(
                    it,
                    style = look.type.small,
                    color = colors.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Box(
                    Modifier.weight(1f)
                        .height(3.dp)
                        .clip(RoundedCornerShape(2.dp))
                        .background(colors.lineStrong)
                )
                lengthLabel(card.details.durationSeconds)?.let {
                    Text(
                        it,
                        style = look.type.mono.copy(fontSize = look.type.caption.fontSize),
                        color = colors.textMuted,
                    )
                }
            }
        }
        if (play != null) {
            val name = title ?: card.providerName.orEmpty()
            // Drawn at 38, pressed in 44.
            Box(
                Modifier.size(PLAY_TOUCH)
                    .clip(CircleShape)
                    .clickable(
                        onClickLabel = ui(R.string.play_named, name),
                        role = Role.Button,
                        onClick = play,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    Modifier.size(PLAY_DISC).clip(CircleShape).background(colors.textPrimary),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        Icons.Outlined.PlayArrow,
                        ui(R.string.play_named, name),
                        Modifier.size(20.dp),
                        tint = colors.surfaceContent,
                    )
                }
            }
        }
    }
}
