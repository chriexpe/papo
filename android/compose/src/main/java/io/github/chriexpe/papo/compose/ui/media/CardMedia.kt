package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.graphics.ColorUtils
import com.papo.sdk.generated.FfiAttachmentKind
import com.papo.sdk.generated.FfiCardPicture
import com.papo.sdk.generated.FfiCardVideo
import com.papo.sdk.generated.FfiLinkCardView
import com.papo.sdk.generated.FfiProviderPlayer
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.ReservedMedia
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.markdownHref
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

@Composable
internal fun BoxScope.CardVisual(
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
    if (card.rowPictureCount > 0uL) {
        CardGallery(scope, card, false, onPlayer, onActions)
        return
    }
    val title = card.title.orEmpty()
    val picture = card.picture
    val provider: FfiProviderPlayer? = (card.video as? FfiCardVideo.Provider)?.player ?: card.track
    val video = card.video
    if (video is FfiCardVideo.Clip) {
        val (width, height) = video.size.pixels()
        val media = scope.media(video.source)
        ReservedMedia(width, height, fixedFallback = true, tag = "embed-${card.embedId}") {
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
            )
        }
        return
    }
    if (provider != null) {
        val (width, height) = picture?.size?.pixels() ?: (0 to 0)
        val id = "${scope.account.serverId}/${scope.account.userId}/player/${card.embedId}"
        val name = remember(provider) { provider.snapshot().name }
        var confirming by remember(id) { mutableStateOf(false) }
        if (confirming) {
            AlertDialog(
                onDismissRequest = { confirming = false },
                title = { Text(ui(R.string.play_named, name)) },
                text = { Text(ui(R.string.card_player_disclosure, name)) },
                confirmButton = {
                    TextButton(
                        onClick = {
                            confirming = false
                            onPlayer(id)
                        }
                    ) {
                        Text(ui(R.string.card_play))
                    }
                },
                dismissButton = {
                    TextButton(onClick = { confirming = false }) { Text(ui(R.string.cancel)) }
                },
            )
        }
        if (card.track != null) {
            TrackBar(
                scope,
                card,
                activePlayer == id,
                onActions,
                play = { confirming = true },
                stop = { onPlayer(null) },
            )
            return
        }
        ReservedMedia(width, height, fixedFallback = true, tag = "embed-${card.embedId}") {
            if (activePlayer == id) ProviderPlayer(provider.address(), onPlayer)
            else {
                Box(
                    Modifier.matchParentSize()
                        .combinedClickable(
                            onClickLabel =
                                if (title.isBlank())
                                    ui(R.string.provider_video_label_untitled, name)
                                else ui(R.string.provider_video_label, name, title),
                            onClick = { confirming = true },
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
                card.details.durationSeconds?.let { duration ->
                    Text(
                        clockLabel(duration),
                        Modifier.align(Alignment.BottomEnd)
                            .padding(8.dp)
                            .background(Color.Black.copy(alpha = .65f), RoundedCornerShape(8.dp))
                            .padding(horizontal = 6.dp, vertical = 2.dp),
                        color = Color.White,
                        style = MaterialTheme.typography.labelSmall,
                    )
                }
                PlayButton(title.ifBlank { name }) { confirming = true }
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
            fixedFallback = true,
            fallback = 1.91f,
            tag = "embed-${card.embedId}",
        ) {
            CardVisual(scope, title, picture, onPlayer, onActions)
        }
    }
}

/** A 12 dp tile with the first letter of [name], standing in for the favicon (design §15.2). */
@Composable
internal fun LetterTile(name: String, fill: Color, sizeDp: Int = 12) {
    val letter = name.firstOrNull { it.isLetterOrDigit() }?.uppercase().orEmpty()
    val ink =
        if (
            ColorUtils.calculateContrast(android.graphics.Color.WHITE, fill.toArgb()) >=
                ColorUtils.calculateContrast(android.graphics.Color.BLACK, fill.toArgb())
        )
            Color.White
        else Color.Black
    Box(
        Modifier.size(sizeDp.dp).clip(RoundedCornerShape((sizeDp / 4).dp)).background(fill),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            letter,
            color = ink,
            fontSize = (sizeDp * 2 / 3).sp,
            lineHeight = (sizeDp * 2 / 3).sp,
            fontWeight = FontWeight.SemiBold,
        )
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

internal fun clockLabel(seconds: UInt): String {
    val hours = seconds / 3600u
    val minutes = seconds / 60u % 60u
    val prefix =
        if (hours > 0u) hours.toString() + ":" + minutes.toString().padStart(2, '0')
        else minutes.toString()
    return prefix + ":" + (seconds % 60u).toString().padStart(2, '0')
}

/** This is the provider's poster. A local audio decoder never opens a remote track. */
@Composable
private fun TrackBar(
    scope: AccountScope,
    card: FfiLinkCardView,
    playing: Boolean,
    onActions: () -> Unit,
    play: () -> Unit,
    stop: () -> Unit,
) {
    val colors = PapoTheme.colors
    val track = card.track ?: return
    val title = card.title ?: card.provider.orEmpty()
    val shape = RoundedCornerShape(14.dp)
    val frame =
        Modifier.fillMaxWidth()
            .height(88.dp)
            .clip(shape)
            .background(colors.surfaceSidebar)
            .border(1.dp, colors.lineSubtle, shape)
    if (playing) {
        Box(frame) { ProviderPlayer(track.address()) { stop() } }
        return
    }
    val handler = LocalUriHandler.current
    val page = card.page?.address?.let { markdownHref("", it) }
    Row(
        frame.padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        card.picture?.let { picture ->
            Box(Modifier.size(56.dp).clip(RoundedCornerShape(10.dp))) {
                CardVisual(scope, title, picture, {}, onActions)
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(
                title,
                if (page == null) Modifier
                else Modifier.clickable { runCatching { handler.openUri(page) } },
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                style = MaterialTheme.typography.bodyMedium,
            )
            card.author?.let {
                Text(
                    it,
                    color = colors.textMuted,
                    style = MaterialTheme.typography.bodySmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(Modifier.weight(1f).height(2.dp).background(colors.lineStrong))
                card.details.durationSeconds?.let {
                    Text(
                        clockLabel(it),
                        fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace,
                        style = MaterialTheme.typography.labelSmall,
                        color = colors.textMuted,
                    )
                }
            }
        }
        Box(Modifier.size(44.dp)) { PlayButton(title, play) }
    }
}
