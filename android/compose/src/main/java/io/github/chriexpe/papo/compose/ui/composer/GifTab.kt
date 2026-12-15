// The picker's GIF tab (papo-compose-design §5; `docs/design.md` §16.3): a search well with
// GIPHY's mark at its end, Favorites · Recent · Trending as a segmented control, then a two-column
// masonry, each tile as tall as its GIF. GIPHY's results, the library and the favourites are the
// SDK's; this asks for pages and draws them. What a pick does is the caller's.

package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridItemSpan
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.foundation.lazy.staggeredgrid.rememberLazyStaggeredGridState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Star
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCatalogPage
import com.papo.sdk.generated.FfiGif
import com.papo.sdk.generated.FfiMediaSource
import com.papo.sdk.generated.FfiOwnedGif
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PickerSearch
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SegmentedSize
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.StarBorder
import io.github.chriexpe.papo.compose.ui.media.MediaImage
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.server.labelId
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.labelId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** The GIF tab's lists (§16.3). */
private enum class GifList(val labelId: Int) {
    Favorites(R.string.favorites),
    Recent(R.string.picker_recent),
    Trending(R.string.picker_trending),
}

/** Searching waits for a pause in typing (§16.3). */
private const val SEARCH_PAUSE_MS = 300L

/** How near the end a page is asked for, in tiles. */
private const val PAGE_AHEAD = 6

/** A GIF's grid picture: its small rendition, else the original (desktop's rule). */
internal fun FfiGif.tileUrl(): String = previewUrl.ifEmpty { url }

/**
 * The GIF tab. Opens on Favorites when there are any, on Trending when not (§16.3). A star keeps a
 * GIF in Favorites; Favorites and Recent also hold this account's own copies of GIFs saved from
 * chat. GIPHY is asked only while Trending or a search shows. [onSearchFocus] runs when the search
 * takes the keyboard.
 */
@Composable
internal fun GifTab(
    scope: AccountScope,
    onPick: (PickedGif) -> Unit,
    modifier: Modifier = Modifier,
    onSearchFocus: () -> Unit = {},
) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    var list by rememberSaveable {
        mutableStateOf(if (scope.favoriteGifs.isEmpty()) GifList.Trending else GifList.Favorites)
    }
    var query by rememberSaveable { mutableStateOf("") }
    var results by remember { mutableStateOf<List<FfiGif>>(emptyList()) }
    var next by remember { mutableStateOf<UInt?>(null) }
    var loading by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var retry by remember { mutableIntStateOf(0) }
    // A later page that lands after the query or list changed is ignored.
    var requestEpoch by remember { mutableIntStateOf(0) }
    val searching = query.isNotBlank()
    val fromGiphy = searching || list == GifList.Trending
    val shown: List<PickedGif> =
        when {
            fromGiphy -> results.map(PickedGif::Provider)
            list == GifList.Favorites -> scope.favoriteGifs
            else -> scope.recentGifs
        }
    val favorites =
        scope.favoriteGifs.mapNotNullTo(HashSet()) { (it as? PickedGif.Provider)?.gif?.id }
    suspend fun page(offset: UInt): FfiCatalogPage =
        if (searching) scope.session.searchGifs(query.trim(), offset)
        else scope.session.trendingGifs(offset)
    LaunchedEffect(query, list, retry) {
        requestEpoch++
        failed = false
        loading = false
        next = null
        if (!fromGiphy) return@LaunchedEffect
        results = emptyList()
        loading = true
        try {
            if (searching) delay(SEARCH_PAUSE_MS)
            val first = page(0u)
            results = first.gifs
            next = first.nextOffset
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            failed = true
        } finally {
            loading = false
        }
    }
    val coroutines = rememberCoroutineScope()
    fun loadMore() {
        val offset = next ?: return
        if (loading || failed) return
        val epoch = requestEpoch
        loading = true
        coroutines.launch {
            try {
                val more = page(offset)
                if (epoch == requestEpoch) {
                    results = (results + more.gifs).distinctBy { it.id }
                    next = more.nextOffset
                }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                if (epoch == requestEpoch) failed = true
            } finally {
                if (epoch == requestEpoch) loading = false
            }
        }
    }
    val grid = rememberLazyStaggeredGridState()
    // The next page is asked for as the end comes near (§16.3).
    val nearEnd by remember {
        derivedStateOf {
            val last = grid.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: -1
            last >= grid.layoutInfo.totalItemsCount - PAGE_AHEAD
        }
    }
    LaunchedEffect(nearEnd, next, fromGiphy) { if (nearEnd && fromGiphy) loadMore() }
    Column(modifier.testTag("gif-picker")) {
        PickerSearch(
            query,
            { query = it },
            ui(R.string.picker_search_gifs),
            onFocus = onSearchFocus,
            trailing = {
                // GIPHY's mark stays while you type: its terms ask for it where its API is used.
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.width(1.dp).height(20.dp).background(colors.lineSubtle))
                    Text(
                        ui(R.string.powered_by_giphy),
                        Modifier.padding(horizontal = look.spaceMd),
                        style = look.type.caption,
                        color = colors.textMuted,
                        maxLines = 1,
                    )
                }
            },
        )
        SegmentedControl(
            GifList.entries,
            if (searching) null else list,
            label = { ui(it.labelId) },
            onSelect = {
                list = it
                query = ""
            },
            modifier = Modifier.padding(horizontal = look.spaceMd, vertical = look.spaceSm),
            size = SegmentedSize.InPill,
        )
        val note =
            when {
                failed && shown.isEmpty() -> null
                loading || shown.isNotEmpty() -> null
                searching -> ui(R.string.picker_no_gifs, query.trim())
                list == GifList.Favorites -> ui(R.string.star_a_gif_in_chat_to_keep_it_here)
                list == GifList.Recent -> ui(R.string.recent_gifs_hint)
                else -> ui(R.string.no_gifs_found_try_another_search)
            }
        if (note != null)
            Text(
                note,
                Modifier.padding(horizontal = look.spaceLg, vertical = look.spaceLg),
                style = look.type.small,
                color = colors.textMuted,
            )
        LazyVerticalStaggeredGrid(
            StaggeredGridCells.Fixed(2),
            Modifier.weight(1f).padding(horizontal = look.spaceMd),
            state = grid,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalItemSpacing = 4.dp,
        ) {
            items(shown, key = { it.key }) { choice ->
                when (choice) {
                    is PickedGif.Provider ->
                        GifTile(scope, choice.gif, favorite = choice.gif.id in favorites) {
                            onPick(choice)
                        }
                    is PickedGif.Owned -> OwnedGifTile(scope, choice.gif) { onPick(choice) }
                }
            }
            if (fromGiphy && (loading || failed))
                item(span = StaggeredGridItemSpan.FullLine) {
                    GifFoot(loading, failed, empty = shown.isEmpty()) {
                        failed = false
                        if (shown.isEmpty()) retry++ else loadMore()
                    }
                }
        }
    }
}

/** Under the grid: "Loading more" with a spinner, or GIPHY unreachable with Try again. */
@Composable
private fun GifFoot(loading: Boolean, failed: Boolean, empty: Boolean, onRetry: () -> Unit) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    Column(
        Modifier.fillMaxWidth().padding(look.spaceLg),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (failed) {
            Text(ui(R.string.picker_failed), style = look.type.small, color = colors.textMuted)
            TextButton(onClick = onRetry) { Text(ui(R.string.retry), color = colors.link) }
        } else if (loading)
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
            ) {
                CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
                if (!empty)
                    Text(
                        ui(R.string.picker_loading_more),
                        style = look.type.small,
                        color = colors.textMuted,
                    )
            }
    }
}

/** A tile's shape from its GIF's size, reserved before the picture loads; square when unknown. */
private fun tileRatio(width: UInt, height: UInt): Float =
    if (width == 0u || height == 0u) 1f
    else (width.toFloat() / height.toFloat()).coerceIn(0.5f, 2.5f)

/** One GIPHY GIF: its picture through the SDK, a press picks it, the star keeps it. */
@Composable
private fun GifTile(scope: AccountScope, gif: FfiGif, favorite: Boolean, onPick: () -> Unit) {
    val coroutines = rememberCoroutineScope()
    val ratio =
        if (gif.previewWidth > 0u) tileRatio(gif.previewWidth, gif.previewHeight)
        else tileRatio(gif.width, gif.height)
    GifFrame(
        ratio,
        label = ui(R.string.picker_gif_tile, gif.title.ifBlank { "GIF" }),
        onPick = onPick,
        picture = {
            MediaImage(
                scope.media(FfiMediaSource.External(gif.tileUrl())),
                gif.title.ifBlank { "GIF" },
                viewer = false,
                gif = true,
            )
        },
        star = {
            GifStar(favorite, if (favorite) ui(R.string.favorited) else ui(R.string.favorite)) {
                coroutines.launch { runCatching { scope.session.favoriteGif(gif, !favorite) } }
            }
        },
    )
}

/**
 * One owned GIF (a copy saved from chat): its copy through the SDK, a press picks it, the star
 * takes it out of Favorites (`favoriteOwnedGif`).
 */
@Composable
private fun OwnedGifTile(scope: AccountScope, gif: FfiOwnedGif, onPick: () -> Unit) {
    val coroutines = rememberCoroutineScope()
    GifFrame(
        tileRatio(gif.width, gif.height),
        label = ui(R.string.picker_gif_tile, gif.title.ifBlank { "GIF" }),
        onPick = onPick,
        picture = {
            MediaImage(
                scope.media(FfiMediaSource.OwnedGif(gif.id)),
                gif.title.ifBlank { "GIF" },
                viewer = false,
                gif = true,
            )
        },
        star = {
            GifStar(true, ui(R.string.remove_gif_from_favorites)) {
                coroutines.launch {
                    runCatching { scope.session.favoriteOwnedGif(gif.id, false) }
                }
            }
        },
    )
}

@Composable
private fun GifFrame(
    ratio: Float,
    label: String,
    onPick: () -> Unit,
    picture: @Composable BoxScope.() -> Unit,
    star: @Composable () -> Unit,
) {
    val look = PapoTheme.look
    Box(
        Modifier.fillMaxWidth()
            .aspectRatio(ratio)
            .clip(RoundedCornerShape(look.blockInner))
            .background(PapoTheme.colors.surfaceTile)
            .clickable(onClickLabel = label, onClick = onPick)
    ) {
        picture()
        Box(Modifier.align(Alignment.TopEnd)) { star() }
    }
}

/**
 * The star: a 24 disc of glass with the star, empty or filled in the accent (§16.4), in a 44 touch
 * target at the tile's corner. Touch has no hover, so it always shows.
 */
@Composable
private fun GifStar(on: Boolean, label: String, onClick: () -> Unit) {
    val colors = PapoTheme.colors
    Box(
        Modifier.size(44.dp).clickable(role = Role.Button, onClick = onClick).semantics {
            contentDescription = label
        },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier.size(24.dp)
                .clip(CircleShape)
                .background(colors.surfacePanel.copy(alpha = 0.72f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                if (on) Icons.Outlined.Star else Icons.Outlined.StarBorder,
                null,
                Modifier.size(14.dp),
                tint = if (on) colors.accent else colors.textSecondary,
            )
        }
    }
}
