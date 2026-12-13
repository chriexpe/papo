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
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCallSlots
import com.papo.sdk.generated.FfiSlotContender
import com.papo.sdk.generated.FfiSlotKind
import com.papo.sdk.generated.FfiVideoKind
import kotlinx.coroutines.delay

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

/** One tile's content: a person, and their picture when the tile shows one. */
private data class Placed(val person: CallPerson, val video: CallVideo?)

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
) {
    val spotlit = now.spotlit ?: return
    val spotlight = appCalls()?.spotlight
    // A tap on a picture switches to the spotlight, which follows whoever talks; a tap on the
    // spotlit picture goes back to Automatic; the pin keeps one picture there (§7.6).
    val tiles =
        TileActions(
            onTap = { placed ->
                when {
                    placed.video == null -> onPerson(placed.person.userId)
                    now.choice == CallLayoutChoice.Spotlight && placed.video == spotlit ->
                        spotlight?.automatic()
                    else -> spotlight?.follow()
                }
            },
            onHold = { placed -> onPerson(placed.person.userId) },
            pin = { video ->
                TilePin(now.pinned == video) {
                    if (now.pinned == video) spotlight?.follow() else spotlight?.pin(video)
                }
            },
        )
    BoxWithConstraints(Modifier.fillMaxSize().padding(vertical = GAP)) {
        val pictures = stagePictures(call)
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
        if (grid) GridLayout(call, pictures, cells, columns, maxHeight, tiles, onPerson, onMore)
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
        if (rest.isNotEmpty()) AvatarRow(call, rest, onPerson, onMore)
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
        if (rest.isNotEmpty()) AvatarRow(call, rest, onPerson, onMore)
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
) {
    BoxWithConstraints(
        Modifier.fillMaxWidth().height(AVATAR_BAND),
        contentAlignment = Alignment.Center,
    ) {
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
 * Who contends for tiles: a picture for each of [pictures], and each person without one as a voice
 * (placed only while talking), or as anyone when [everyone] gets a tile.
 */
private fun contenders(
    call: CallImage,
    pictures: List<CallVideo>,
    everyone: Boolean,
): List<Contending> =
    call.people.flatMap { person ->
        val own = pictures.filter { it.userId == person.userId }
        if (own.isNotEmpty())
            own.map { video ->
                contender(
                    person,
                    video,
                    if (video.kind == FfiVideoKind.SCREEN) FfiSlotKind.SHARE
                    else FfiSlotKind.CAMERA,
                )
            }
        else
            listOf(contender(person, null, if (everyone) FfiSlotKind.ANYONE else FfiSlotKind.VOICE))
    }

/** One contender and what its tile shows. */
private class Contending(val slot: FfiSlotContender, val placed: Placed)

private fun contender(person: CallPerson, video: CallVideo?, kind: FfiSlotKind): Contending {
    // A stable key per person and picture, as the SDK keeps places by key.
    val key = "${person.userId}/${video?.kind}".hashCode().toLong().toULong()
    return Contending(FfiSlotContender(key, person.userId, kind, person.you), Placed(person, video))
}

/**
 * The SDK's placement of [contenders] in [room] places of one surface ([name]), redrawn when it
 * says a swap comes due. Without the running call (a preview) the first ones fill the room.
 */
@Composable
private fun places(
    call: CallImage,
    name: String,
    contenders: List<Contending>,
    room: Int,
): List<Placed> {
    val calls = appCalls()
    val slots = remember(call.target, name) { FfiCallSlots() }
    DisposableEffect(slots) { onDispose { slots.close() } }
    var due by remember { mutableIntStateOf(0) }
    val placed =
        remember(contenders.map { it.slot }, room, due, call.people) {
            calls?.place(call.target, slots, contenders.map(Contending::slot), room)
        }
    LaunchedEffect(placed?.nextChangeMs) {
        val wait = placed?.nextChangeMs ?: return@LaunchedEffect
        delay(wait.toLong())
        due++
    }
    val byKey = contenders.associateBy { it.slot.key }
    return placed?.keys?.mapNotNull { byKey[it]?.placed }
        ?: contenders.take(room).map(Contending::placed)
}

/** What touching a tile does (papo-compose-design §7.6). */
private class TileActions(
    val onTap: (Placed) -> Unit,
    val onHold: (Placed) -> Unit,
    val pin: (CallVideo) -> TilePin,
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
        pin = placed.video?.let(tiles.pin),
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
        if (rest.isNotEmpty()) AvatarRow(call, rest, onPerson, onMore)
    }
}
