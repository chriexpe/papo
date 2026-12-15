package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiVideoKind
import com.papo.sdk.generated.callTileAspect
import com.papo.sdk.generated.callTileLayout
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallLayoutChoice
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.call.CallVideo
import io.github.chriexpe.papo.compose.call.SpotlightNow
import io.github.chriexpe.papo.compose.call.stagePictures
import io.github.chriexpe.papo.compose.session.everyone
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.icons.Fullscreen
import io.github.chriexpe.papo.compose.ui.icons.FullscreenExit

/**
 * The tall stage's sizes (docs/design.md §17.12): a phone held upright is a tall surface. The grid
 * starts at 120, the row under a spotlight holds two tiles (papo-compose-design §7.4), and the
 * avatar row takes 32 avatars in a 40 band.
 */
private val GRID_FROM = 120.dp
private const val GRID_COLUMNS = 2
private val ROW_TILE = 132.dp
private const val ROW_PLACES = 2
internal val ROW_AVATAR = 32.dp
internal val AVATAR_BAND = 40.dp
internal val AVATAR_GAP = 6.dp
internal val TILE_GAP = 8.dp

/** Fullscreen's (the call viewer's) grid start and columns, and the column beside a spotlight. */
private val WIDE_GRID_FROM = 150.dp
private const val WIDE_COLUMNS = 3
private val BESIDE = 200.dp

/**
 * Your own pictures in [call], which take tiles as anyone's, even with no one else's on (Christian,
 * 2026-12-14), and are never spotlit: your camera (its mirrored preview) and your share (its card,
 * docs/design.md §17.2).
 */
internal fun yourPictures(call: CallImage): List<CallVideo> {
    val you = call.people.firstOrNull(CallPerson::you) ?: return emptyList()
    return listOfNotNull(
        CallVideo(you.userId, FfiVideoKind.CAMERA).takeIf { call.cameraOn },
        CallVideo(you.userId, FfiVideoKind.SCREEN).takeIf { call.share != null },
    )
}

/**
 * The call with pictures, at any size (docs/design.md §17.12): tiles go to video. Several cameras
 * and no share make a grid while it fits (everyone in it when everyone fits); otherwise the
 * [spotlit] picture with a row of two under it. Someone talking with the camera off takes a spare
 * tile; everyone else is in the avatar row, "+n" past what fits opening the people list. Who fills
 * each place is the SDK's slot rule, as on the desktop.
 */
@Composable
internal fun CallVideoLayout(
    call: CallImage,
    now: SpotlightNow,
    onPerson: (String) -> Unit,
    onMore: () -> Unit,
    wide: Boolean = false,
    alone: Boolean = false,
    onAlone: (() -> Unit)? = null,
    chrome: Boolean = true,
    trailing: (@Composable () -> Unit)? = null,
) {
    // None when only your own pictures show: they are never spotlit, so they take the grid.
    val spotlit = now.spotlit
    val spotlight = appCalls()?.spotlight
    // §7.6 (Christian, 2026-12-13): a tap on a picture switches between the grid and the
    // spotlight, which starts on the tapped picture and then follows whoever talks. Pinning and
    // Full screen are their own buttons, on the spotlit picture only; in Full screen a tap only
    // brings the controls back. Your own camera is never put in the spotlight.
    var showingGrid = false
    val tiles =
        TileActions(
            onTap = { placed ->
                val video = placed.video
                // Neither your camera nor your share.
                val own = placed.person.you
                when {
                    video == null -> onPerson(placed.person.userId)
                    alone -> Unit
                    showingGrid -> spotlight?.spotlightFrom(video.takeUnless { own })
                    else -> spotlight?.grid()
                }
            },
            onHold = { placed -> onPerson(placed.person.userId) },
            chrome = chrome,
            trailing = trailing,
            corner = { video ->
                if (video != spotlit) null
                else {
                    {
                        if (onAlone != null)
                            TileButton(
                                if (alone) Icons.Outlined.FullscreenExit
                                else Icons.Outlined.Fullscreen,
                                ui(
                                    if (alone) R.string.call_exit_full_screen
                                    else R.string.call_full_screen
                                ),
                                on = alone,
                                onClick = onAlone,
                            )
                        PinButton(
                            TilePin(now.pinned == video) {
                                if (now.pinned == video) spotlight?.unpin()
                                else spotlight?.pin(video)
                            }
                        )
                    }
                }
            },
        )
    if (alone) {
        // The picture alone, filling the screen (§7.6).
        val shown = spotlit ?: return
        val owner = call.people.firstOrNull { it.userId == shown.userId } ?: return
        TileRows(call, listOf(Placed(owner, shown)), tiles, Modifier.fillMaxSize())
        return
    }
    BoxWithConstraints(Modifier.fillMaxSize().padding(vertical = TILE_GAP)) {
        val theirs = stagePictures(call)
        val pictures = (theirs + yourPictures(call)).distinct()
        // Only someone else's share takes the spotlight by itself.
        val shares = theirs.any { it.kind == FfiVideoKind.SCREEN }
        // Fullscreen (a phone on its side) takes the viewer's sizes (docs/design.md §17.12).
        val columns = if (wide) WIDE_COLUMNS else GRID_COLUMNS
        val from = if (wide) WIDE_GRID_FROM else GRID_FROM
        val rowsFit = ((maxHeight - tiles.band + TILE_GAP) / (from + TILE_GAP)).toInt()
        val cells = (rowsFit * columns).coerceAtLeast(0)
        val grid =
            spotlit == null ||
                pictures.size >= 2 &&
                    when (now.choice) {
                        CallLayoutChoice.Grid -> true
                        CallLayoutChoice.Spotlight -> false
                        CallLayoutChoice.Automatic -> !shares && pictures.size <= cells
                    }
        showingGrid = grid
        // The grid has no spotlit picture, so no pin.
        if (grid || spotlit == null)
            GridLayout(
                call,
                pictures,
                cells,
                TileActions(tiles.onTap, tiles.onHold, { null }, tiles.chrome, tiles.trailing),
                onPerson,
                onMore,
            )
        else if (wide) SpotlightBeside(call, spotlit, pictures, maxHeight, tiles, onPerson, onMore)
        else SpotlightLayout(call, spotlit, pictures, tiles, onPerson, onMore)
    }
}

@Composable
private fun GridLayout(
    call: CallImage,
    pictures: List<CallVideo>,
    cells: Int,
    tiles: TileActions,
    onPerson: (String) -> Unit,
    onMore: () -> Unit,
) {
    // Everyone in it when everyone fits; otherwise cameras and whoever talks.
    val everyone = call.people.size <= cells
    val contenders = contenders(call, pictures, everyone)
    val placed = places(call, "grid", contenders, cells)
    val rest = call.people.filter { person -> placed.none { it.person.userId == person.userId } }
    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(TILE_GAP)) {
        TileRows(call, placed, tiles, Modifier.fillMaxWidth().weight(1f))
        AvatarBand(call, rest, onPerson, onMore, tiles.trailing)
    }
}

@Composable
private fun SpotlightLayout(
    call: CallImage,
    spotlit: CallVideo,
    pictures: List<CallVideo>,
    tiles: TileActions,
    onPerson: (String) -> Unit,
    onMore: () -> Unit,
) {
    val owner = call.people.firstOrNull { it.userId == spotlit.userId } ?: return
    // Someone sharing stays among the rest as themselves.
    val others =
        call.copy(
            people =
                call.people.filter {
                    spotlit.kind == FfiVideoKind.SCREEN || it.userId != spotlit.userId
                }
        )
    val contenders = contenders(others, pictures - spotlit, everyone = false)
    val below = places(call, "below", contenders, ROW_PLACES)
    val rest = others.people.filter { person -> below.none { it.person.userId == person.userId } }
    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(TILE_GAP)) {
        TileRows(call, listOf(Placed(owner, spotlit)), tiles, Modifier.fillMaxWidth().weight(1f))
        if (below.isNotEmpty())
            TileRows(call, below, tiles, Modifier.fillMaxWidth().height(ROW_TILE))
        AvatarBand(call, rest, onPerson, onMore, tiles.trailing)
    }
}

/**
 * [placed] at their pictures' shapes, in rows as large as this room allows (docs/design.md §17.2,
 * the SDK's call tile layout, shared with the desktop): a tile with no picture, or none shown yet,
 * is square. Which people get tiles is the caller's.
 */
@Composable
private fun TileRows(
    call: CallImage,
    placed: List<Placed>,
    tiles: TileActions,
    modifier: Modifier = Modifier,
) {
    val videos = appCalls()?.videos
    BoxWithConstraints(modifier) {
        val aspects = placed.map { tile -> callTileAspect(tile.video?.let { videos?.shapeOf(it) }) }
        val layout =
            remember(aspects, maxWidth, maxHeight) {
                callTileLayout(aspects, maxWidth.value, maxHeight.value, TILE_GAP.value)
            }
        placed.forEachIndexed { index, tile ->
            val place = layout.places.getOrNull(index) ?: return@forEachIndexed
            // Keyed by whose picture it is, so a tile moving to another place keeps its surface.
            key(tile.person.userId, tile.video) {
                PlacedTile(
                    call,
                    tile,
                    tiles,
                    Modifier.offset(place.x.dp, place.y.dp).size(place.width.dp, place.height.dp),
                )
            }
        }
    }
}

/** What touching a tile does (papo-compose-design §7.6), and what the layout carries with it. */
private class TileActions(
    val onTap: (Placed) -> Unit,
    val onHold: (Placed) -> Unit,
    /** What sits in a picture's corner: the spotlit one's buttons, nothing on the others. */
    val corner: (CallVideo) -> (@Composable () -> Unit)?,
    /** Whether names and corner buttons show (Full screen fades them with its controls). */
    val chrome: Boolean = true,
    /** What ends the avatar band: the call's buttons, sideways. */
    val trailing: (@Composable () -> Unit)? = null,
) {
    /** The avatar band's height: the buttons' pill when it carries them, else the avatars'. */
    val band: Dp
        get() = if (trailing != null) maxOf(AVATAR_BAND, CORNER_PILL) else AVATAR_BAND
}

@Composable
private fun PlacedTile(call: CallImage, placed: Placed, tiles: TileActions, modifier: Modifier) {
    CallTile(
        call,
        placed.person,
        placed.video,
        onTap = { tiles.onTap(placed) },
        onHold = { tiles.onHold(placed) },
        modifier = modifier,
        corner = placed.video?.takeIf { tiles.chrome }?.let(tiles.corner),
        chrome = tiles.chrome,
    )
}

/**
 * The spotlight on a wide screen (docs/design.md §17.12, beside): the spotlit picture, the other
 * tiles in a column at its right as many as fit at 16 : 9, the avatar row under both.
 */
@Composable
private fun SpotlightBeside(
    call: CallImage,
    spotlit: CallVideo,
    pictures: List<CallVideo>,
    height: Dp,
    tiles: TileActions,
    onPerson: (String) -> Unit,
    onMore: () -> Unit,
) {
    val owner = call.people.firstOrNull { it.userId == spotlit.userId } ?: return
    val others =
        call.copy(
            people =
                call.people.filter {
                    spotlit.kind == FfiVideoKind.SCREEN || it.userId != spotlit.userId
                }
        )
    val tile = BESIDE * 9f / 16f
    val room = ((height - tiles.band) / (tile + TILE_GAP)).toInt().coerceAtLeast(0)
    val beside =
        places(call, "beside", contenders(others, pictures - spotlit, everyone = false), room)
    val rest = others.people.filter { person -> beside.none { it.person.userId == person.userId } }
    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(TILE_GAP)) {
        Row(
            Modifier.fillMaxWidth().weight(1f),
            horizontalArrangement = Arrangement.spacedBy(TILE_GAP),
        ) {
            TileRows(call, listOf(Placed(owner, spotlit)), tiles, Modifier.weight(1f).fillMaxSize())
            if (beside.isNotEmpty())
                TileRows(call, beside, tiles, Modifier.width(BESIDE).fillMaxHeight())
        }
        AvatarBand(call, rest, onPerson, onMore, tiles.trailing)
    }
}
