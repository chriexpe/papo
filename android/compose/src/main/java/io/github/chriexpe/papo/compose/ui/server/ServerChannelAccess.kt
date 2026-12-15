// Server settings › Channels › Access (`docs/design.md` §8, D11's decisions): who may read, send,
// moderate and connect in one channel, by role. While no role is listed the channel is open, and
// the page says so; each listed role has its switches, which apply at once (a permission switch is
// undone the same way, so nothing asks); Remove opens the channel to that role again. Read with
// `channelPermissions`, changed one role at a time.

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiChannelKind
import com.papo.sdk.generated.FfiChannelPermissionEntry
import com.papo.sdk.generated.FfiChannelPermissions
import com.papo.sdk.generated.FfiOperationValue
import com.papo.sdk.generated.FfiUpdateChannelPermissionsRequest
import com.papo.sdk.generated.newChannelRoleAccess
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.RemoveCircleOutline
import io.github.chriexpe.papo.compose.ui.settings.SettingsColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsError
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

@Composable
internal fun ServerChannelAccess(scope: AccountScope, calls: AdminCalls, id: String) {
    val colors = PapoTheme.colors
    var rules by remember(id) { mutableStateOf<List<FfiChannelPermissionEntry>?>(null) }
    var failed by remember(id) { mutableStateOf(false) }
    var adding by remember { mutableStateOf(false) }
    val coroutines = rememberCoroutineScope()
    // The rules as the server has them, or null when they could not be read: a failed read is
    // never shown as an open channel.
    suspend fun read(): List<FfiChannelPermissionEntry>? =
        try {
            (scope.session.operations().channelPermissions(id).value
                    as? FfiOperationValue.ChannelPermissions)
                ?.value
                ?.permissions
                .orEmpty()
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            null
        }
    suspend fun load() {
        val read = read()
        failed = read == null
        if (read != null) rules = read
    }
    LaunchedEffect(id) { load() }
    val voice = scope.channels.rows.items.firstOrNull { it.id == id }?.kind == FfiChannelKind.VOICE
    val roles = scope.roles
    val known = rules
    // The rules are read again inside the call, so every switch waits for the one before it and
    // the next change starts from what the server holds.
    fun save(roleId: String, permissions: FfiChannelPermissions) =
        calls.run(ui(R.string.channel_access_saved)) {
            scope.session
                .operations()
                .updateChannelPermissions(
                    id,
                    roleId,
                    FfiUpdateChannelPermissionsRequest(permissions),
                )
            load()
        }
    SettingsColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-channel-access")) {
        SettingsNote(ui(R.string.channel_access_description))
        if (failed)
            SettingsError(ui(R.string.couldn_t_load_channel_access)) {
                coroutines.launch { load() }
            }
        if (known == null && !failed)
            LinearProgressIndicator(
                Modifier.fillMaxWidth(),
                color = colors.accent,
                trackColor = colors.well,
            )
        else if (known != null && known.isEmpty())
            SettingsNote(ui(R.string.everyone_can_access_this_channel))
        known.orEmpty().forEach { rule ->
            val roleId = rule.roleId ?: return@forEach
            // A rule the server sent without its switches reads as all off.
            val permissions = rule.permissions ?: FfiChannelPermissions(false, false, false, false)
            val name = rule.roleName ?: roles.firstOrNull { it.id == roleId }?.name.orEmpty()
            RowGroup(label = name) {
                row {
                    SettingRow(
                        ui(R.string.read_channel),
                        end =
                            RowEnd.Switch(permissions.readChannel == true, !calls.busy) {
                                save(roleId, permissions.copy(readChannel = it))
                            },
                    )
                }
                row {
                    SettingRow(
                        ui(R.string.send_messages),
                        end =
                            RowEnd.Switch(permissions.sendMessages == true, !calls.busy) {
                                save(roleId, permissions.copy(sendMessages = it))
                            },
                    )
                }
                row {
                    SettingRow(
                        ui(R.string.delete_messages),
                        end =
                            RowEnd.Switch(permissions.deleteMessages == true, !calls.busy) {
                                save(roleId, permissions.copy(deleteMessages = it))
                            },
                    )
                }
                if (voice)
                    row {
                        SettingRow(
                            ui(R.string.connect_to_voice),
                            end =
                                RowEnd.Switch(permissions.connectVoice == true, !calls.busy) {
                                    save(roleId, permissions.copy(connectVoice = it))
                                },
                        )
                    }
                row {
                    SettingRow(
                        ui(R.string.remove_role_rule),
                        icon = Icons.Outlined.RemoveCircleOutline,
                        danger = true,
                        onClick = {
                            calls.run(ui(R.string.role_rule_removed)) {
                                scope.session.operations().removeChannelRole(id, roleId)
                                load()
                            }
                        },
                    )
                }
            }
        }
        val unused = roles.filter { role -> known.orEmpty().none { it.roleId == role.id } }
        if (known != null && unused.isNotEmpty())
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.add_a_role),
                        icon = Icons.Outlined.Add,
                        onClick = { if (!calls.busy) adding = true },
                    )
                }
            }
    }
    if (adding)
        PapoSheet(onDismiss = { adding = false }, title = ui(R.string.add_a_role), rows = true) {
            RowGroup {
                roles
                    .filter { role -> known.orEmpty().none { it.roleId == role.id } }
                    .forEach { role ->
                        row {
                            SettingRow(
                                role.name.orEmpty(),
                                onClick = {
                                    adding = false
                                    // A role being added starts from the SDK's defaults, as the
                                    // desktop's Add role does.
                                    val start = newChannelRoleAccess()
                                    save(
                                        role.id,
                                        FfiChannelPermissions(
                                            start.read,
                                            start.send,
                                            start.delete,
                                            start.voice,
                                        ),
                                    )
                                },
                            )
                        }
                    }
            }
        }
}
