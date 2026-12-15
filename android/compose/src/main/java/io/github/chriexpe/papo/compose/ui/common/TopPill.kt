// The top pill (papo-compose-design §2.1) on Chats and Servers: the server on the left opens
// its options, your avatar on the right opens You; a call running shows as its second row.
// Owns the pill and its two targets; the sheets they open and the call row are others'.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.displayName
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ExpandMore
import io.github.chriexpe.papo.compose.ui.navigation.ShownServer
import io.github.chriexpe.papo.compose.ui.profile.PresenceDot
import io.github.chriexpe.papo.compose.ui.server.ServerIcon
import io.github.chriexpe.papo.compose.ui.server.ServerIdentity
import io.github.chriexpe.papo.compose.ui.server.administrationPeople
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.update.UpdateIndicator

/** The pill's height (§2.1), and the avatar's side in it. */
private val PILL_HEIGHT = 54.dp
private val AVATAR = 36.dp

/**
 * The top pill for [shown]'s server. [scope] is its signed-in account, when there is one: without
 * it the pill names the server and leaves out the counts and the avatar.
 */
@Composable
internal fun TopPill(
    shown: ShownServer,
    identity: ServerIdentity,
    scope: AccountScope?,
    onServer: () -> Unit,
    onYou: () -> Unit,
    modifier: Modifier = Modifier,
    secondRow: (@Composable () -> Unit)? = null,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    // Its corner is a one-row pill's, kept when the call row makes it taller.
    GlassPill(
        modifier.fillMaxWidth().testTag("top-pill"),
        shape = RoundedCornerShape(look.pillCorner(PILL_HEIGHT)),
    ) {
        Column {
            Row(
                Modifier.fillMaxWidth()
                    .heightIn(min = PILL_HEIGHT)
                    .padding(horizontal = look.spaceSm),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(
                    Modifier.weight(1f)
                        .heightIn(min = PILL_HEIGHT - look.spaceSm * 2)
                        .clip(look.insidePill(look.spaceSm))
                        .clickable(
                            role = Role.Button,
                            onClickLabel = ui(R.string.server_options_named, identity.name),
                            onClick = onServer,
                        )
                        .padding(horizontal = look.spaceSm),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
                ) {
                    UpdateIndicator {
                        ServerIcon(identity.name, identity.icon, Modifier.size(AVATAR))
                    }
                    Column(Modifier.weight(1f, fill = false)) {
                        Text(
                            identity.name,
                            style = look.type.bodyStrong,
                            color = colors.textPrimary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        scope?.let {
                            Text(
                                serverPeople(it),
                                style = look.type.caption,
                                color = colors.textMuted,
                                maxLines = 1,
                            )
                        }
                    }
                    Icon(
                        Icons.Outlined.ExpandMore,
                        null,
                        Modifier.size(18.dp),
                        tint = colors.textMuted,
                    )
                }
                if (scope != null) {
                    val me = scope.account.userId
                    val name =
                        shown.account?.let { displayName(it.displayName, it.username) }.orEmpty()
                    Box(
                        Modifier.size(44.dp)
                            .clip(look.insidePill(5.dp))
                            .clickable(role = Role.Button, onClick = onYou)
                            .testTag("you")
                            .semantics {
                                contentDescription = ui(R.string.you_profile_and_settings)
                            },
                        contentAlignment = Alignment.Center,
                    ) {
                        Box(Modifier.size(AVATAR)) {
                            UserAvatar(me, name, Modifier.size(AVATAR))
                            PresenceDot(
                                scope.presence(me),
                                Modifier.align(Alignment.BottomEnd).padding(0.dp),
                                small = true,
                            )
                        }
                    }
                }
            }
            secondRow?.invoke()
        }
    }
}

/** "{n} online · {n} people" for [scope]'s server (§13 `server.people`). */
@Composable
internal fun serverPeople(scope: AccountScope): String {
    val members = scope.members
    return ui(
        R.string.online_people,
        members.online.items.size,
        administrationPeople(
            members.unsorted.items.size + members.online.items.size + members.offline.items.size
        ),
    )
}
