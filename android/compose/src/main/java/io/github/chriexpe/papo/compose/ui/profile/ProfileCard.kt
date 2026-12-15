// A profile card (docs/design.md §8), as the desktop draws it: banner, picture with presence, the
// status in a bubble, name and handle. A person's sheet and an app author's sheet lead with it;
// what
// goes under it is theirs.

package io.github.chriexpe.papo.compose.ui.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiPresenceMark
import io.github.chriexpe.papo.compose.ui.common.avatarShape
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The picture's side on the card. */
private val PICTURE_SIZE = 80.dp

/** The banner's shape across the card: three wide for one tall, as on the desktop. */
private const val BANNER_ASPECT = 3f

/**
 * A profile card, as the desktop draws it (docs/design.md §8): the [banner] when there is one, 3:1
 * inside the card, with the [picture] hanging half past its bottom in a ring of the card's colour;
 * without one the picture leads. Beside it the [status] in a bubble, then the name with its [badge]
 * and the [handle]. [presence] is none for an app. [banner] and [picture] are drawn by the caller
 * into the modifier they are given.
 */
@Composable
internal fun ProfileCard(
    banner: (@Composable (Modifier) -> Unit)?,
    picture: @Composable (Modifier) -> Unit,
    presence: FfiPresenceMark?,
    name: String,
    handle: String?,
    status: String?,
    badge: (@Composable () -> Unit)? = null,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val card = colors.surfacePill
    val ring = look.spaceSm
    Column(
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(look.blockOuter))
            .background(card)
            .padding(look.spaceSm)
            .padding(bottom = look.spaceMd)
    ) {
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            // The picture's middle on the banner's bottom edge.
            val hang = maxWidth / BANNER_ASPECT - PICTURE_SIZE / 2 - ring
            if (banner != null)
                banner(
                    Modifier.fillMaxWidth()
                        .aspectRatio(BANNER_ASPECT)
                        .clip(RoundedCornerShape(look.blockOuter - look.spaceSm))
                )
            Row(
                Modifier.fillMaxWidth()
                    .padding(
                        // With a banner the ring takes its width from the inset, so the picture
                        // stays where it is without one.
                        start = if (banner != null) look.spaceMd - ring else look.spaceMd,
                        end = look.spaceMd,
                        top = if (banner != null) hang else look.spaceMd,
                    ),
                verticalAlignment = Alignment.Bottom,
                horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
            ) {
                Box {
                    val side = if (banner != null) PICTURE_SIZE + ring * 2 else PICTURE_SIZE
                    picture(
                        Modifier.size(side)
                            .then(
                                if (banner != null)
                                    // The ring takes the picture's own rounded square (§3).
                                    Modifier.border(ring, card, avatarShape()).padding(ring)
                                else Modifier
                            )
                    )
                    if (presence != null)
                        PresenceDot(presence, Modifier.align(Alignment.BottomEnd), ring = card)
                }
                if (!status.isNullOrBlank()) StatusBubble(status, Modifier.weight(1f, fill = false))
            }
        }
        Column(
            Modifier.padding(horizontal = look.spaceMd).padding(top = look.spaceSm),
            verticalArrangement = Arrangement.spacedBy(look.spaceXs),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
            ) {
                SelectionContainer(Modifier.weight(1f, fill = false)) {
                    Text(name, style = look.type.display, color = colors.textPrimary, maxLines = 1)
                }
                badge?.invoke()
            }
            if (handle != null) Text(handle, style = look.type.small, color = colors.textMuted)
        }
    }
}

/** The status, in a bubble beside the picture (docs/design.md §8). */
@Composable
private fun StatusBubble(status: String, modifier: Modifier) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    val shape = RoundedCornerShape(look.blockInner * 2)
    Text(
        status,
        modifier
            .padding(bottom = look.spaceSm)
            .clip(shape)
            .background(colors.surfaceContent)
            .border(1.dp, colors.lineSubtle, shape)
            .padding(horizontal = look.spaceMd, vertical = look.spaceSm),
        style = look.type.small,
        color = colors.textSecondary,
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
    )
}
