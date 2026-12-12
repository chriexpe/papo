// A server's options (papo-compose-design §2.4), opened from the top pill's server or a Servers
// row's ⋯: the server's tile, name, people and address, then Notifications for every channel, Mark
// all as read, Server settings when any page is allowed, and Remove server last, which asks first.
// Works from the saved server alone; rows that need a signed-in account are left out without one.

package io.github.chriexpe.papo.compose

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ContentCopy
import androidx.compose.material.icons.outlined.DoneAll
import androidx.compose.material.icons.outlined.NotificationsNone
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
import com.papo.sdk.generated.FfiChannelKind
import com.papo.sdk.generated.FfiChannelNotificationMode
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiUpdateChannelUserSettingRequest
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** The step the sheet shows (§4: a row that needs more turns the sheet into its next step). */
private enum class OptionsStep {
    Main,
    Notifications,
    Remove,
}

@Composable
internal fun ServerOptionsSheet(
    client: FfiClient,
    shown: ShownServer,
    identity: ServerIdentity,
    scope: AccountScope?,
    onServerSettings: () -> Unit,
    onDismiss: () -> Unit,
) {
    var step by remember { mutableStateOf(OptionsStep.Main) }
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
            OptionsStep.Remove -> ui(R.string.remove_server_named, identity.name)
        }
    fun goTo(next: OptionsStep) {
        step = next
        error = ""
    }
    // Work under way finishes before the sheet can close: a half-saved set of channels or a
    // removal cut short would leave no word of it.
    PapoSheet(
        onDismiss = { if (!busy) onDismiss() },
        title = title,
        onBack = if (step == OptionsStep.Main) null else ({ if (!busy) goTo(OptionsStep.Main) }),
        rows = step == OptionsStep.Main,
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

private val NOTIFY_MODES =
    listOf(
        FfiChannelNotificationMode.ALL,
        FfiChannelNotificationMode.MENTIONS,
        FfiChannelNotificationMode.OFF,
    )

private val FfiChannelNotificationMode.labelId: Int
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
