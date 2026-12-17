// A card's pictures (papo-link-cards-design §4.1, §4.2, §3.2): the album of `docs/design.md` §14.4
// and a single lead picture with its "1 of {n}" badge. The geometry is the SDK's (`albumLayout`,
// `mediaBox`), so both clients reserve the same box before anything loads; each cell opens the
// viewer at its picture. Android draws attachments one per line, so this is its only album.

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAttachmentKind
import com.papo.sdk.generated.FfiGalleryPicture
import com.papo.sdk.generated.FfiMediaBounds
import com.papo.sdk.generated.FfiMediaSize
import com.papo.sdk.generated.FfiMediaSource
import com.papo.sdk.generated.albumLayout
import com.papo.sdk.generated.mediaBox
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.SdkMedia
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The largest box a card's media takes: the bounds `ReservedMedia` gives every picture here. */
private const val MAX_WIDTH_PT = 480f
private const val MAX_HEIGHT_PT = 360f

/** "+N" over the last cell: black at 60 % (§14.4). */
private const val MORE_SCRIM = 0.6f

/** Where a card's pictures come from: the account's relay, or nothing in a preview of the app. */
internal typealias CardMediaSource = (FfiMediaSource) -> SdkMedia?

/** The media bounds of a column [width] wide. */
private fun bounds(width: Dp) =
    FfiMediaBounds(minOf(width.value, MAX_WIDTH_PT).coerceAtLeast(1f), MAX_HEIGHT_PT)

/**
 * [pictures] as one album at the column's [width] (§14.4): two side by side, three as one tall and
 * two stacked, four two by two, five or more with "+N" over the fourth, 2 apart, `radius.card`
 * outside. One picture is its own media box. A cell opens the viewer at its picture, "+N" at the
 * fifth.
 */
@Composable
internal fun CardAlbum(
    pictures: List<FfiGalleryPicture>,
    media: CardMediaSource,
    width: Dp,
    onActions: () -> Unit,
) {
    AlbumGroup(pictures, first = 0, total = pictures.size, media, width, onActions)
}

/**
 * Every one of [pictures], for the preview: albums of up to four, 2 apart, with no "+N", so each
 * picture is there to open (the viewer shows one picture at a time).
 */
@Composable
internal fun CardAllPictures(
    pictures: List<FfiGalleryPicture>,
    media: CardMediaSource,
    width: Dp,
    onActions: () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(ALBUM_GAP)) {
        pictures.chunked(ALBUM_CELLS).forEachIndexed { group, chunk ->
            AlbumGroup(chunk, group * ALBUM_CELLS, pictures.size, media, width, onActions)
        }
    }
}

/** The most cells an album draws (§14.4) and the gap between albums. */
private const val ALBUM_CELLS = 4
private val ALBUM_GAP = 2.dp

/** [pictures] from the [first] of [total] as one album, or one picture in its own box. */
@Composable
private fun AlbumGroup(
    pictures: List<FfiGalleryPicture>,
    first: Int,
    total: Int,
    media: CardMediaSource,
    width: Dp,
    onActions: () -> Unit,
) {
    if (pictures.isEmpty()) return
    if (pictures.size == 1) {
        CardLeadPicture(pictures.first(), media, width, onActions, index = first, count = total)
        return
    }
    val bounds = bounds(width)
    val layout =
        remember(pictures.size, bounds) {
            runCatching { albumLayout(pictures.size.toUInt(), bounds) }.getOrNull()
        } ?: return
    Box(
        Modifier.size(layout.bounds.widthPt.dp, layout.bounds.heightPt.dp)
            .clip(RoundedCornerShape(PapoTheme.look.radiusCard))
    ) {
        layout.cells.forEachIndexed { index, cell ->
            Box(Modifier.offset(cell.xPt.dp, cell.yPt.dp).size(cell.widthPt.dp, cell.heightPt.dp)) {
                PictureCell(pictures[index], first + index, total, media, onActions, crop = true)
                val more = layout.more.toInt()
                if (index == layout.cells.lastIndex && more > 0)
                    MoreCell(pictures[index + 1], first + index + 1, total, more, media)
            }
        }
    }
}

/**
 * One picture in its own media box at the column's [width], sized from the server's dimensions
 * before it loads; [badge] ("1 of {n}") sits at its top right (§4.2).
 */
@Composable
internal fun CardLeadPicture(
    picture: FfiGalleryPicture,
    media: CardMediaSource,
    width: Dp,
    onActions: () -> Unit,
    index: Int = 0,
    count: Int = 1,
    badge: String? = null,
) {
    val bounds = bounds(width)
    val size = picture.picture.size
    val box =
        remember(size, bounds) {
            // A picture without dimensions takes the card picture's 1.91 : 1 (§15.1).
            val known = if (size is FfiMediaSize.Unknown) FfiMediaSize.Shape(191u, 100u) else size
            runCatching { mediaBox(known, bounds) }.getOrNull()
        } ?: return
    Box(
        Modifier.size(box.widthPt.dp, box.heightPt.dp)
            .clip(RoundedCornerShape(PapoTheme.look.radiusCard))
    ) {
        PictureCell(picture, index, count, media, onActions, crop = true)
        if (badge != null) Badge(badge, Modifier.align(Alignment.TopEnd).padding(8.dp))
    }
}

/**
 * One picture filling its cell; spoken "Picture {i} of {n}. Open in the viewer" (§3.5), with its
 * text alternative after the count when the server sent one.
 */
@Composable
private fun BoxScope.PictureCell(
    picture: FfiGalleryPicture,
    index: Int,
    count: Int,
    media: CardMediaSource,
    onActions: () -> Unit,
    crop: Boolean,
) {
    val alt = picture.altText
    val label =
        if (alt != null) ui(R.string.preview_picture_alt, index + 1, count, alt)
        else ui(R.string.preview_picture, index + 1, count)
    val source = media(picture.picture.source)
    val (width, height) = picture.picture.size.pixels()
    Box(
        Modifier.matchParentSize().background(PapoTheme.colors.surfaceHover).semantics(
            mergeDescendants = true
        ) {
            contentDescription = label
        }
    ) {
        if (source != null)
            MediaImage(
                source,
                picture.altText.orEmpty(),
                gif = picture.picture.kind == FfiAttachmentKind.GIF,
                mime = picture.picture.mime.orEmpty(),
                mediaWidth = width,
                mediaHeight = height,
                mediaSize = picture.picture.size,
                onActions = onActions,
                crop = crop,
            )
    }
}

/** "+N" over the last cell; it opens the viewer at the first picture it stands for. */
@Composable
private fun BoxScope.MoreCell(
    next: FfiGalleryPicture,
    index: Int,
    total: Int,
    more: Int,
    media: CardMediaSource,
) {
    val viewer = LocalMediaViewer.current
    // Named for the picture it opens: "Picture 5 of 7. Open in the viewer".
    val label = ui(R.string.preview_picture, index + 1, total)
    val source = media(next.picture.source)
    val (width, height) = next.picture.size.pixels()
    Box(
        Modifier.matchParentSize().background(Color.Black.copy(alpha = MORE_SCRIM)).clickable(
            enabled = source != null,
            onClickLabel = label,
        ) {
            source?.let {
                viewer(
                    ViewerMedia(
                        it.identity,
                        next.altText.orEmpty(),
                        if (next.picture.kind == FfiAttachmentKind.GIF) "gif" else "image",
                        next.picture.mime.orEmpty(),
                        width,
                        height,
                        media = it,
                    )
                )
            }
        },
        contentAlignment = Alignment.Center,
    ) {
        Text("+$more", style = PapoTheme.look.type.display, color = Color.White)
    }
}

/** The provider poster's play disc (§15.3): 48 on black at 50 %, a white play icon. */
private val PLAY_DISC = 48.dp
private const val PLAY_DISC_SCRIM = 0.5f

/** The play disc at the centre of a provider's poster; a press plays, named "Play {title}". */
@Composable
internal fun BoxScope.PosterPlayDisc(title: String, play: () -> Unit) {
    Box(
        Modifier.align(Alignment.Center)
            .size(PLAY_DISC)
            .clip(CircleShape)
            .background(Color.Black.copy(alpha = PLAY_DISC_SCRIM))
            .clickable(
                onClickLabel = ui(R.string.play_named, title),
                role = Role.Button,
                onClick = play,
            ),
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.Outlined.PlayArrow, ui(R.string.play_named, title), tint = Color.White)
    }
}

/** A small label over media: "1 of 5", a length (the badge style of §14.4). */
@Composable
internal fun Badge(text: String, modifier: Modifier = Modifier) {
    Box(
        modifier
            .height(20.dp)
            .clip(RoundedCornerShape(6.dp))
            .background(Color.Black.copy(alpha = 0.62f))
            .padding(horizontal = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = PapoTheme.look.type.caption, color = Color.White)
    }
}

/** The server's exact pixel size, or 0 × 0 when it sent a shape or nothing. */
internal fun FfiMediaSize.pixels(): Pair<Int, Int> =
    when (this) {
        is FfiMediaSize.Exact -> widthPx.toInt() to heightPx.toInt()
        else -> 0 to 0
    }
