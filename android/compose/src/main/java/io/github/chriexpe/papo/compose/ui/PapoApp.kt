@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiAuth
import com.papo.sdk.generated.FfiAuthState
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiOperationValue
import dev.chrisbanes.haze.HazeState
import io.github.chriexpe.papo.compose.PapoApplication
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountInboxes
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.ClientPreferences
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.SdkOpening
import io.github.chriexpe.papo.compose.session.rememberAccountScopes
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.withDefaultScheme
import io.github.chriexpe.papo.compose.ui.call.CallCardFullscreen
import io.github.chriexpe.papo.compose.ui.call.CallNavigation
import io.github.chriexpe.papo.compose.ui.call.CallScreen
import io.github.chriexpe.papo.compose.ui.call.CallSoundSheetHost
import io.github.chriexpe.papo.compose.ui.call.CallVideoChoice
import io.github.chriexpe.papo.compose.ui.call.CallWindowHost
import io.github.chriexpe.papo.compose.ui.call.LocalCallDevices
import io.github.chriexpe.papo.compose.ui.call.LocalCallNavigation
import io.github.chriexpe.papo.compose.ui.call.LocalCallVideoChoice
import io.github.chriexpe.papo.compose.ui.call.rememberCallDevices
import io.github.chriexpe.papo.compose.ui.common.FeedbackPill
import io.github.chriexpe.papo.compose.ui.common.LocalGlass
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.LocalNetworkPermission
import io.github.chriexpe.papo.compose.ui.common.LocalOpenExternalProfile
import io.github.chriexpe.papo.compose.ui.common.LocalOpenProfile
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.rememberLocalNetworkRequest
import io.github.chriexpe.papo.compose.ui.conversation.ConversationScreen
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.MessageItem
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.messages.messageId
import io.github.chriexpe.papo.compose.ui.navigation.AccountEntry
import io.github.chriexpe.papo.compose.ui.navigation.AppShell
import io.github.chriexpe.papo.compose.ui.navigation.AppTab
import io.github.chriexpe.papo.compose.ui.navigation.AuthStep
import io.github.chriexpe.papo.compose.ui.navigation.RestoreSelection
import io.github.chriexpe.papo.compose.ui.navigation.ShellState
import io.github.chriexpe.papo.compose.ui.navigation.ShownServer
import io.github.chriexpe.papo.compose.ui.navigation.accessRequired
import io.github.chriexpe.papo.compose.ui.navigation.authFailureText
import io.github.chriexpe.papo.compose.ui.navigation.authStep
import io.github.chriexpe.papo.compose.ui.navigation.logAccountFailure
import io.github.chriexpe.papo.compose.ui.navigation.rememberAuth
import io.github.chriexpe.papo.compose.ui.navigation.rememberServerList
import io.github.chriexpe.papo.compose.ui.navigation.serverPasswordFailureText
import io.github.chriexpe.papo.compose.ui.navigation.shownServers
import io.github.chriexpe.papo.compose.ui.navigation.showsChat
import io.github.chriexpe.papo.compose.ui.navigation.signIn
import io.github.chriexpe.papo.compose.ui.navigation.stateWithLifecycle
import io.github.chriexpe.papo.compose.ui.onboarding.AccountRecovery
import io.github.chriexpe.papo.compose.ui.onboarding.AddServerForm
import io.github.chriexpe.papo.compose.ui.onboarding.Authentication
import io.github.chriexpe.papo.compose.ui.onboarding.Welcome
import io.github.chriexpe.papo.compose.ui.profile.ExternalProfileSheet
import io.github.chriexpe.papo.compose.ui.profile.UserProfileSheet
import io.github.chriexpe.papo.compose.ui.server.addressLabel
import io.github.chriexpe.papo.compose.ui.server.rememberServerIdentity
import io.github.chriexpe.papo.compose.ui.settings.ExternalLinkHost
import io.github.chriexpe.papo.compose.ui.theme.LocalMessageAppearance
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.UiDimensions
import io.github.chriexpe.papo.compose.ui.theme.grain
import io.github.chriexpe.papo.compose.ui.theme.scale
import io.github.chriexpe.papo.compose.ui.update.LocalAppUpdates
import io.github.chriexpe.papo.compose.ui.update.UpdateSheet
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

@Composable
fun PapoApp() {
    val context = LocalContext.current
    val application = context.applicationContext as PapoApplication
    val updates = application.updates
    val localeConfiguration = androidx.compose.ui.platform.LocalConfiguration.current
    LaunchedEffect(localeConfiguration) { AppLanguage.update(context) }
    val preferences = LocalContext.current.getSharedPreferences("compose-appearance", 0)
    val appearance = remember(preferences) { ClientPreferences(preferences) }
    DisposableEffect(appearance) { onDispose { appearance.close() } }
    // Text size and spacing are this device's, the same for every account (as on desktop).
    val messageAppearance = appearance.messageAppearance
    PapoTheme(appearance) {
        val haze = remember { HazeState() }
        CompositionLocalProvider(
            LocalHaze provides haze,
            LocalAppUpdates provides updates,
            LocalClientPreferences provides appearance,
            // The old Interface density now lives in Shape and type's Spacing, which `scale`
            // starts from; its own dimensions stay at Normal so it never counts twice.
            LocalUiDimensions provides UiDimensions(),
            LocalMessageAppearance provides messageAppearance,
            LocalGlass provides appearance.scale.glass,
        ) {
            ExternalLinkHost(application::offerRecovery) {
                val opening by application.sdk.opening.collectAsStateWithLifecycle()
                Box(
                    Modifier.fillMaxSize()
                        .background(MaterialTheme.colorScheme.background)
                        .grain(appearance.grain, PapoTheme.colors.dark)
                ) {
                    when (val profile = opening) {
                        is SdkOpening.Ready ->
                            CallWindowHost { PapoShell(profile.client, application) }
                        else -> {
                            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                CircularProgressIndicator()
                            }
                            if (profile is SdkOpening.Failed)
                                FeedbackPill(
                                    ui(R.string.could_not_open_server),
                                    application.sdk::retry,
                                    Modifier.align(Alignment.TopCenter)
                                        .statusBarsPadding()
                                        .padding(12.dp),
                                )
                        }
                    }
                }
                UpdateSheet(updates)
            }
        }
    }
}

/**
 * The established navigation shell over the SDK registry: Welcome until a server is saved, the
 * sign-in screen while the shown account cannot show its chats, otherwise the tabs.
 */
@Composable
private fun PapoShell(client: FfiClient, application: PapoApplication) {
    val coroutines = rememberCoroutineScope()
    var feedback by remember { mutableStateOf("") }
    val registry = rememberServerList(client) { feedback = ui(R.string.could_not_open_server) }
    PushCleanup(client, registry.list.removals.items)
    val entry = remember(client) { AccountEntry(client, coroutines) }
    RestoreSelection(entry)
    val servers = registry.list.shownServers()
    val shown =
        servers.firstOrNull { it.server.id == entry.selectedServerId } ?: servers.firstOrNull()
    LocalNetworkPermission(
        servers.map { it.server.address },
        onAllowed = application.sdk::reconnectAll,
        onDenied = { feedback = ui(R.string.local_network_permission_error) },
    )
    val localNetwork =
        rememberLocalNetworkRequest(
            onDenied = { entry.error = ui(R.string.local_network_permission_error) }
        )
    fun addServer(address: String, onAdded: () -> Unit = {}) =
        localNetwork(withDefaultScheme(address)) {
            entry.addServer(address, registry.list.servers.items, onAdded)
        }
    // A link offered before the profile opened waits in the application until now.
    val recoveryLink by application.recoveryLink.collectAsStateWithLifecycle()
    recoveryLink?.let { link ->
        AccountRecovery(link, shown?.server?.address.orEmpty(), application::consumeRecovery) {
            server,
            raw,
            password ->
            entry.resetPassword(server, raw, password, registry.list.servers.items)
        }
    }
    var adding by rememberSaveable { mutableStateOf(false) }
    // A server getting another account: its sign-in screen, over everything, until done.
    var addingAccountTo by rememberSaveable { mutableStateOf<String?>(null) }
    var tab by rememberSaveable { mutableStateOf(AppTab.Chats) }
    val setup = entry.setup
    var authRenewal by remember { mutableIntStateOf(0) }
    val auth = shown?.let { rememberAuth(client, it, authRenewal) }
    val authState = auth?.stateWithLifecycle()?.value
    val signedIn = authState?.showsChat == true
    val scopes = rememberAccountScopes(client, servers.mapNotNull { it.account?.id })
    val scope = shown?.account?.let { scopes[it.id] }
    val conversationStates = rememberSaveableStateHolder()
    // The open conversation belongs to the account it was opened from, never a later one.
    var conversationServer by rememberSaveable { mutableStateOf("") }
    var conversationUser by rememberSaveable { mutableStateOf("") }
    var conversationId by rememberSaveable { mutableStateOf("") }
    // A message to open the conversation at (a search hit); empty opens it as usual.
    var conversationFocus by rememberSaveable { mutableStateOf("") }
    val addingAccount = servers.firstOrNull { it.server.id == addingAccountTo }?.server
    val showingConversation =
        conversationId.isNotEmpty() &&
            scope != null &&
            scope.account.serverId == conversationServer &&
            scope.account.userId == conversationUser
    /**
     * Sign out as desktop does: the server ends the session (`logout`), then the SDK forgets the
     * account. The registry keeps any unresolved push cleanup visible after sign-out.
     */
    fun signOut(account: FfiAccountId) {
        tab = AppTab.Servers
        conversationId = ""
        coroutines.launch {
            runCatching { client.accountAuth(account).logout() }
            runCatching { client.removeAccount(account) }
        }
    }

    fun enterConversation(account: FfiAccountId, channelId: String, focus: String = "") {
        if (shown?.account?.id != account) entry.select(account.serverId)
        conversationFocus = focus
        conversationServer = account.serverId
        conversationUser = account.userId
        conversationId = channelId
        // Leaving the conversation returns to the tab it was opened from; the server list has
        // none of its own, so it lands on Chats.
        if (tab == AppTab.Servers) tab = AppTab.Chats
    }
    val leaveConversation: () -> Unit = { conversationId = "" }
    // Opens a direct conversation with [user] as [account], as a profile's Message does.
    fun messagePerson(account: FfiAccountId, user: String) {
        val owner = scopes[account] ?: return
        coroutines.launch {
            runCatching { owner.session.operations().openDirectConversation(user) }
                .getOrNull()
                ?.let { it.value as? FfiOperationValue.Direct }
                ?.let { enterConversation(account, it.value.id) }
        }
    }
    val callDevices = rememberCallDevices()
    val callVideoChoice = remember { CallVideoChoice() }
    val callNavigation =
        CallNavigation(
            openCall = { server, user, channel ->
                enterConversation(FfiAccountId(server, user), channel)
            },
            session = { server, user -> scopes[FfiAccountId(server, user)]?.session },
            message = { server, user, person -> messagePerson(FfiAccountId(server, user), person) },
        )
    // "You left {channel}" stays until the person moves on (docs/design.md §17.3).
    val calls = application.calls
    LaunchedEffect(tab, conversationId) { calls.forgetEnd() }
    // Each signed-in account's server name, for rows that mix accounts: the server's own name
    // once its account is open here, else its address.
    val serverNames =
        servers
            .mapNotNull { shown ->
                val account = shown.account?.id ?: return@mapNotNull null
                account to
                    (scopes[account]?.metadata?.server?.name ?: addressLabel(shown.server.address))
            }
            .toMap()
    // The notification inbox of every account. Activity's badge shows its unread count, so it
    // loads with the accounts, whenever the app comes back, and when Activity opens (the shell).
    val inboxes = remember(client) { AccountInboxes(client) }
    LaunchedEffect(inboxes, scopes.keys) { inboxes.reload() }
    LifecycleResumeEffect(inboxes) {
        val reload = coroutines.launch { inboxes.reload() }
        onPauseOrDispose { reload.cancel() }
    }
    // A tapped notification opens its message once the saved accounts are known; an account no
    // longer signed in here opens nothing.
    val notified by application.notified.collectAsStateWithLifecycle()
    LaunchedEffect(notified, registry.loaded) {
        val message = notified ?: return@LaunchedEffect
        if (!registry.loaded) return@LaunchedEffect
        application.consumeNotified()
        if (servers.any { it.account?.id == message.account })
            enterConversation(message.account, message.channelId, message.messageId)
    }
    // A person's or an app author's card, over whatever is shown.
    var profileOf by remember { mutableStateOf<Pair<FfiAccountId, String>?>(null) }
    var externalAuthor by remember { mutableStateOf<MessageItem?>(null) }
    // The list stays below an open conversation, composed only while the swipe reveals it.
    var revealingChannels by remember { mutableStateOf(false) }
    LaunchedEffect(showingConversation) { if (!showingConversation) revealingChannels = false }

    // Child dialogs, sheets and the IME consume Back first. Keep the activity alive until
    // navigation reaches the conversation list.
    BackHandler(showingConversation || adding) {
        if (adding) adding = false else leaveConversation()
    }
    Box(Modifier.fillMaxSize()) {
        if (!registry.loaded) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator()
            }
        } else if (setup != null) {
            Authentication(
                name = addressLabel(setup.address),
                address = setup.address,
                step = if (setup.owner == null) AuthStep.Credentials else AuthStep.NameServer,
                busy = entry.opening,
                error = entry.error,
                onBack = {
                    entry.abandonSetup()
                    tab = AppTab.Servers
                },
                onSwitch = { adding = true },
                onRecovery = { application.offerRecovery("") },
                onUnlock = {},
                onCreateServer = entry::createServer,
                onSignIn = entry::setupOwner,
            )
        } else if (servers.isEmpty()) {
            Welcome(
                entry.opening,
                entry.error,
                { entry.error = "" },
                { application.offerRecovery("") },
            ) {
                addServer(it)
            }
        } else if (shown != null && auth != null && !signedIn && tab == AppTab.Chats) {
            SignIn(
                client,
                shown,
                auth,
                authState,
                onBack = { tab = AppTab.Servers },
                onSwitch = { adding = true },
                onRecovery = { application.offerRecovery("") },
                onSignedIn = { authRenewal++ },
            )
        } else if (addingAccount != null) {
            AddAccount(client, addingAccount, onDone = { addingAccountTo = null }) {
                application.offerRecovery("")
            }
        } else if (shown != null) {
            CompositionLocalProvider(
                LocalAccountScope provides scope,
                LocalOpenProfile provides { id -> scope?.let { profileOf = it.account to id } },
                LocalOpenExternalProfile provides { externalAuthor = it },
                LocalCallDevices provides callDevices,
                LocalCallNavigation provides callNavigation,
                LocalCallVideoChoice provides callVideoChoice,
            ) {
                AppShell(
                    ShellState(
                        client,
                        servers,
                        registry.list.accounts.items,
                        shown,
                        scope,
                        scopes,
                        serverNames,
                        inboxes,
                        conversationStates,
                    ),
                    tab,
                    onTab = { tab = it },
                    showingConversation = showingConversation,
                    revealingTabs = revealingChannels,
                    onSelectServer = {
                        conversationId = ""
                        entry.select(it)
                    },
                    onAddServer = { adding = true },
                    onOpen = { account, channel, message ->
                        enterConversation(account, channel, message)
                    },
                    onProfile = { account, user -> profileOf = account to user },
                    onMessage = ::messagePerson,
                    onLogout = ::signOut,
                    onAddAccount = { addingAccountTo = it },
                    onFeedback = { feedback = it },
                ) {
                    if (showingConversation && scope != null)
                        ConversationRoute(
                            scope,
                            conversationId,
                            conversationFocus,
                            onBack = leaveConversation,
                            onRevealingChannels = { revealingChannels = it },
                            onOpenMessage = { channel, message ->
                                enterConversation(scope.account, channel, message)
                            },
                        )
                }
                // Over the whole conversation, when its video card goes fullscreen (§7.6).
                if (showingConversation) CallCardFullscreen()
            }
        }
        profileOf?.let { (account, id) ->
            val owner = scopes[account]
            if (owner == null) profileOf = null
            else
                UserProfileSheet(
                    owner,
                    id,
                    onDismiss = { profileOf = null },
                    onMessage = { user ->
                        profileOf = null
                        messagePerson(account, user)
                    },
                )
        }
        externalAuthor?.let { ExternalProfileSheet(it) { externalAuthor = null } }
        CallSoundSheetHost(callDevices)
        // A call's notice where no call surface shows it, as the app's other notices.
        callDevices.notice
            ?.takeIf { callDevices.noticeHosts == 0 }
            ?.let { notice ->
                FeedbackPill(
                    notice,
                    { callDevices.notice = null },
                    Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(12.dp),
                )
            }
        // On the sign-in screen the form shows its own errors; elsewhere the pill does.
        if (feedback.isNotBlank() && (signedIn || tab != AppTab.Chats))
            FeedbackPill(
                feedback,
                { feedback = "" },
                Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(12.dp),
            )
        // A first-time setup that ended (or could not start) has no form left to show its error.
        else if (entry.error.isNotBlank() && setup == null && servers.isNotEmpty() && !adding)
            FeedbackPill(
                entry.error,
                { entry.error = "" },
                Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(12.dp),
            )
    }
    if (adding)
        PapoSheet(onDismiss = { adding = false }) {
            AddServerForm(entry.opening, entry.error) { addServer(it) { adding = false } }
        }
}

/** The sign-in screen for a saved server, through that server's own authentication owner. */
@Composable
private fun SignIn(
    client: FfiClient,
    shown: ShownServer,
    auth: FfiAuth,
    state: FfiAuthState?,
    onBack: () -> Unit,
    onSwitch: () -> Unit,
    onRecovery: () -> Unit,
    onSignedIn: () -> Unit,
) {
    val identity = rememberServerIdentity(client, shown)
    val scope = rememberCoroutineScope()
    var busy by remember(auth) { mutableStateOf(false) }
    var error by remember(auth) { mutableStateOf("") }
    // A private server asks for its shared password first, as discovery said, until it accepts one.
    var unlocked by remember(auth) { mutableStateOf(false) }
    val locked =
        state == FfiAuthState.NEEDS_SERVER_PASSWORD ||
            (identity.private && !unlocked && state == FfiAuthState.SIGNED_OUT)
    fun run(step: String, action: suspend () -> Unit) {
        if (busy) return
        busy = true
        error = ""
        scope.launch {
            try {
                action()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (failure: Exception) {
                logAccountFailure(step, failure)
                if (failure.accessRequired) unlocked = false
                error =
                    if (step == "server password") serverPasswordFailureText(failure)
                    else authFailureText(failure)
            } finally {
                busy = false
            }
        }
    }
    Authentication(
        name = identity.name,
        address = shown.server.address,
        step = if (locked) AuthStep.Locked else state?.authStep() ?: AuthStep.Starting,
        busy = busy || state == FfiAuthState.SIGNING_IN,
        error = error,
        onBack = onBack,
        onSwitch = onSwitch,
        onRecovery = onRecovery,
        onUnlock = { password ->
            run("server password") {
                auth.serverLogin(password)
                unlocked = true
            }
        },
        onCreateServer = {},
        onSignIn = { username, password, register ->
            run("sign in") {
                val account = shown.account?.id
                if (state == FfiAuthState.SIGNED_OUT && account != null) {
                    // Desktop's rule: a signed-out account's own handle has no credentials left,
                    // so it signs in through the server's and checks it is the same person.
                    val server = client.auth(shown.server.id)
                    try {
                        signIn(server, username, password, register, expected = account)
                    } finally {
                        server.close()
                    }
                } else signIn(auth, username, password, register)
                onSignedIn()
            }
        },
    )
}

/**
 * Another account for [server] (papo-compose-design §2.4, Accounts on this server): the server's
 * own sign-in, which makes the new account the active one. Back or a sign-in ends it.
 */
@Composable
private fun AddAccount(
    client: FfiClient,
    server: com.papo.sdk.generated.FfiSavedServer,
    onDone: () -> Unit,
    onRecovery: () -> Unit,
) {
    val fresh = ShownServer(server, account = null)
    val auth = rememberAuth(client, fresh)
    if (auth == null) {
        // The server's sign-in could not open: nothing to show, so the screen ends.
        LaunchedEffect(Unit) { onDone() }
        return
    }
    val state by auth.stateWithLifecycle()
    BackHandler(onBack = onDone)
    SignIn(
        client,
        fresh,
        auth,
        state,
        onBack = onDone,
        onSwitch = onDone,
        onRecovery = onRecovery,
        onSignedIn = onDone,
    )
}

/** The open conversation of the account it was opened from. */
@Composable
private fun ConversationRoute(
    scope: AccountScope,
    channelId: String,
    focus: String,
    onBack: () -> Unit,
    onRevealingChannels: (Boolean) -> Unit,
    onOpenMessage: (channelId: String, messageId: String) -> Unit,
) {
    val voice =
        scope.channels.rows.items.firstOrNull { it.id == channelId }?.kind ==
            com.papo.sdk.generated.FfiChannelKind.VOICE
    key(scope, channelId, focus) {
        // A call channel opens as the call screen (papo-compose-design §7.4, §7.6).
        if (voice)
            CallScreen(
                scope,
                channelId,
                onBack,
                onRevealingChannels,
                focusMessage = focus.ifEmpty { null },
            )
        else
            ConversationScreen(
                scope,
                channelId,
                onBack,
                onRevealingChannels,
                focusMessage = focus.ifEmpty { null },
                onOpenMessage = onOpenMessage,
            )
    }
}

/** An account whose server has not confirmed it yet: say so, and offer to try again now. */
@Composable
internal fun AccountConnecting(onRetry: () -> Unit) {
    Box(Modifier.fillMaxSize().statusBarsPadding(), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            CircularProgressIndicator(Modifier.size(28.dp), strokeWidth = 2.dp)
            Text(
                ui(R.string.reconnecting),
                Modifier.padding(top = 16.dp),
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            TextButton(onClick = { runCatching(onRetry) }) { Text(ui(R.string.retry)) }
        }
    }
}
