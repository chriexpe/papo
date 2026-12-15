// A server's options (papo-compose-design §2.4), opened from the top pill's server or a Servers
// row's ⋯: the server's tile, name, people and address, then Notifications for every channel, Mark
// all as read, Server settings when any page is allowed, and Remove server last, which asks first.
// Works from the saved server alone; rows that need a signed-in account are left out without one.

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiChannelKind
import com.papo.sdk.generated.FfiChannelNotificationMode
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiSavedAccount
import com.papo.sdk.generated.FfiUpdateChannelUserSettingRequest
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ConfirmStep
import io.github.chriexpe.papo.compose.ui.common.Confirmation
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.serverPeople
import io.github.chriexpe.papo.compose.ui.conversation.backend
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ContentCopy
import io.github.chriexpe.papo.compose.ui.icons.DoneAll
import io.github.chriexpe.papo.compose.ui.icons.NotificationsNone
import io.github.chriexpe.papo.compose.ui.icons.PeopleOutline
import io.github.chriexpe.papo.compose.ui.icons.PersonAddAlt
import io.github.chriexpe.papo.compose.ui.icons.automirrored.Logout
import io.github.chriexpe.papo.compose.ui.navigation.ShownServer
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.labelId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** The step the sheet shows (§4: a row that needs more turns the sheet into its next step). */
private enum class OptionsStep {
    Main,
    Notifications,
    Accounts,
    SignOut,
    Remove,
}

@Composable
internal fun ServerOptionsSheet(
    client: FfiClient,
    shown: ShownServer,
    identity: ServerIdentity,
    scope: AccountScope?,
    accounts: List<FfiSavedAccount>,
    onSignOut: (FfiAccountId) -> Unit,
    onAddAccount: () -> Unit,
    onServerSettings: () -> Unit,
    onDismiss: () -> Unit,
) {
    var step by remember { mutableStateOf(OptionsStep.Main) }
    var leaving by remember { mutableStateOf<FfiSavedAccount?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val coroutines = rememberCoroutineScope()
    fun run(failure: Int, done: () -> Unit = {}, call: suspend () -> Unit) {
        if (busy) return
        busy = true
        error = ""
        coroutines.launch {
            try {
                call()
                done()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                error = ui(failure)
            } finally {
                busy = false
            }
        }
    }
    val title =
        when (step) {
            OptionsStep.Main -> null
            OptionsStep.Notifications -> ui(R.string.notifications)
            OptionsStep.Accounts -> ui(R.string.server_accounts)
            OptionsStep.SignOut -> ui(R.string.sign_out_of_server, identity.name)
            OptionsStep.Remove -> ui(R.string.remove_server_named, identity.name)
        }
    fun goTo(next: OptionsStep) {
        step = next
        error = ""
    }
    // Work under way finishes before the sheet can close: a half-saved set of channels or a
    // removal cut short would leave no word of it.
    PapoSheet(
        onDismiss = onDismiss,
        dismissible = !busy,
        title = title,
        onBack =
            when (step) {
                OptionsStep.Main -> null
                OptionsStep.SignOut -> ({ if (!busy) goTo(OptionsStep.Accounts) })
                else -> ({ if (!busy) goTo(OptionsStep.Main) })
            },
        rows = step == OptionsStep.Main || step == OptionsStep.Accounts,
    ) {
        when (step) {
            OptionsStep.Main -> {
                ServerCardHeader(shown, identity, scope)
                RowGroup {
                    if (scope != null) {
                        row {
                            SettingRow(
                                ui(R.string.notifications),
                                icon = Icons.Outlined.NotificationsNone,
                                end =
                                    RowEnd.Choice(sharedMode(scope)?.let { ui(it.labelId) } ?: "—"),
                                onClick = { goTo(OptionsStep.Notifications) },
                            )
                        }
                        row {
                            SettingRow(
                                ui(R.string.mark_all_as_read),
                                icon = Icons.Outlined.DoneAll,
                                onClick = {
                                    run(R.string.mark_all_read_failed, onDismiss) {
                                        scope.session.markAllRead()
                                    }
                                },
                            )
                        }
                    }
                    if (accounts.isNotEmpty())
                        row {
                            SettingRow(
                                ui(R.string.server_accounts),
                                icon = Icons.Outlined.PeopleOutline,
                                end =
                                    RowEnd.Opens(
                                        accounts.firstOrNull { it.active }?.let(::accountName)
                                    ),
                                onClick = { goTo(OptionsStep.Accounts) },
                            )
                        }
                    if (scope?.mayOpenServerSettings == true)
                        row {
                            SettingRow(
                                ui(R.string.server_settings),
                                summary = ui(R.string.server_settings_sub),
                                icon = Icons.Outlined.Settings,
                                end = RowEnd.Opens(),
                                onClick = onServerSettings,
                            )
                        }
                }
                RowGroup {
                    row {
                        SettingRow(
                            ui(R.string.remove_server),
                            danger = true,
                            onClick = { goTo(OptionsStep.Remove) },
                        )
                    }
                }
                SheetError(error)
            }
            OptionsStep.Notifications -> {
                if (scope != null)
                    SegmentedControl(
                        NOTIFY_MODES,
                        sharedMode(scope),
                        label = { ui(it.labelId) },
                        onSelect = { mode ->
                            run(R.string.notification_policy_failed) {
                                saveEveryChannel(scope, mode)
                            }
                        },
                        enabled = !busy,
                    )
                Text(
                    ui(R.string.server_notifications_every_channel),
                    Modifier.padding(horizontal = PapoTheme.look.spaceXs),
                    style = PapoTheme.look.type.small,
                    color = PapoTheme.colors.textMuted,
                )
                SheetError(error)
            }
            OptionsStep.Accounts ->
                AccountsStep(
                    accounts,
                    busy,
                    onSwitch = { account ->
                        run(R.string.account_switch_failed, onDismiss) {
                            client.setActiveAccount(shown.server.id, account.id)
                        }
                    },
                    onSignOut = { account ->
                        leaving = account
                        goTo(OptionsStep.SignOut)
                    },
                    onAdd = onAddAccount,
                )
            OptionsStep.SignOut ->
                leaving?.let { account ->
                    ConfirmStep(
                        Confirmation(
                            question = ui(R.string.sign_out_of_server, identity.name),
                            message =
                                ui(R.string.sign_out_ends_session, account.username, identity.name),
                            action = ui(R.string.sign_out_confirm),
                        ),
                        onConfirm = { onSignOut(account.id) },
                        onCancel = { goTo(OptionsStep.Accounts) },
                    )
                }
            OptionsStep.Remove ->
                ConfirmStep(
                    Confirmation(
                        question = ui(R.string.remove_server_named, identity.name),
                        message = ui(R.string.forget_server_description),
                        action = ui(R.string.remove),
                    ),
                    onConfirm = {
                        run(R.string.forget_server_failed, onDismiss) {
                            client.removeServer(shown.server.id)
                        }
                    },
                    onCancel = { goTo(OptionsStep.Main) },
                    busy = busy,
                    error = error,
                )
        }
    }
}

/** Whether at least one server settings page is allowed: else the row is left out (§2.4). */
internal val AccountScope.mayOpenServerSettings: Boolean
    get() = serverCapabilities?.let { caps -> ServerPage.entries.any { it.allowed(caps) } } == true

/** The sheet's header (§2.4): tile, name, people, and the address in mono with Copy. */
@Composable
private fun ServerCardHeader(shown: ShownServer, identity: ServerIdentity, scope: AccountScope?) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val clipboard = LocalClipboardManager.current
    var copied by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().padding(horizontal = look.spaceXs).testTag("server-options"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
    ) {
        ServerIcon(identity.name, identity.icon, Modifier.size(48.dp))
        Column(Modifier.weight(1f)) {
            Text(
                identity.name,
                style = look.type.sheetTitle,
                color = colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            scope?.let {
                Text(serverPeople(it), style = look.type.small, color = colors.textMuted)
            }
            Text(
                if (copied) ui(R.string.copied_address)
                else shown.server.address.removePrefix("https://").removePrefix("http://"),
                style = look.type.mono.copy(fontSize = look.type.small.fontSize),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        IconButton(
            onClick = {
                clipboard.setText(AnnotatedString(shown.server.address))
                copied = true
            }
        ) {
            Icon(
                Icons.Outlined.ContentCopy,
                ui(R.string.copy_server_address),
                tint = colors.textSecondary,
            )
        }
    }
}

@Composable
private fun SheetError(error: String) {
    if (error.isNotBlank())
        Text(
            error,
            Modifier.padding(horizontal = PapoTheme.look.spaceXs),
            style = PapoTheme.look.type.small,
            color = PapoTheme.colors.danger,
        )
}

internal val NOTIFY_MODES =
    listOf(
        FfiChannelNotificationMode.ALL,
        FfiChannelNotificationMode.MENTIONS,
        FfiChannelNotificationMode.OFF,
    )

internal val FfiChannelNotificationMode.labelId: Int
    get() =
        when (this) {
            FfiChannelNotificationMode.ALL -> R.string.all_messages
            FfiChannelNotificationMode.MENTIONS -> R.string.mentions_only
            FfiChannelNotificationMode.OFF -> R.string.notifications_off
        }

/** The text channels a server-wide mode covers. */
private fun AccountScope.textChannels() =
    channels.rows.items.filter { it.kind == FfiChannelKind.TEXT }

/** Every text channel's mode when they share one; null when they differ or none is known. */
private fun sharedMode(scope: AccountScope): FfiChannelNotificationMode? {
    val modes = scope.textChannels().map { it.notify }.distinct()
    return modes.singleOrNull()
}

/**
 * Sets [mode] on every text channel that does not have it yet, one call each, as the desktop's All
 * channels does: the SDK has no server-wide call. The first failure stops the rest and is reported;
 * the channels already saved keep their new mode.
 */
private suspend fun saveEveryChannel(scope: AccountScope, mode: FfiChannelNotificationMode) {
    val operations = scope.session.operations()
    for (channel in scope.textChannels().filter { it.notify != mode }) {
        operations.updateChannelSettings(
            channel.id,
            FfiUpdateChannelUserSettingRequest(mode.backend()),
        )
    }
}

/**
 * The server's accounts (§2.4; `docs/design.md` §8, Accounts): each signed in here, the active one
 * ticked. A row switches to its account; its own button signs it out; Add account is last.
 */
@Composable
private fun AccountsStep(
    accounts: List<FfiSavedAccount>,
    busy: Boolean,
    onSwitch: (FfiSavedAccount) -> Unit,
    onSignOut: (FfiSavedAccount) -> Unit,
    onAdd: () -> Unit,
) {
    val colors = PapoTheme.colors
    RowGroup {
        accounts.forEach { account ->
            row {
                SettingRow(
                    accountName(account),
                    summary = "@${account.username}",
                    onClick = { if (!busy && !account.active) onSwitch(account) },
                    trailing = {
                        if (account.active)
                            Icon(
                                Icons.Outlined.Check,
                                ui(R.string.account_active),
                                tint = colors.link,
                            )
                        IconButton(onClick = { onSignOut(account) }, enabled = !busy) {
                            Icon(
                                Icons.AutoMirrored.Outlined.Logout,
                                ui(R.string.sign_out_named, account.username),
                                tint = colors.textSecondary,
                            )
                        }
                    },
                )
            }
        }
    }
    RowGroup {
        row {
            SettingRow(
                ui(R.string.add_account),
                icon = Icons.Outlined.PersonAddAlt,
                onClick = onAdd,
            )
        }
    }
}

/** An account's name as its rows show it: the display name, else the username. */
private fun accountName(account: FfiSavedAccount): String =
    account.displayName?.takeIf { it.isNotBlank() } ?: account.username
