package io.github.chriexpe.papo.compose.ui.media

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.core.graphics.ColorUtils
import com.papo.sdk.generated.FfiAttachment
import com.papo.sdk.generated.FfiAttachmentKind
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiCardPicture
import com.papo.sdk.generated.FfiCardVideo
import com.papo.sdk.generated.FfiGif
import com.papo.sdk.generated.FfiLinkCard
import com.papo.sdk.generated.FfiLinkCardView
import com.papo.sdk.generated.FfiLinkPreview
import com.papo.sdk.generated.FfiMediaSource
import com.papo.sdk.generated.FfiModeration
import com.papo.sdk.generated.FfiOwnedGifCandidate
import com.papo.sdk.generated.FfiOwnedGifSource
import com.papo.sdk.generated.FfiProviderPlayer
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.SdkMedia
import io.github.chriexpe.papo.compose.media.export
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.ReservedMedia
import io.github.chriexpe.papo.compose.ui.composer.GifStar
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.Shield
import io.github.chriexpe.papo.compose.ui.icons.VisibilityOff
import io.github.chriexpe.papo.compose.ui.icons.automirrored.InsertDriveFile
import io.github.chriexpe.papo.compose.ui.icons.automirrored.OpenInNew
import io.github.chriexpe.papo.compose.ui.messages.MessageItem
import io.github.chriexpe.papo.compose.ui.messages.markdownHref
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/**
 * A message's received media in the established order: its attachments, then the SDK's link
 * previews (a picture or clip alone, or a card). Every picture, clip and file is read through the
 * SDK; the only address a card opens is the page's.
 */
@Composable
internal fun MessageMedia(
    message: MessageItem,
    activePlayer: String?,
    onPlayer: (String?) -> Unit,
    onActions: () -> Unit,
    /** A card's long press, with its embed id (its actions can edit that card). */
    onCardActions: (String) -> Unit = { onActions() },
) {
    val scope = LocalAccountScope.current ?: return
    val source = message.message ?: return
    val view = remember(source) { source.snapshot() }
    val previews =
        remember(source) { runCatching { source.linkPreviews() }.getOrDefault(emptyList()) }
    // The GIFs this message holds that this account may keep a copy of.
    val keepable =
        remember(source) { runCatching { source.ownedGifCandidates() }.getOrDefault(emptyList()) }
    view.attachments.orEmpty().forEach { attachment ->
        val candidate = keepable.firstOrNull {
            (it.source as? FfiOwnedGifSource.Attachment)?.id == attachment.id
        }
        ReceivedAttachment(scope, attachment, candidate, activePlayer, onPlayer, onActions)
    }
    // At most three previews, in link order (design §15.1); a fourth link stays text.
    previews.take(MAX_PREVIEWS).forEachIndexed { order, preview ->
        when (preview) {
            is FfiLinkPreview.Media ->
                PreviewPicture(
                    scope,
                    preview.embedId,
                    preview.title.orEmpty(),
                    preview.picture,
                    provider =
                        remember(source, preview.embedId) {
                            runCatching { source.favoriteGifForEmbed(preview.embedId) }.getOrNull()
                        },
                    candidate =
                        keepable.firstOrNull {
                            (it.source as? FfiOwnedGifSource.EmbedImage)?.embed == preview.embedId
                        },
                    onPlayer,
                    onActions,
                )
            is FfiLinkPreview.Card -> {
                val card = remember(preview) { preview.card.snapshot() }
                LinkCard(
                    scope,
                    card,
                    rememberCardPreview(message.id, order, preview.card),
                    activePlayer,
                    onPlayer,
                ) {
                    onCardActions(card.embedId)
                }
            }
        }
    }
}

/**
 * How a timeline card offers Quick Preview (papo-link-cards-design §3.1): the SDK's rule, opening
 * the screen's sheet, and telling the screen while the row shows Read more, for the message sheet's
 * Preview item. Null where the screen cannot show the sheet.
 */
@Composable
private fun rememberCardPreview(messageId: String, order: Int, card: FfiLinkCard): CardPreview? {
    val previews = LocalCardPreviews.current ?: return null
    return remember(previews, messageId, order, card) {
        val embedId = card.snapshot().embedId
        CardPreview(
            rule = { body, quote ->
                runCatching { card.canPreview(body, quote) }.getOrDefault(false)
            },
            open = { previews.show(card) },
            offered = { showing ->
                if (showing) previews.offer(messageId, embedId, OfferedPreview(order, card))
                else previews.withdraw(messageId, embedId)
            },
        )
    }
}

private const val MAX_PREVIEWS = 3

private fun FfiAttachment.pixels(): Pair<Int, Int> =
    mediaSize.pixels().takeIf { it.first > 0 } ?: ((width ?: 0L).toInt() to (height ?: 0L).toInt())

@Composable
private fun ReceivedAttachment(
    scope: AccountScope,
    attachment: FfiAttachment,
    keepable: FfiOwnedGifCandidate?,
    activePlayer: String?,
    onPlayer: (String?) -> Unit,
    onActions: () -> Unit,
) {
    val id = attachment.id ?: return
    val name = attachment.originalFileName.orEmpty()
    val mime = attachment.mimeType.orEmpty()
    val (width, height) = attachment.pixels()
    var revealed by
        rememberSaveable(scope.account.serverId, scope.account.userId, id) {
            mutableStateOf(false)
        }
    val blocked = attachment.moderation == FfiModeration.BLOCKED
    val hidden = attachment.hiddenUntilRevealed && !revealed
    if (blocked || hidden) {
        // Keep the reveal/error controls usable even when the hidden artwork is very thin.
        ReservedMedia(
            0,
            0,
            tag = "attachment-$id",
            background = MaterialTheme.colorScheme.surfaceContainer,
        ) {
            Column(
                Modifier.align(Alignment.Center).padding(20.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Icon(if (hidden) Icons.Outlined.VisibilityOff else Icons.Outlined.Shield, null)
                Text(
                    if (blocked) ui(R.string.media_unavailable)
                    else if (attachment.spoiler == true) ui(R.string.attachment_spoiler)
                    else ui(R.string.sensitive_media),
                    modifier = Modifier.padding(top = 8.dp),
                )
                if (hidden && !blocked)
                    TextButton(onClick = { revealed = true }) { Text(ui(R.string.show_media)) }
            }
        }
        return
    }
    val media = scope.media(FfiMediaSource.Attachment(id))
    when (attachment.kind) {
        FfiAttachmentKind.IMAGE,
        FfiAttachmentKind.GIF -> {
            // Static images load their server thumbnail first (matching desktop's policy) and only
            // upgrade to the original when the thumbnail is not sharp enough for the display box;
            // animated GIFs always load the original so animation is preserved.
            val thumbnail =
                if (attachment.kind == FfiAttachmentKind.IMAGE && attachment.thumbnailId != null)
                    scope.media(FfiMediaSource.Thumbnail(id))
                else null
            ReservedMedia(width, height, fallback = 4f / 3f, tag = "attachment-$id") {
                MediaImage(
                    media,
                    "Photo: $name",
                    gif = attachment.kind == FfiAttachmentKind.GIF,
                    mime = mime,
                    mediaWidth = width,
                    mediaHeight = height,
                    thumbnail = thumbnail,
                    mediaSize = attachment.mediaSize,
                    onActions = onActions,
                )
                if (attachment.kind == FfiAttachmentKind.GIF) GifStar(scope, null, keepable)
            }
        }
        FfiAttachmentKind.VIDEO -> {
            val shown =
                ViewerMedia(
                    media.identity,
                    name,
                    "video",
                    mime,
                    width,
                    height,
                    media = media,
                    poster =
                        attachment.thumbnailId?.let {
                            scope.media(FfiMediaSource.Thumbnail(id))
                        },
                )
            ReservedMedia(width, height, tag = "attachment-$id") {
                VideoPreview(shown, onPlayer = onPlayer, onActions = onActions)
            }
        }
        FfiAttachmentKind.AUDIO ->
            AudioPreview(
                ViewerMedia(media.identity, name, "audio", mime, media = media),
                activePlayer,
                onPlayer,
                tag = "audio-attachment-$id",
            )
        FfiAttachmentKind.FILE -> FileAttachment(media, name, mime, attachment.sizeBytes ?: 0L)
    }
}

/** A file card: Open hands the file to another app through a short-lived export. */
@Composable
private fun FileAttachment(media: SdkMedia, name: String, mime: String, sizeBytes: Long) {
    val context = LocalContext.current
    val coroutines = rememberCoroutineScope()
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    Column(
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.surfaceContainer)
            .padding(12.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.AutoMirrored.Outlined.InsertDriveFile, null, Modifier.padding(end = 12.dp))
            Column(Modifier.weight(1f)) {
                Text(name, style = MaterialTheme.typography.bodyMedium)
                Text(
                    if (sizeBytes > 1024 * 1024) "${sizeBytes / (1024 * 1024)} MB"
                    else "${sizeBytes / 1024} KB",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            if (loading) CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp)
            else
                IconButton(
                    onClick = {
                        loading = true
                        error = ""
                        coroutines.launch {
                            try {
                                val file = media.export(context, name)
                                val uri =
                                    FileProvider.getUriForFile(
                                        context,
                                        "${context.packageName}.files",
                                        file,
                                        name,
                                    )
                                val intent =
                                    Intent(Intent.ACTION_VIEW)
                                        .setDataAndType(uri, mime)
                                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                context.startActivity(
                                    Intent.createChooser(intent, ui(R.string.open_named, name))
                                )
                            } catch (e: CancellationException) {
                                throw e
                            } catch (_: Exception) {
                                error = ui(R.string.couldn_t_open_this_file_try_again)
                            } finally {
                                loading = false
                            }
                        }
                    }
                ) {
                    Icon(Icons.AutoMirrored.Outlined.OpenInNew, ui(R.string.open_named, name))
                }
        }
        if (error.isNotBlank())
            Text(
                error,
                color = MaterialTheme.colorScheme.error,
                style = MaterialTheme.typography.bodySmall,
            )
    }
}

/** A link preview that is only a picture or a clip (a GIF link, an image link). */
@Composable
private fun PreviewPicture(
    scope: AccountScope,
    embedId: String,
    title: String,
    picture: FfiCardPicture,
    provider: FfiGif?,
    candidate: FfiOwnedGifCandidate?,
    onPlayer: (String?) -> Unit,
    onActions: () -> Unit,
) {
    val (width, height) = picture.size.pixels()
    ReservedMedia(width, height, fallback = 4f / 3f, tag = "embed-$embedId") {
        CardVisual(scope, title, picture, onPlayer, onActions)
        if (picture.kind == FfiAttachmentKind.GIF) GifStar(scope, provider, candidate)
    }
}

@Composable
private fun BoxScope.CardVisual(
    scope: AccountScope,
    title: String,
    picture: FfiCardPicture,
    onPlayer: (String?) -> Unit,
    onActions: () -> Unit,
) {
    val media = scope.media(picture.source)
    val (width, height) = picture.size.pixels()
    if (picture.kind == FfiAttachmentKind.VIDEO)
        VideoPreview(
            ViewerMedia(
                media.identity,
                title.ifBlank { uiLabel("Video") },
                "video",
                picture.mime.orEmpty(),
                width,
                height,
                media = media,
            ),
            onPlayer = onPlayer,
            onActions = onActions,
        )
    else
        MediaImage(
            media,
            title.ifBlank { ui(R.string.image_preview) },
            gif = picture.kind == FfiAttachmentKind.GIF,
            mime = picture.mime.orEmpty(),
            mediaWidth = width,
            mediaHeight = height,
            onActions = onActions,
        )
}

/**
 * A card's media: the server's relay of a clip, a provider's player behind its poster (a press
 * anywhere on the poster plays it, design §15.3), or the picture, which opens the viewer.
 */
@Composable
internal fun CardMedia(
    scope: AccountScope,
    card: FfiLinkCardView,
    rule: Color,
    activePlayer: String?,
    onPlayer: (String?) -> Unit,
    onActions: () -> Unit,
) {
    val title = card.title.orEmpty()
    val picture = card.picture
    val provider: FfiProviderPlayer? = (card.video as? FfiCardVideo.Provider)?.player ?: card.track
    val video = card.video
    if (video is FfiCardVideo.Clip) {
        val (width, height) = video.size.pixels()
        val media = scope.media(video.source)
        // A card's box is final at its first layout, sized or not (§15.1).
        ReservedMedia(width, height, tag = "embed-${card.embedId}", fixedFallback = true) {
            VideoPreview(
                ViewerMedia(
                    media.identity,
                    title.ifBlank { uiLabel("Video") },
                    "video",
                    video.mime,
                    width,
                    height,
                    media = media,
                    poster = picture?.let { scope.media(it.source) },
                    source =
                        VideoSource(
                            card.provider ?: card.page?.host,
                            card.page?.address?.let { markdownHref("", it) },
                        ),
                ),
                onPlayer = onPlayer,
                onActions = onActions,
                cardDisc = true,
            )
        }
        return
    }
    if (provider != null) {
        val (width, height) = picture?.size?.pixels() ?: (0 to 0)
        val id = "${scope.account.serverId}/${scope.account.userId}/player/${card.embedId}"
        val name = card.provider.orEmpty()
        ReservedMedia(width, height, tag = "embed-${card.embedId}", fixedFallback = true) {
            if (activePlayer == id) ProviderPlayer(provider.address(), onPlayer)
            else {
                Box(
                    Modifier.matchParentSize()
                        .combinedClickable(
                            onClickLabel =
                                if (title.isBlank())
                                    ui(R.string.provider_video_label_untitled, name)
                                else ui(R.string.provider_video_label, name, title),
                            onClick = { onPlayer(id) },
                            onLongClick = onActions,
                        )
                ) {
                    if (picture != null)
                        MediaImage(scope.media(picture.source), title, viewer = false)
                }
                if (name.isNotBlank())
                    Row(
                        Modifier.align(Alignment.TopStart)
                            .padding(8.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color.Black.copy(alpha = .55f))
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        LetterTile(name, rule)
                        Text(name, style = MaterialTheme.typography.labelSmall, color = Color.White)
                    }
                PosterPlayDisc(title.ifBlank { name }) { onPlayer(id) }
                // The length at the bottom right, in the badge style (§15.3).
                lengthLabel(card.details.durationSeconds)?.let {
                    Badge(it, Modifier.align(Alignment.BottomEnd).padding(8.dp))
                }
            }
        }
        return
    }
    if (picture != null) {
        val (width, height) = picture.size.pixels()
        // Without the server's size, a card picture reserves 1.91 : 1 (design §15.1).
        ReservedMedia(
            width,
            height,
            fallback = 1.91f,
            tag = "embed-${card.embedId}",
            fixedFallback = true,
        ) {
            CardVisual(scope, title, picture, onPlayer, onActions)
        }
    }
}

/**
 * One link card in the shape of its kind (papo-link-cards-design §4): an article and anything else
 * are today's card ([LinkCardLayout]); the other kinds are `KindCard`'s.
 */
@Composable
private fun LinkCard(
    scope: AccountScope,
    card: FfiLinkCardView,
    preview: CardPreview?,
    activePlayer: String?,
    onPlayer: (String?) -> Unit,
    onActions: () -> Unit,
) {
    val lead: @Composable (Color) -> Unit = { rule ->
        CardMedia(scope, card, rule, activePlayer, onPlayer, onActions)
    }
    val shape = card.shape()
    if (shape == FfiCardKind.GENERIC || shape == FfiCardKind.ARTICLE) {
        LinkCardLayout(card, onActions, preview, media = lead)
        return
    }
    val track =
        card.track?.let { player ->
            val id = "${scope.account.serverId}/${scope.account.userId}/player/${card.embedId}"
            TrackPlay(
                playing = activePlayer == id,
                play = { onPlayer(id) },
                player = { ProviderPlayer(player.address(), onPlayer) },
            )
        }
    KindCard(card, shape, CardHost({ scope.media(it) }, preview, onActions, lead, track))
}

/**
 * Today's link card (design §15.1) around its [media], which gets the card's rule colour: a 2 dp
 * rule, then each part the server sent, in order: the provider line, the title (the page's link),
 * the description at the SDK's lines, Read more when the card has more ([preview]), the fields
 * three to a row, the media, and the footer. The timeline draws the server's media there, the embed
 * editor's preview its placeholders. An article (§4.7) adds its reading time and a larger headline.
 */
@Composable
internal fun LinkCardLayout(
    card: FfiLinkCardView,
    onActions: () -> Unit = {},
    /** How the row offers Quick Preview; null in the embed editor's preview. */
    preview: CardPreview? = null,
    media: @Composable (rule: Color) -> Unit,
) {
    val uriHandler = LocalUriHandler.current
    // The same rule as links in message text.
    val page = card.page?.address?.let { markdownHref("", it) }
    val rule = embedRule(card)
    val cardProvider = card.provider
    val cardAuthor = card.author
    val byline =
        if (cardProvider != null && cardAuthor != null)
            ui(R.string.embed_provider_author, cardProvider, cardAuthor)
        else cardProvider ?: cardAuthor
    // An article names its reading time after the publication (papo-link-cards-design §4.7).
    val article = card.kind == FfiCardKind.ARTICLE
    val reading =
        card.details.readingMinutes
            ?.takeIf { article }
            ?.let { ui(R.string.card_min_read, it.toInt()) }
    val words =
        if (byline != null && reading != null) ui(R.string.card_joined, byline, reading)
        else byline ?: reading
    // A provider video's poster names its provider in a chip (§15.3); the line above it then
    // names only the author or channel, so the provider is not said twice.
    val posterNamesProvider =
        (card.video as? FfiCardVideo.Provider)?.player != null && !cardProvider.isNullOrBlank()
    val title = card.title
    val label = card.spokenName()
    val descriptionStyle = MaterialTheme.typography.bodySmall
    // Two lines on today's card, three on an article's: the SDK's count.
    val descriptionLines = card.bodyLines.toInt()
    Row(
        Modifier.fillMaxWidth()
            // The 2 dp rule, drawn behind: the card's height is its parts', media included.
            .drawBehind { drawRect(rule, size = Size(2.dp.toPx(), size.height)) }
            .testTag("link-card-${card.embedId}")
            .semantics(mergeDescendants = false) { contentDescription = label }
            .combinedClickable(onClick = {}, onLongClick = onActions)
    ) {
        BoxWithConstraints(Modifier.padding(start = CARD_INSET).weight(1f)) {
            val bodyCut = measureCut(card.description, descriptionStyle, descriptionLines, maxWidth)
            val open = preview.offer(bodyCut?.clipped == true, quoteClipped = false)
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                if (posterNamesProvider)
                    cardAuthor?.let {
                        Text(
                            it,
                            style = PapoTheme.look.type.small,
                            color = PapoTheme.colors.textMuted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                else if (words != null)
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        LetterTile(words, rule)
                        Text(
                            words,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                if (title != null)
                    Text(
                        title,
                        // An article's headline is one step above body (§4.7).
                        style =
                            if (article) PapoTheme.look.type.title
                            else MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurface,
                        modifier =
                            if (page != null)
                                Modifier.clickable(onClickLabel = ui(R.string.open_original)) {
                                    runCatching { uriHandler.openUri(page) }
                                }
                            else Modifier,
                    )
                bodyCut?.let {
                    CardText(
                        it.text,
                        descriptionStyle,
                        MaterialTheme.colorScheme.onSurfaceVariant,
                        lines = descriptionLines,
                        ellipsis = it.ellipsis,
                        onOpen = open,
                        onActions = onActions,
                    )
                }
                if (open != null) ReadMore(null, open)
                if (card.fields.isNotEmpty()) CardFields(card.fields, whole = false)
                media(rule)
                card.footer?.let {
                    Text(
                        it,
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
}

/** Contrast a card's rule holds on the message list (design §15.1). */
private const val CARD_RULE_CONTRAST = 3.0

/**
 * A card's rule in its embed's [colour]: its hue kept, its lightness moved toward the text until it
 * holds 3:1 on [surface]. A colour that already does keeps its lightness.
 */
internal fun cardRule(colour: Color, surface: Color): Color {
    val background = surface.toArgb()
    val lab = DoubleArray(3)
    ColorUtils.colorToLAB(colour.toArgb(), lab)
    val surfaceLab = DoubleArray(3)
    ColorUtils.colorToLAB(background, surfaceLab)
    // Toward the text: darker on a light list, lighter on a dark one.
    val step = if (surfaceLab[0] > 50) -2.0 else 2.0
    var lightness = lab[0]
    while (true) {
        val candidate = ColorUtils.LABToColor(lightness, lab[1], lab[2])
        val next = lightness + step
        if (
            ColorUtils.calculateContrast(candidate, background) >= CARD_RULE_CONTRAST ||
                next !in 0.0..100.0
        )
            return Color(candidate)
        lightness = next
    }
}
