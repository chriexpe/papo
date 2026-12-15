// The signed-in shell (papo-compose-design §2): the four tabs, the top pill on Chats and Servers,
// the bottom bar, and what opens over them (You, a server's options, a settings page, server
// settings). Owns which of those shows; the app's state (servers, accounts, the open conversation)
// is `MainActivity`'s, passed in as [ShellState] and its callbacks.

package io.github.chriexpe.papo.compose.ui.navigation

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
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
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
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
import com.papo.sdk.generated.FfiSavedAccount
import io.github.chriexpe.papo.compose.session.AccountInboxes
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.ui.AccountConnecting
import io.github.chriexpe.papo.compose.ui.call.CallRowSlot
import io.github.chriexpe.papo.compose.ui.common.HoldTarget
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.TopPill
import io.github.chriexpe.papo.compose.ui.conversation.ConversationBadge
import io.github.chriexpe.papo.compose.ui.conversation.ConversationList
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.conversation.serverBadge
import io.github.chriexpe.papo.compose.ui.server.LocalServerIdentities
import io.github.chriexpe.papo.compose.ui.server.ServerIcon
import io.github.chriexpe.papo.compose.ui.server.ServerOptionsSheet
import io.github.chriexpe.papo.compose.ui.server.ServerSettings
import io.github.chriexpe.papo.compose.ui.server.addressLabel
import io.github.chriexpe.papo.compose.ui.server.rememberServerIdentity
import io.github.chriexpe.papo.compose.ui.settings.ClientSettings
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop

/** The bar's distance from the screen's edges (§10). */
private val EDGE = 12.dp

/** What the shell shows, from the app's state. */
internal class ShellState(
    val client: FfiClient,
    val servers: List<ShownServer>,
    /** Every saved account, each on its server; one per server is active. */
    val accounts: List<FfiSavedAccount>,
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
    onMessage: (FfiAccountId, String) -> Unit,
    onLogout: (FfiAccountId) -> Unit,
    onAddAccount: (String) -> Unit,
    onFeedback: (String) -> Unit,
    conversation: @Composable () -> Unit,
) {
    val client = state.client
    val shown = state.shown
    val scope = state.scope
    val serverId = shown.server.id
    // Each overlay names the server it was opened for, so it never reopens for another.
    var youFor by rememberSaveable { mutableStateOf<String?>(null) }
    var optionsFor by rememberSaveable { mutableStateOf<String?>(null) }
    var settingsPage by rememberSaveable { mutableStateOf<String?>(null) }
    var settingsTarget by rememberSaveable { mutableStateOf("") }
    var serverSettingsFor by rememberSaveable { mutableStateOf<String?>(null) }
    // Built once per server, whatever shows, so nothing restarts their observation.
    val identities =
        state.servers.associate { server ->
            server.server.id to key(server.server.id) { rememberServerIdentity(client, server) }
        }
    val identity = identities[serverId] ?: rememberServerIdentity(client, shown)
    val serverName = scope?.metadata?.server?.name ?: addressLabel(shown.server.address)
    val directs = rememberAllDirectMessages(state.scopes)
    val current by rememberUpdatedState(state)
    val badges by remember { derivedStateOf { tabBadges(current) } }
    // The bar grows with large text; lists keep clear of its measured height.
    var barHeight by remember { mutableStateOf(BAR_HEIGHT) }
    val density = LocalDensity.current
    val bottom =
        WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() +
            barHeight +
            EDGE * 2
    val showServers = state.servers.size >= 2
    val page = settingsPage.takeIf { scope != null }

    // Activity reads the inboxes again each time it opens; here, so a swipe back that reveals it
    // under a conversation does not.
    LaunchedEffect(tab, state.inboxes) { if (tab == AppTab.Activity) state.inboxes.reload() }
    // A conversation opened from elsewhere (a notification, a profile) closes a settings page.
    LaunchedEffect(showingConversation) { if (showingConversation) settingsPage = null }
    // Back closes what is on top (§1): the sheets close themselves; then a page, then the tab.
    BackHandler(page == null && !showingConversation && tab != AppTab.Chats) {
        onTab(AppTab.Chats)
    }
    Box(Modifier.fillMaxSize()) {
        val topPill: @Composable () -> Unit = {
            TopPill(
                shown,
                identity,
                scope,
                onServer = { optionsFor = serverId },
                onYou = { youFor = serverId },
                modifier = Modifier.statusBarsPadding().padding(horizontal = EDGE, vertical = 8.dp),
                // The call's place on these tabs (papo-compose-design §2.1, §7).
                secondRow = { CallRowSlot() },
            )
        }
        val tabsShown = page == null && (!showingConversation || revealingTabs)
        // The tab screens take the background colours' gradient (§8.2); a conversation keeps
        // the first colour, its own background.
        if (tabsShown) Box(Modifier.fillMaxSize().background(PapoTheme.colors.chrome))
        if (tabsShown)
            when (tab) {
                AppTab.Chats ->
                    if (scope != null)
                        state.conversationStates.SaveableStateProvider(
                            "${scope.account.serverId}/${scope.account.userId}/chats"
                        ) {
                            ConversationList(
                                scope,
                                header = topPill,
                                bottom = bottom,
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
                            directs,
                            state.scopes,
                            state.serverNames,
                            showServers,
                            bottom,
                            onProfile = onProfile,
                            onOpen = { account, channel -> onOpen(account, channel, "") },
                            onMessage = onMessage,
                        )
                    }
                AppTab.Activity ->
                    state.conversationStates.SaveableStateProvider("activity") {
                        ActivityTab(
                            state.inboxes,
                            state.scopes,
                            state.serverNames,
                            showServers,
                            bottom,
                            onOpen = onOpen,
                            onFailure = onFeedback,
                        )
                    }
                AppTab.Servers ->
                    state.conversationStates.SaveableStateProvider("servers") {
                        ServersTab(
                            state.servers,
                            identities,
                            state.scopes,
                            serverId,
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
            }
        if (page == null && !showingConversation && !WindowInsets.isImeVisible)
            BottomBar(
                tab,
                onSelect = onTab,
                badges = badges,
                servers =
                    state.servers.map { server ->
                        val serverIdentity = identities[server.server.id] ?: identity
                        HoldTarget(
                            server.server.id,
                            serverIdentity.name,
                            leading = {
                                ServerIcon(
                                    serverIdentity.name,
                                    serverIdentity.icon,
                                    Modifier.size(28.dp),
                                )
                            },
                            onPick = {
                                onSelectServer(server.server.id)
                                onTab(AppTab.Chats)
                            },
                        )
                    },
                modifier =
                    Modifier.align(Alignment.BottomCenter)
                        .navigationBarsPadding()
                        .padding(horizontal = EDGE)
                        .padding(bottom = EDGE)
                        .onSizeChanged { barHeight = with(density) { it.height.toDp() } },
            )
        if (page != null && scope != null)
            // Opaque: the page is a place of its own, nothing under it shows or takes taps.
            Box(
                Modifier.fillMaxSize()
                    .background(MaterialTheme.colorScheme.background)
                    .glassBackdrop(LocalHaze.current)
            ) {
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
                        youFor = serverId
                    },
                    onLogout = {
                        settingsPage = null
                        onLogout(scope.account)
                    },
                )
            }
        androidx.compose.runtime.CompositionLocalProvider(
            LocalServerIdentities provides identities,
            content = conversation,
        )
    }
    if (youFor == serverId && scope != null)
        YouSheet(
            scope,
            shown,
            serverName,
            onPage = { page, target ->
                youFor = null
                settingsTarget = target
                settingsPage = page
            },
            onDismiss = { youFor = null },
        )
    val optionsTarget = optionsFor?.let { id -> state.servers.firstOrNull { it.server.id == id } }
    if (optionsTarget != null)
        ServerOptionsSheet(
            client,
            optionsTarget,
            identities[optionsTarget.server.id] ?: identity,
            optionsTarget.account?.id?.let { state.scopes[it] },
            accounts = state.accounts.filter { it.id.serverId == optionsTarget.server.id },
            onSignOut = { account ->
                optionsFor = null
                onLogout(account)
            },
            onAddAccount = {
                optionsFor = null
                onAddAccount(optionsTarget.server.id)
            },
            onServerSettings = {
                optionsFor = null
                if (optionsTarget.server.id != serverId) onSelectServer(optionsTarget.server.id)
                serverSettingsFor = optionsTarget.server.id
            },
            onDismiss = { optionsFor = null },
        )
    if (serverSettingsFor == serverId && scope != null)
        ServerSettings(scope, identity, shown.server.address) { serverSettingsFor = null }
}

/** What each tab's badge shows (§2.2). */
private fun tabBadges(state: ShellState): Map<AppTab, TabBadge> {
    val directUnread =
        state.scopes.values.any { account ->
            account.directs.rows.items.any {
                ConversationBadge.of(account.badges(it.channelId)).unread
            }
        }
    // Servers counts what happens on the servers not shown (§2.2).
    val others =
        state.servers
            .filter { it.server.id != state.shown.server.id }
            .mapNotNull { it.account?.id?.let(state.scopes::get)?.serverBadge() }
    val serversBadge =
        when (val combined = ConversationBadge.combine(others)) {
            is ConversationBadge.Mentions -> TabBadge.Count(combined.label.orEmpty())
            ConversationBadge.Unread -> TabBadge.Dot
            ConversationBadge.Nothing -> TabBadge.None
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
