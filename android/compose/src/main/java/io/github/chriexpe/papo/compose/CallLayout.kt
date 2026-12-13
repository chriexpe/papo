package io.github.chriexpe.papo.compose

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Fullscreen
import androidx.compose.material.icons.outlined.FullscreenExit
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiSlotKind
import com.papo.sdk.generated.FfiVideoKind

/**
 * The tall stage's sizes (docs/design.md §17.12): a phone held upright is a tall surface. The grid
 * starts at 120, the row under a spotlight holds two tiles (papo-compose-design §7.4), and the
 * avatar row takes 32 avatars in a 40 band.
 */
private val GRID_FROM = 120.dp
private const val GRID_COLUMNS = 2
private val ROW_TILE = 132.dp
private const val ROW_PLACES = 2
private val ROW_AVATAR = 32.dp
private val AVATAR_BAND = 40.dp
private val AVATAR_GAP = 6.dp
private val GAP = 8.dp

/** Fullscreen's (the call viewer's) grid start and columns, and the column beside a spotlight. */
private val WIDE_GRID_FROM = 150.dp
private const val WIDE_COLUMNS = 3
private val BESIDE = 200.dp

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
    val spotlit = now.spotlit ?: return
    val spotlight = appCalls()?.spotlight
    // §7.6: in the grid a tap on a picture switches to the spotlight, which follows whoever
    // talks; in the spotlight a tap on another picture brings it there, pinned, and a tap on the
    // spotlit one goes back to the grid. The pin, on the spotlit picture only, holds it there or
    // lets the spotlight follow the talk again. Sideways, Full screen beside it shows it alone;
    // there a tap only brings the controls back, and the corner buttons pin or leave it.
    // Your own camera is never put in the spotlight.
    val tiles =
        TileActions(
            onTap = { placed ->
                val own = placed.person.you && placed.video?.kind == FfiVideoKind.CAMERA
                when {
                    placed.video == null -> onPerson(placed.person.userId)
                    alone -> Unit
                    now.choice == CallLayoutChoice.Automatic -> spotlight?.follow()
                    own -> Unit
                    now.choice == CallLayoutChoice.Automatic -> spotlight?.follow()
                    placed.video == spotlit -> spotlight?.automatic()
                    else -> spotlight?.pin(placed.video)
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
        val owner = call.people.firstOrNull { it.userId == spotlit.userId } ?: return
        PlacedTile(call, Placed(owner, spotlit), tiles, Modifier.fillMaxSize())
        return
    }
    BoxWithConstraints(Modifier.fillMaxSize().padding(vertical = GAP)) {
        // Your own camera takes a tile as anyone's (its mirrored preview), never the spotlight.
        val own =
            call.people
                .firstOrNull(CallPerson::you)
                ?.takeIf { call.cameraOn }
                ?.let { CallVideo(it.userId, FfiVideoKind.CAMERA) }
        val pictures = (stagePictures(call) + listOfNotNull(own)).distinct()
        val shares = pictures.any { it.kind == FfiVideoKind.SCREEN }
        // Fullscreen (a phone on its side) takes the viewer's sizes (docs/design.md §17.12).
        val columns = if (wide) WIDE_COLUMNS else GRID_COLUMNS
        val from = if (wide) WIDE_GRID_FROM else GRID_FROM
        val rowsFit = ((maxHeight - AVATAR_BAND + GAP) / (from + GAP)).toInt()
        val cells = (rowsFit * columns).coerceAtLeast(0)
        val grid =
            now.choice == CallLayoutChoice.Automatic &&
                !shares &&
                pictures.size >= 2 &&
                pictures.size <= cells
        // The grid has no spotlit picture, so no pin.
        if (grid)
            GridLayout(
                call,
                pictures,
                cells,
                columns,
                maxHeight,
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
    columns: Int,
    height: Dp,
    tiles: TileActions,
    onPerson: (String) -> Unit,
    onMore: () -> Unit,
) {
    // Everyone in it when everyone fits; otherwise cameras and whoever talks.
    val everyone = call.people.size <= cells
    val contenders = contenders(call, pictures, everyone)
    val placed = places(call, "grid", contenders, cells)
    val rest = call.people.filter { person -> placed.none { it.person.userId == person.userId } }
    val rows = (placed.size + columns - 1) / columns
    val band = if (rest.isEmpty()) 0.dp else AVATAR_BAND + GAP
    val tile = ((height - band - GAP * (rows - 1)) / rows.coerceAtLeast(1))
    Column(
        Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(GAP, Alignment.CenterVertically),
    ) {
        placed.chunked(columns).forEach { row ->
            Row(
                Modifier.fillMaxWidth().height(tile),
                horizontalArrangement = Arrangement.spacedBy(GAP),
            ) {
                row.forEach {
                    PlacedTile(call, it, tiles, Modifier.weight(1f).fillMaxSize())
                }
                repeat(columns - row.size) { Box(Modifier.weight(1f)) }
            }
        }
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
    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(GAP)) {
        PlacedTile(call, Placed(owner, spotlit), tiles, Modifier.fillMaxWidth().weight(1f))
        if (below.isNotEmpty())
            Row(
                Modifier.fillMaxWidth().height(ROW_TILE),
                horizontalArrangement = Arrangement.spacedBy(GAP),
            ) {
                below.forEach {
                    PlacedTile(call, it, tiles, Modifier.weight(1f).fillMaxSize())
                }
                if (below.size < ROW_PLACES) Box(Modifier.weight(1f))
            }
        AvatarBand(call, rest, onPerson, onMore, tiles.trailing)
    }
}

/**
 * Everyone without a tile (docs/design.md §17.12): ringed avatars in one centred line, their marks
 * in their spoken names; past what fits the last becomes "+n", which opens the people list.
 */
@Composable
private fun AvatarRow(
    call: CallImage,
    people: List<CallPerson>,
    onPerson: (String) -> Unit,
    onMore: () -> Unit,
    modifier: Modifier = Modifier,
    alignment: Alignment = Alignment.Center,
) {
    BoxWithConstraints(modifier.height(AVATAR_BAND), contentAlignment = alignment) {
        val each = ROW_AVATAR + CALL_RING * 4
        val fit = ((maxWidth + AVATAR_GAP) / (each + AVATAR_GAP)).toInt().coerceAtLeast(1)
        val room = if (people.size > fit) fit - 1 else people.size
        val shown =
            places(call, "avatars", people.map { contender(it, null, FfiSlotKind.ANYONE) }, room)
        val hidden = people.size - shown.size
        Row(
            horizontalArrangement = Arrangement.spacedBy(AVATAR_GAP),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            shown.forEach { placed ->
                val spoken = spokenPerson(placed.person)
                Box(
                    Modifier.clip(avatarShape())
                        .clickable { onPerson(placed.person.userId) }
                        .semantics { contentDescription = spoken }
                ) {
                    CallAvatar(placed.person, ROW_AVATAR)
                    if (placed.person.micOff)
                        MicOffBadge(Modifier.align(Alignment.BottomEnd).size(16.dp))
                    // A camera waiting for a tile (docs/design.md §17.12).
                    if (placed.person.cameraOn && !placed.person.you)
                        CameraBadge(Modifier.align(Alignment.TopEnd).size(16.dp))
                }
            }
            if (hidden > 0) {
                val more = ui(R.string.call_more, hidden)
                Box(
                    Modifier.size(each).clip(avatarShape()).clickable(onClick = onMore).semantics {
                        contentDescription = more
                    },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        "+$hidden",
                        style = PapoTheme.look.type.smallMedium,
                        color = PapoTheme.colors.textSecondary,
                    )
                }
            }
        }
    }
}

/**
 * The avatar row, with [trailing] (the call's buttons, sideways) at its end: the avatars then start
 * at the left and the buttons take the corner (papo-compose-design §7.6).
 */
@Composable
private fun AvatarBand(
    call: CallImage,
    people: List<CallPerson>,
    onPerson: (String) -> Unit,
    onMore: () -> Unit,
    trailing: (@Composable () -> Unit)?,
) {
    if (trailing == null) {
        if (people.isNotEmpty()) AvatarRow(call, people, onPerson, onMore, Modifier.fillMaxWidth())
        return
    }
    Row(
        Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(GAP),
    ) {
        Box(Modifier.weight(1f)) {
            if (people.isNotEmpty())
                AvatarRow(
                    call,
                    people,
                    onPerson,
                    onMore,
                    Modifier.fillMaxWidth(),
                    Alignment.CenterStart,
                )
        }
        trailing()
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
)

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
    val room = ((height - AVATAR_BAND - GAP + GAP) / (tile + GAP)).toInt().coerceAtLeast(0)
    val beside =
        places(call, "beside", contenders(others, pictures - spotlit, everyone = false), room)
    val rest = others.people.filter { person -> beside.none { it.person.userId == person.userId } }
    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(GAP)) {
        Row(Modifier.fillMaxWidth().weight(1f), horizontalArrangement = Arrangement.spacedBy(GAP)) {
            PlacedTile(call, Placed(owner, spotlit), tiles, Modifier.weight(1f).fillMaxSize())
            if (beside.isNotEmpty())
                Column(Modifier.width(BESIDE), verticalArrangement = Arrangement.spacedBy(GAP)) {
                    beside.forEach {
                        PlacedTile(call, it, tiles, Modifier.fillMaxWidth().height(tile))
                    }
                }
        }
        AvatarBand(call, rest, onPerson, onMore, tiles.trailing)
    }
}
