// Quick Preview on Android (papo-link-cards-design §3.2, §3.4): a bottom sheet that shows one card
// whole, from what the server already sent. Owns the sheet's header (provider tile, name and host,
// Copy text, Copy link and Open in browser) and the order of its content; the sheet is `PapoSheet`
// (papo-compose-design §4), the card's parts `CardParts`', `CardText`' and `CardAlbum`'s.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiLinkCard
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.pressScale
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.icons.ContentCopy
import io.github.chriexpe.papo.compose.ui.icons.Link
import io.github.chriexpe.papo.compose.ui.icons.automirrored.OpenInNew
import io.github.chriexpe.papo.compose.ui.messages.markdownHref
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.delay

/** How long Copy's check stays (§3.2). */
private const val COPIED_MS = 1500L

/** The header's provider tile and its buttons (§3.4). */
private val PROVIDER_TILE = 32.dp
private val HEADER_BUTTON = 44.dp
private val AUTHOR_PICTURE = 40.dp

/**
 * The screen's Quick Preview of [card]. A provider's player is never started inside the sheet: its
 * poster closes the sheet and plays in the row ([onPlayer]), so one card never runs two players.
 */
@Composable
internal fun QuickPreviewSheet(
    scope: AccountScope,
    card: FfiLinkCard,
    onPlayer: (String?) -> Unit,
    onDismiss: () -> Unit,
) {
    val view = remember(card) { card.snapshot() }
    val copyText = remember(card) { runCatching { card.copyText() }.getOrNull() }
    QuickPreview(
        view,
        copyText,
        media = { scope.media(it) },
        lead = { rule ->
            CardMedia(
                scope,
                view,
                rule,
                activePlayer = null,
                onPlayer = { id ->
                    onDismiss()
                    onPlayer(id)
                },
                onActions = {},
            )
        },
        onDismiss = onDismiss,
    )
}

/**
 * Quick Preview's sheet (§3.4): top corners 28, a grabber, as tall as its content and never past
 * the top pill, scrolling inside; closed by a drag down, the scrim or Back. Its content, in order
 * (§3.2): the header, the author, the whole text (selectable, with working links), the pictures,
 * the quoted post whole, and the time. [lead] draws a card's media when it has no pictures.
 */
@Composable
internal fun QuickPreview(
    card: FfiLinkCardView,
    copyText: String?,
    media: CardMediaSource,
    lead: @Composable (rule: Color) -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val uriHandler = LocalUriHandler.current
    // A link leaves the sheet first: "Open this link?" is a sheet of its own (§4, one at a time).
    val openLink: (String) -> Unit = { url ->
        onDismiss()
        runCatching { uriHandler.openUri(url) }
    }
    val rule = embedRule(card)
    val name = previewName(card)
    PapoSheet(onDismiss = onDismiss) {
        Column(
            Modifier.fillMaxWidth().semantics { paneTitle = name }.testTag("quick-preview"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            PreviewHeader(card, copyText, rule, openLink)
            BoxWithConstraints(
                Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())
            ) {
                val width = maxWidth
                Column(
                    Modifier.fillMaxWidth().padding(top = look.spaceXs),
                    verticalArrangement = Arrangement.spacedBy(look.spaceLg),
                ) {
                    PreviewBody(card, media, lead, rule, width.coerceAtLeast(1.dp), openLink)
                }
            }
        }
    }
}

/** "Post by {author} on {provider}" for a post, else "{title}, {provider}" (§3.5). */
private fun previewName(card: FfiLinkCardView): String {
    val provider = card.providerName.orEmpty()
    val author = card.authorName
    val title = card.title
    return when {
        card.kind == FfiCardKind.POST && author != null ->
            ui(R.string.preview_post_label, author, provider)
        title != null -> ui(R.string.preview_title_label, title, provider)
        else -> card.spokenName()
    }
}

/** The header (§3.4): a 32 provider tile, the name at 600 over the host in mono, the buttons. */
@Composable
private fun PreviewHeader(
    card: FfiLinkCardView,
    copyText: String?,
    rule: Color,
    openLink: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val clipboard = LocalClipboardManager.current
    val provider = card.providerName
    val host = card.page?.host
    val page = remember(card.page) { card.page?.address?.let { markdownHref("", it) } }
    Row(
        Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
    ) {
        if (provider != null) SiteTile(card, provider, rule, PROVIDER_TILE)
        Column(Modifier.weight(1f).padding(start = look.spaceXs)) {
            provider?.let {
                Text(
                    it,
                    style = look.type.bodyStrong,
                    color = colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (host != null && host != provider)
                Text(
                    host,
                    style = look.type.mono.copy(fontSize = look.type.caption.fontSize),
                    color = colors.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
        }
        if (copyText != null)
            CopyButton(
                Icons.Outlined.ContentCopy,
                R.string.copy_text,
                R.string.preview_text_copied,
            ) {
                clipboard.setText(AnnotatedString(copyText))
            }
        if (page != null) {
            CopyButton(Icons.Outlined.Link, R.string.copy_link, R.string.preview_copied) {
                clipboard.setText(AnnotatedString(page))
            }
            HeaderButton(Icons.AutoMirrored.Outlined.OpenInNew, ui(R.string.open_in_browser)) {
                openLink(page)
            }
        }
    }
}

/** A copy button: its icon turns into a check for 1.5 s and says [doneLabel] (§3.2). */
@Composable
private fun CopyButton(icon: ImageVector, label: Int, doneLabel: Int, copy: () -> Unit) {
    var copied by remember { mutableStateOf(0) }
    LaunchedEffect(copied) {
        if (copied > 0) {
            delay(COPIED_MS)
            copied = 0
        }
    }
    val done = copied > 0
    HeaderButton(
        if (done) Icons.Outlined.Check else icon,
        ui(if (done) doneLabel else label),
        tint = if (done) PapoTheme.colors.link else PapoTheme.colors.textSecondary,
        announce = done,
    ) {
        copy()
        copied++
    }
}

/** A 44 squircle on the pill's pressed step, as the sheets' buttons are, with `press`. */
@Composable
private fun HeaderButton(
    icon: ImageVector,
    label: String,
    tint: Color = PapoTheme.colors.textSecondary,
    announce: Boolean = false,
    onClick: () -> Unit,
) {
    val interactions = remember { MutableInteractionSource() }
    Box(
        Modifier.size(HEADER_BUTTON)
            .pressScale(interactions)
            .clip(PapoTheme.look.pillShape)
            .background(PapoTheme.colors.surfacePillHover)
            .clickable(interactions, null, role = Role.Button, onClick = onClick)
            .semantics {
                contentDescription = label
                if (announce) liveRegion = LiveRegionMode.Polite
            },
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, null, Modifier.size(20.dp), tint = tint)
    }
}

/** The card's content in §3.2's order, below the header. */
@Composable
private fun PreviewBody(
    card: FfiLinkCardView,
    media: CardMediaSource,
    lead: @Composable (rule: Color) -> Unit,
    rule: Color,
    width: Dp,
    openLink: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val details = card.details
    // One step larger than body (16 at the default 14), line height 1.5 (§3.2).
    val reading =
        look.type.body.let {
            val size = it.fontSize * (16f / 14f)
            TextStyle(fontFamily = it.fontFamily, fontSize = size, lineHeight = size * 1.5f)
        }
    val author = card.authorName
    val handle = details.authorHandle
    // A community post leads with its community, as in its row; the header names the provider.
    if (card.kind == FfiCardKind.COMMUNITY_POST) CommunityHead(card, rule, provider = null)
    else if (author != null || handle != null)
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
        ) {
            details.avatar?.let {
                CardPicture(
                    media(it),
                    AUTHOR_PICTURE,
                    RoundedCornerShape(look.avatarRadius(AUTHOR_PICTURE)),
                )
            }
            Column {
                author?.let { Text(it, style = look.type.bodyStrong, color = colors.textPrimary) }
                handle?.let { Text(it, style = look.type.small, color = colors.textMuted) }
            }
        }
    if (card.kind != FfiCardKind.POST || (author == null && handle == null))
        card.title?.let {
            CardText(
                it,
                reading.copy(fontWeight = FontWeight.SemiBold),
                colors.textPrimary,
                selectable = true,
            )
        }
    card.description?.let {
        CardText(it, reading, colors.textPrimary, selectable = true, onLink = openLink)
    }
    // The fields, whole, unless a quoted post takes their place (as on the desktop).
    if (details.quote == null && card.fields.isNotEmpty()) CardFields(card.fields, whole = true)
    // Every picture, each one there to open; inside the quote when they are the quoted post's.
    val pictures: @Composable (Dp) -> Unit = { at ->
        if (card.pictures.isNotEmpty() && card.video == null)
            CardAllPictures(card.pictures, media, at, onActions = {})
        else lead(rule)
    }
    val quote = details.quote
    val inQuote = details.mediaFromQuote && quote != null
    if (!inQuote) pictures(width)
    if (quote != null)
        QuoteBlock(
            quote,
            lines = Int.MAX_VALUE,
            selectable = true,
            onLink = openLink,
            media = if (inQuote) ({ pictures(quoteTextWidth(width)) }) else null,
        )
    if (card.video == null && card.pictures.isNotEmpty())
        Text(ui(R.string.preview_resolution), style = look.type.caption, color = colors.textMuted)
    if (details.truncated || quote?.truncated == true)
        Text(ui(R.string.preview_shortened), style = look.type.caption, color = colors.textMuted)
    postTime(details.publishedAt)?.let {
        Text(it, style = look.type.caption, color = colors.textMuted)
    }
}
