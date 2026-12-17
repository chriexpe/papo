package io.github.chriexpe.papo.compose.ui.media

import android.content.Intent
import androidx.compose.foundation.background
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.papo.sdk.generated.FfiAttachment
import com.papo.sdk.generated.FfiAttachmentKind
import com.papo.sdk.generated.FfiCardPicture
import com.papo.sdk.generated.FfiGif
import com.papo.sdk.generated.FfiLinkPreview
import com.papo.sdk.generated.FfiMediaSize
import com.papo.sdk.generated.FfiMediaSource
import com.papo.sdk.generated.FfiModeration
import com.papo.sdk.generated.FfiOwnedGifCandidate
import com.papo.sdk.generated.FfiOwnedGifSource
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.SdkMedia
import io.github.chriexpe.papo.compose.media.export
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ReservedMedia
import io.github.chriexpe.papo.compose.ui.composer.GifStar
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.Shield
import io.github.chriexpe.papo.compose.ui.icons.VisibilityOff
import io.github.chriexpe.papo.compose.ui.icons.automirrored.InsertDriveFile
import io.github.chriexpe.papo.compose.ui.icons.automirrored.OpenInNew
import io.github.chriexpe.papo.compose.ui.messages.MessageItem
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
    previews.take(MAX_PREVIEWS).forEach { preview ->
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
                LinkCard(scope, preview.card, card, activePlayer, onPlayer) {
                    onCardActions(card.embedId)
                }
            }
        }
    }
}

private const val MAX_PREVIEWS = 3

internal fun FfiMediaSize.pixels(): Pair<Int, Int> =
    when (this) {
        is FfiMediaSize.Exact -> widthPx.toInt() to heightPx.toInt()
        else -> 0 to 0
    }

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
