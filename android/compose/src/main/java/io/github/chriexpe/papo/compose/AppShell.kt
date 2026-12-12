// The signed-in shell (papo-compose-design §2): the four tabs, the top pill on Chats and Servers,
// the bottom bar, and what opens over them (You, a server's options, a settings page, server
// settings). Owns which of those shows; the app's state (servers, accounts, the open conversation)
// is `MainActivity`'s, passed in as [ShellState] and its callbacks.

package io.github.chriexpe.papo.compose

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.SaveableStateHolder
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiClient
import dev.chrisbanes.haze.hazeSource

/** The bar's height and its distance from the screen's edges (§2.2, §10). */
private val BAR_HEIGHT = 60.dp
private val EDGE = 12.dp

/** What the shell shows, from the app's state. */
internal class ShellState(
    val client: FfiClient,
    val servers: List<ShownServer>,
    val shown: ShownServer,
    val scope: AccountScope?,
    val scopes: Map<FfiAccountId, AccountScope>,
    val serverNames: Map<FfiAccountId, String>,
    val inboxes: AccountInboxes,
    val conversationStates: SaveableStateHolder,
)

/**
 * The tabs and what opens over them. [conversation] draws the open conversation, when there is one,
 * above everything but the sheets; the bar hides under it and while the keyboard is up. Under an
 * open conversation the tab is composed only while the swipe back reveals it ([revealingTabs]).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun AppShell(
    state: ShellState,
    tab: AppTab,
    onTab: (AppTab) -> Unit,
    showingConversation: Boolean,
    revealingTabs: Boolean,
    onSelectServer: (String) -> Unit,
    onAddServer: () -> Unit,
    onOpen: (FfiAccountId, String, String) -> Unit,
    onProfile: (FfiAccountId, String) -> Unit,
    onLogout: (FfiAccountId) -> Unit,
    onFeedback: (String) -> Unit,
    conversation: @Composable () -> Unit,
) {
    val client = state.client
    val shown = state.shown
    val scope = state.scope
    var you by rememberSaveable { mutableStateOf(false) }
    var optionsFor by rememberSaveable { mutableStateOf<String?>(null) }
    var settingsPage by rememberSaveable { mutableStateOf<String?>(null) }
    var settingsTarget by rememberSaveable { mutableStateOf("") }
    var serverSettings by rememberSaveable { mutableStateOf(false) }
    val identity = rememberServerIdentity(client, shown)
    val serverName = scope?.metadata?.server?.name ?: addressLabel(shown.server.address)
    // The bar grows with large text; lists keep clear of its measured height.
    var barHeight by remember { mutableStateOf(BAR_HEIGHT) }
    val density = LocalDensity.current
    val bottom =
        WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() +
            barHeight +
            EDGE * 2
    val showServers = state.servers.size >= 2

    // Back closes what is on top (§1): the sheets close themselves; then a page, then the tab.
    BackHandler(settingsPage == null && !showingConversation && tab != AppTab.Chats) {
        onTab(AppTab.Chats)
    }
    Box(Modifier.fillMaxSize()) {
        val topPill: @Composable () -> Unit = {
            TopPill(
                shown,
                identity,
                scope,
                onServer = { optionsFor = shown.server.id },
                onYou = { you = true },
                modifier = Modifier.statusBarsPadding().padding(horizontal = EDGE, vertical = 8.dp),
            )
        }
        if (!showingConversation || revealingTabs)
            when (tab) {
                AppTab.Chats ->
                    if (scope != null)
                        state.conversationStates.SaveableStateProvider(
                            "${scope.account.serverId}/${scope.account.userId}/chats"
                        ) {
                            ConversationList(
                                scope,
                                header = topPill,
                                onOpen = { onOpen(scope.account, it, "") },
                                onOpenMessage = { channel, message ->
                                    onOpen(scope.account, channel, message)
                                },
                                onProfile = { onProfile(scope.account, it) },
                            )
                        }
                    else if (shown.account != null)
                        Column(Modifier.fillMaxSize()) {
                            topPill()
                            // The SDK opens an account once the server confirms it.
                            AccountConnecting { client.reconnectAccount(shown.account.id) }
                        }
                AppTab.Direct ->
                    state.conversationStates.SaveableStateProvider("direct") {
                        DirectTab(
                            state.scopes,
                            state.serverNames,
                            showServers,
                            bottom,
                            onProfile = onProfile,
                            onOpen = { account, channel -> onOpen(account, channel, "") },
                        )
                    }
                AppTab.Activity ->
                    ActivityTab(
                        state.inboxes,
                        state.scopes,
                        state.serverNames,
                        showServers,
                        bottom,
                        onOpen = onOpen,
                        onFailure = onFeedback,
                    )
                AppTab.Servers ->
                    ServersTab(
                        client,
                        state.servers,
                        state.scopes,
                        shown.server.id,
                        bottom,
                        top = topPill,
                        onSelect = {
                            onSelectServer(it)
                            onTab(AppTab.Chats)
                        },
                        onOptions = { optionsFor = it.server.id },
                        onAdd = onAddServer,
                    )
            }
        if (!showingConversation && !WindowInsets.isImeVisible)
            BottomBar(
                tab,
                onSelect = onTab,
                badges = tabBadges(state),
                servers =
                    serverTargets(state) { id ->
                        onSelectServer(id)
                        onTab(AppTab.Chats)
                    },
                modifier =
                    Modifier.align(Alignment.BottomCenter)
                        .navigationBarsPadding()
                        .padding(horizontal = EDGE)
                        .padding(bottom = EDGE)
                        .onSizeChanged { barHeight = with(density) { it.height.toDp() } },
            )
        conversation()
        settingsPage?.let { page ->
            if (scope != null)
                Box(Modifier.fillMaxSize().hazeSource(LocalHaze.current)) {
                    ClientSettings(
                        scope,
                        serverName,
                        page,
                        settingsTarget,
                        measure = { client.diskUsage() },
                        // Every signed-in account's, as desktop clears them; a partial clear is a
                        // failure the settings row reports.
                        clearMedia = { check(client.clearSignedInMediaCache()) },
                        onBack = {
                            settingsPage = null
                            you = true
                        },
                        onLogout = {
                            settingsPage = null
                            onLogout(scope.account)
                        },
                    )
                }
            else settingsPage = null
        }
    }
    if (you && scope != null)
        YouSheet(
            scope,
            shown,
            serverName,
            onPage = { page, target ->
                you = false
                settingsTarget = target
                settingsPage = page
            },
            onDismiss = { you = false },
        )
    optionsFor?.let { id ->
        val target = state.servers.firstOrNull { it.server.id == id }
        if (target == null) optionsFor = null
        else
            ServerOptionsSheet(
                client,
                target,
                rememberServerIdentity(client, target),
                target.account?.id?.let { state.scopes[it] },
                onServerSettings = {
                    optionsFor = null
                    if (target.server.id != shown.server.id) onSelectServer(target.server.id)
                    serverSettings = true
                },
                onDismiss = { optionsFor = null },
            )
    }
    if (serverSettings && scope != null)
        ServerSettings(scope, identity, shown.server.address) { serverSettings = false }
}

/** What each tab's badge shows (§2.2). */
private fun tabBadges(state: ShellState): Map<AppTab, TabBadge> {
    val directUnread =
        state.scopes.values.any { account ->
            account.directs.rows.items.any {
                ConversationBadge.of(account.badges(it.channelId)).unread
            }
        }
    val others =
        state.servers
            .filter { it.server.id != state.shown.server.id }
            .mapNotNull { it.account?.id?.let(state.scopes::get)?.serverBadge() }
    val mentions = others.filterIsInstance<ConversationBadge.Mentions>()
    val serversBadge =
        when {
            mentions.isNotEmpty() ->
                TabBadge.Count(
                    ConversationBadge.Mentions(
                            mentions.sumOf { it.count },
                            mentions.any { it.atLeast },
                        )
                        .label
                        .orEmpty()
                )
            others.any { it.unread } -> TabBadge.Dot
            else -> TabBadge.None
        }
    val unread = state.inboxes.unread
    return mapOf(
        AppTab.Direct to if (directUnread) TabBadge.Dot else TabBadge.None,
        AppTab.Activity to
            if (unread > 0) TabBadge.Count(if (unread > 99) "99+" else unread.toString())
            else TabBadge.None,
        AppTab.Servers to serversBadge,
    )
}

/** The servers the Servers tab's hold offers, each switching to its server (§2.3). */
@Composable
private fun serverTargets(state: ShellState, onPick: (String) -> Unit): List<HoldTarget> =
    state.servers.map { shown ->
        key(shown.server.id) {
            val identity = rememberServerIdentity(state.client, shown)
            HoldTarget(
                shown.server.id,
                identity.name,
                leading = { ServerIcon(identity.name, identity.icon, Modifier.size(28.dp)) },
                onPick = { onPick(shown.server.id) },
            )
        }
    }
