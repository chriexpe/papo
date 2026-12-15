@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

// The Direct tab: every signed-in account's direct messages in one list, and the row each
// conversation draws. Opening one, and a person's profile, are the shell's.

package io.github.chriexpe.papo.compose.ui.navigation

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.papo.sdk.DirectMessageState
import com.papo.sdk.collectWhileActive
import com.papo.sdk.directMessageDeliveries
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiDirectMessageItem
import com.papo.sdk.generated.displayName
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.call.CallRowSlot
import io.github.chriexpe.papo.compose.ui.common.DensityListItem
import io.github.chriexpe.papo.compose.ui.common.EmptyState
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.SearchWell
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.userNameColor
import io.github.chriexpe.papo.compose.ui.conversation.ConversationBadge
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ChevronRight
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop

/** One direct conversation in the Direct tab, with its server's name when several are saved. */
@Composable
internal fun DirectMessageItem(
    scope: AccountScope,
    dm: FfiDirectMessageItem,
    onOpen: () -> Unit,
    onProfile: () -> Unit,
    serverName: String? = null,
) {
    val name = displayName(dm.nickname, dm.username) ?: ui(R.string.someone)
    val badge = ConversationBadge.of(scope.badges(dm.channelId))
    DensityListItem(
        headlineContent = {
            Text(
                name,
                color = userNameColor(dm.userId),
                fontWeight = if (badge.unread) FontWeight.SemiBold else FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        },
        supportingContent =
            if (!serverName.isNullOrEmpty())
                ({ Text(serverName, maxLines = 1, overflow = TextOverflow.Ellipsis) })
            else null,
        leadingContent = {
            Box(
                Modifier.size(48.dp).clickable(onClick = onProfile),
                contentAlignment = Alignment.Center,
            ) {
                CompositionLocalProvider(LocalAccountScope provides scope) {
                    UserAvatar(dm.userId, name, Modifier.size(LocalUiDimensions.current.listIcon))
                }
            }
        },
        trailingContent = {
            val label = badge.label
            if (label != null) Badge { Text(label) }
            else if (badge.unread)
                Box(Modifier.size(8.dp).background(MaterialTheme.colorScheme.primary, CircleShape))
            else Icon(Icons.Outlined.ChevronRight, null)
        },
        // Conversation options (hide, block) move with the people group.
        modifier =
            Modifier.testTag("dm-${dm.account.serverId}-${dm.account.userId}-${dm.channelId}")
                .clip(RoundedCornerShape(18.dp))
                .combinedClickable(
                    onClick = onOpen,
                    onLongClick = {},
                    onLongClickLabel = ui(R.string.conversation_options),
                ),
    )
}

/**
 * The Direct tab (papo-compose-design §2.2): every signed-in account's direct conversations in one
 * list, in the SDK's newest-activity order, under its own header pill with the search in it
 * (Christian, 2026-12-12). Each row keeps its own account; opening it uses that account, never the
 * shown one. A new conversation starts from the header's New message ([NewMessagePicker]) or from a
 * person's profile; [onMessage] opens it from the chosen account.
 */
@Composable
internal fun DirectTab(
    directs: DirectMessageState,
    scopes: Map<FfiAccountId, AccountScope>,
    serverNames: Map<FfiAccountId, String>,
    showServers: Boolean,
    bottom: Dp,
    onProfile: (FfiAccountId, String) -> Unit,
    onOpen: (FfiAccountId, String) -> Unit,
    onMessage: (FfiAccountId, String) -> Unit,
) {
    var query by rememberSaveable { mutableStateOf("") }
    var finding by rememberSaveable { mutableStateOf(false) }
    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().testTag("global-direct-messages")) {
            // While New message is grown, it covers the header in the same place.
            DirectHeader(query, Modifier.alpha(if (finding) 0f else 1f), { finding = true }) {
                query = it
            }
            val needle = query.trim()
            val rows =
                directs.rows.items.filter { dm ->
                    needle.isEmpty() ||
                        listOf(dm.nickname, dm.username, serverNames[dm.account]).any {
                            it.orEmpty().contains(needle, true)
                        }
                }
            LazyColumn(
                Modifier.weight(1f).glassBackdrop(LocalHaze.current).testTag("global-direct-list"),
                contentPadding = PaddingValues(12.dp, 8.dp, 12.dp, bottom),
            ) {
                if (rows.isEmpty())
                    item {
                        EmptyState(
                            if (query.isBlank()) ui(R.string.no_direct_messages_yet)
                            else ui(R.string.no_matching_conversations),
                            if (query.isBlank()) ui(R.string.direct_messages_empty_description)
                            else ui(R.string.search_by_nickname_username_or_server_name),
                        )
                    }
                items(
                    rows,
                    key = { "${it.account.serverId}/${it.account.userId}/${it.channelId}" },
                ) { dm ->
                    val scope = scopes[dm.account] ?: return@items
                    DirectMessageItem(
                        scope,
                        dm,
                        { onOpen(dm.account, dm.channelId) },
                        { onProfile(dm.account, dm.userId) },
                        serverName = if (showServers) serverNames[dm.account].orEmpty() else null,
                    )
                }
            }
        }
        NewMessagePicker(
            finding,
            scopes,
            serverNames,
            showServers,
            onClose = { finding = false },
            onPick = onMessage,
        )
    }
}

/**
 * Direct's header pill: its title with New message ([onNewMessage]), and the search on the well.
 */
@Composable
private fun DirectHeader(
    query: String,
    modifier: Modifier,
    onNewMessage: () -> Unit,
    onQuery: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    GlassPill(
        modifier
            .fillMaxWidth()
            .statusBarsPadding()
            .padding(horizontal = look.spaceLg, vertical = look.spaceMd),
        shape = RoundedCornerShape(look.pillCorner(54.dp)),
    ) {
        Column {
            Column(
                Modifier.padding(look.spaceSm),
                verticalArrangement = Arrangement.spacedBy(look.spaceXs),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        ui(R.string.nav_direct),
                        Modifier.weight(1f)
                            .padding(
                                start = look.spaceMd,
                                top = look.spaceSm,
                                bottom = look.spaceXs,
                            )
                            .semantics { heading() },
                        style = look.type.title,
                        color = colors.textPrimary,
                    )
                    IconButton(onNewMessage, Modifier.testTag("direct-new-message")) {
                        Icon(
                            Icons.Outlined.Edit,
                            ui(R.string.new_message),
                            tint = colors.textSecondary,
                        )
                    }
                }
                SearchWell(
                    query,
                    onQuery,
                    ui(R.string.search_names_or_servers),
                    ui(R.string.clear_direct_search),
                    fieldModifier = Modifier.testTag("direct-search"),
                    // The header pill's well (§2.1), a step shorter than a page's.
                    height = 44.dp,
                )
            }
            // The call's place on this tab (papo-compose-design §2.1).
            CallRowSlot()
        }
    }
}

/**
 * Every signed-in account's direct conversations, followed for as long as the shell shows: the
 * Direct tab reads it, so revealing or reopening the tab never starts the list over.
 */
@Composable
internal fun rememberAllDirectMessages(
    scopes: Map<FfiAccountId, AccountScope>
): DirectMessageState {
    val owner = LocalLifecycleOwner.current
    val sessions = scopes.values.map { it.session }
    val state = remember(sessions) { DirectMessageState() }
    DisposableEffect(state, owner) {
        val collection =
            directMessageDeliveries(sessions).collectWhileActive(owner, onFailure = {}) {
                state.apply(it)
            }
        onDispose {
            collection.cancel()
            state.close()
        }
    }
    return state
}
