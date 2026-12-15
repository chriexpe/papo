// The Servers tab (papo-compose-design §2.3): every saved server, anchored to the bottom just above
// the bar so few servers sit under the thumb; the active one lit. A row switches to its server; its
// ⋯ opens the server's options; Add server is the last row. Owns the list; switching, the options
// sheet and adding are the shell's.

package io.github.chriexpe.papo.compose.ui.navigation

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAccountId
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.serverPeople
import io.github.chriexpe.papo.compose.ui.conversation.ConversationBadge
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.conversation.serverBadge
import io.github.chriexpe.papo.compose.ui.icons.MoreHoriz
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.server.ServerIcon
import io.github.chriexpe.papo.compose.ui.server.ServerIdentity
import io.github.chriexpe.papo.compose.ui.server.addressLabel
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop

/** A row's height and its tile (§2.3). */
private val ROW_HEIGHT = 68.dp
private val TILE = 44.dp

/**
 * The server list. [scopes] are the signed-in accounts, for each row's people and badge; [bottom]
 * is the room the bar takes under it.
 */
@Composable
internal fun ServersTab(
    servers: List<ShownServer>,
    identities: Map<String, ServerIdentity>,
    scopes: Map<FfiAccountId, AccountScope>,
    activeServerId: String?,
    bottom: Dp,
    top: @Composable () -> Unit,
    onSelect: (String) -> Unit,
    onOptions: (ShownServer) -> Unit,
    onAdd: () -> Unit,
) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    Column(Modifier.fillMaxSize().testTag("servers-tab")) {
        top()
        LazyColumn(
            Modifier.weight(1f).glassBackdrop(LocalHaze.current),
            // Anchored to the bottom: a few servers sit just above the bar (§2.3).
            reverseLayout = true,
            contentPadding = PaddingValues(look.spaceLg, look.spaceMd, look.spaceLg, bottom),
            verticalArrangement = Arrangement.spacedBy(look.spaceXs, Alignment.Bottom),
        ) {
            // Reversed: the first item is the lowest on screen.
            item("add") { AddServerRow(onAdd) }
            items(servers.reversed(), key = { it.server.id }) { shown ->
                val scope = shown.account?.id?.let { scopes[it] }
                ServerRow(
                    shown,
                    identities[shown.server.id],
                    scope,
                    active = shown.server.id == activeServerId,
                    onSelect = { onSelect(shown.server.id) },
                    onOptions = { onOptions(shown) },
                )
            }
            item("label") {
                Text(
                    ui(R.string.servers_yours),
                    Modifier.padding(start = look.spaceMd, bottom = look.spaceXs).semantics {
                        heading()
                    },
                    style = look.type.captionMedium,
                    color = colors.textMuted,
                )
            }
        }
    }
}

@Composable
private fun ServerRow(
    shown: ShownServer,
    known: ServerIdentity?,
    scope: AccountScope?,
    active: Boolean,
    onSelect: () -> Unit,
    onOptions: () -> Unit,
) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    val name = known?.name ?: addressLabel(shown.server.address)
    val badge = scope?.serverBadge() ?: ConversationBadge.Nothing
    Row(
        Modifier.fillMaxWidth()
            .heightIn(min = ROW_HEIGHT)
            .clip(RoundedCornerShape(look.blockOuter))
            .background(if (active) colors.surfaceSelected else colors.surfaceTile)
            .clickable(onClick = onSelect)
            .padding(start = look.spaceLg, end = look.spaceXs)
            .testTag("server-${shown.server.address}"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
    ) {
        ServerIcon(name, known?.icon, Modifier.size(TILE))
        Column(Modifier.weight(1f)) {
            Text(
                name,
                style = look.type.bodyStrong,
                color = colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                scope?.let { serverPeople(it) } ?: addressLabel(shown.server.address),
                style = look.type.small,
                color = colors.textMuted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        BadgeMark(badge)
        IconButton(
            onClick = onOptions,
            Modifier.testTag("server-actions-${shown.server.address}"),
        ) {
            Icon(
                Icons.Outlined.MoreHoriz,
                ui(R.string.server_options_named, name),
                tint = colors.textSecondary,
            )
        }
    }
}

/** A mention count, or an unread dot (§2.3). */
@Composable
internal fun BadgeMark(badge: ConversationBadge) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    val label = badge.label
    when {
        label != null ->
            Box(
                Modifier.heightIn(min = 20.dp)
                    .clip(look.pillShape)
                    .background(colors.mention)
                    .padding(horizontal = 6.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(label, style = look.type.captionStrong, color = colors.mentionOn)
            }
        badge.unread -> Box(Modifier.size(8.dp).background(colors.textPrimary, CircleShape))
    }
}

/** The last row (§2.3): a dashed tile that adds a server. */
@Composable
private fun AddServerRow(onAdd: () -> Unit) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    Row(
        Modifier.fillMaxWidth()
            .heightIn(min = ROW_HEIGHT)
            .clip(RoundedCornerShape(look.blockOuter))
            .clickable(onClick = onAdd)
            .padding(horizontal = look.spaceLg)
            .testTag("add-server"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
    ) {
        Box(
            Modifier.size(TILE).drawBehind {
                drawRoundRect(
                    colors.lineStrong,
                    cornerRadius = CornerRadius(size.minDimension * 0.32f),
                    style =
                        Stroke(
                            width = 1.5.dp.toPx(),
                            pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 6f)),
                        ),
                )
            },
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Outlined.Add, null, tint = colors.textSecondary)
        }
        Text(ui(R.string.servers_add), style = look.type.bodyMedium, color = colors.textPrimary)
    }
}
