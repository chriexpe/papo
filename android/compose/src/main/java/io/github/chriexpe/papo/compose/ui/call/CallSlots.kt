package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.papo.sdk.generated.FfiCallSlots
import com.papo.sdk.generated.FfiSlotContender
import com.papo.sdk.generated.FfiSlotKind
import com.papo.sdk.generated.FfiVideoKind
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.call.CallVideo
import io.github.chriexpe.papo.compose.session.everyone
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.key
import kotlinx.coroutines.delay

/** One tile's content: a person, and their picture when the tile shows one. */
internal data class Placed(val person: CallPerson, val video: CallVideo?)

/**
 * Who contends for tiles: a picture for each of [pictures], and each person without one as a voice
 * (placed only while talking), or as anyone when [everyone] gets a tile.
 */
internal fun contenders(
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
internal class Contending(val slot: FfiSlotContender, val placed: Placed)

internal fun contender(person: CallPerson, video: CallVideo?, kind: FfiSlotKind): Contending {
    // A stable key per person and picture, as the SDK keeps places by key.
    val key = "${person.userId}/${video?.kind}".hashCode().toLong().toULong()
    return Contending(FfiSlotContender(key, person.userId, kind, person.you), Placed(person, video))
}

/**
 * The SDK's placement of [contenders] in [room] places of one surface ([name]), redrawn when it
 * says a swap comes due. Without the running call (a preview) the first ones fill the room.
 */
@Composable
internal fun places(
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
    // Keyed on the count too, so the same delay twice still waits again.
    LaunchedEffect(placed?.nextChangeMs, due) {
        val wait = placed?.nextChangeMs ?: return@LaunchedEffect
        delay(wait.toLong())
        due++
    }
    val byKey = contenders.associateBy { it.slot.key }
    return placed?.keys?.mapNotNull { byKey[it]?.placed }
        ?: contenders.take(room).map(Contending::placed)
}
