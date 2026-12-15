// The band under a call's pictures (docs/design.md §17.12): everyone without a tile as ringed
// avatars, and, sideways, the call's buttons at its end. Which people get tiles is CallLayout's.

package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiSlotKind
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.avatarShape
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/**
 * The avatar row, with [trailing] (the call's buttons, sideways) at its end: the avatars then start
 * at the left and the buttons take the corner (papo-compose-design §7.6).
 */
@Composable
internal fun AvatarBand(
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
        horizontalArrangement = Arrangement.spacedBy(TILE_GAP),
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
