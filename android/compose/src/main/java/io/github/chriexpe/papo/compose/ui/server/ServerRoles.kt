// Server settings › Roles (`docs/design.md` §8; papo-compose-design §8.1): Create role as a row
// that
// opens a sheet, then every role with its colour and how many hold it. A role's page saves each
// setting on its own (Christian, 2026-12-12): Name in its sheet; Colour as swatches, with the
// custom
// swatch opening the colour field; the eight permissions as switches that apply at once (each is
// undone the same way); People with this role ›; and Delete, last, which asks first. The backend
// takes a role whole, so every save sends the confirmed name, colour and permissions with the one
// that changed.

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCreateRoleRequest
import com.papo.sdk.generated.FfiOperationValue
import com.papo.sdk.generated.FfiRoleDefinition
import com.papo.sdk.generated.FfiRolePermissions
import com.papo.sdk.generated.FfiRoleReplacement
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.TextSettingSheet
import io.github.chriexpe.papo.compose.ui.common.rowGroupItems
import io.github.chriexpe.papo.compose.ui.conversation.SheetLabel
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.icons.PeopleOutline
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.SettingsColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsError
import io.github.chriexpe.papo.compose.ui.settings.SettingsLazyColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.labelId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** A role name's longest length, in characters (the backend's). */
private const val ROLE_NAME_MOST = 32

/** Every permission off: a new role's. */
private val NO_PERMISSIONS =
    FfiRolePermissions(false, false, false, false, false, false, false, false)

/** A role's permissions with every bit known: one the server left out is off. */
private fun FfiRolePermissions?.complete() =
    FfiRolePermissions(
        this?.manageServer == true,
        this?.manageChannels == true,
        this?.manageRoles == true,
        this?.manageWebhooks == true,
        this?.banMembers == true,
        this?.pinMessage == true,
        this?.everyoneMessage == true,
        this?.sendAttachment == true,
    )

/** Why a role name cannot be saved, or null. */
private fun roleNameProblem(name: String): String? {
    val trimmed = name.trim()
    return ui(R.string.server_name_rule, ROLE_NAME_MOST).takeIf {
        trimmed.isEmpty() || trimmed.codePointCount(0, trimmed.length) > ROLE_NAME_MOST
    }
}

/**
 * The roles' full definitions (permissions and colour), which the role list in the SDK's
 * observations doesn't carry; read with `roles()` when a Roles page opens and after each change.
 */
@Stable
internal class RoleDefinitions(private val scope: AccountScope) {
    var roles by mutableStateOf<List<FfiRoleDefinition>?>(null)
        private set

    var failed by mutableStateOf(false)
        private set

    suspend fun reload() {
        failed = false
        roles =
            try {
                (scope.session.operations().roles().value as? FfiOperationValue.Roles)
                    ?.value
                    ?.roles
                    .orEmpty()
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                failed = true
                roles
            }
    }
}

/** How many listed people hold [roleId]. */
private fun AccountScope.holders(roleId: String) = roster.count { person ->
    person.roles.any { it.id == roleId }
}

@Composable
internal fun ServerRoleList(
    scope: AccountScope,
    calls: AdminCalls,
    definitions: RoleDefinitions,
    open: (String) -> Unit,
) {
    val roles = scope.roles
    var creating by remember { mutableStateOf(false) }
    SettingsLazyColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-roles")) {
        item {
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.create_role),
                        icon = Icons.Outlined.Add,
                        onClick = { if (!calls.busy) creating = true },
                    )
                }
            }
        }
        if (roles.isEmpty())
            item {
                SettingsNote(
                    ui(R.string.no_roles_yet_roles_control_permissions_and_nickname_colors)
                )
            }
        else item { Box(Modifier.size(PapoTheme.look.spaceSm)) }
        rowGroupItems(roles, key = { it.id }) { role ->
            SettingRow(
                role.name.orEmpty(),
                summary = administrationPeople(scope.holders(role.id)),
                leading = {
                    Box(Modifier.size(36.dp).background(roleColor(role.color), CircleShape))
                },
                end = RowEnd.Opens(),
                onClick = { open(role.id) },
            )
        }
    }
    if (creating)
        TextSettingSheet(
            title = ui(R.string.create_role),
            initial = "",
            placeholder = ui(R.string.role_name),
            onSave = { name ->
                scope.session
                    .operations()
                    .createRole(FfiCreateRoleRequest(name.trim(), null, NO_PERMISSIONS, null))
                definitions.reload()
                calls.note(ui(R.string.role_created))
            },
            onDismiss = { creating = false },
            validate = ::roleNameProblem,
        )
}

/** Which of a role's sheets is open. */
private enum class RoleSheet {
    Name,
    Colour,
    Delete,
}

@Composable
internal fun ServerRoleEditor(
    scope: AccountScope,
    calls: AdminCalls,
    definitions: RoleDefinitions,
    id: String,
    onDeleted: () -> Unit,
    openPeople: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    // Read as the page opens: another admin may have changed the role, and every save sends it
    // whole.
    LaunchedEffect(id) { definitions.reload() }
    val known = definitions.roles
    if (known == null) {
        SettingsColumn {
            if (definitions.failed) SettingsNote(ui(R.string.role_edit_requires_refresh))
            else
                LinearProgressIndicator(
                    Modifier.fillMaxWidth(),
                    color = colors.accent,
                    trackColor = colors.well,
                )
        }
        return
    }
    val role = known.firstOrNull { it.id == id }
    if (role == null) {
        SettingsColumn { SettingsNote(ui(R.string.this_role_no_longer_exists)) }
        return
    }
    val name = role.name.orEmpty()
    val color = role.color.orEmpty()
    val permissions = role.permissions.complete()
    var sheet by remember { mutableStateOf<RoleSheet?>(null) }
    val coroutines = rememberCoroutineScope()
    /** The role as confirmed, with one setting changed; read back so the page shows the result. */
    suspend fun replace(
        newName: String = name,
        newColor: String? = color.ifEmpty { null },
        newPermissions: FfiRolePermissions = permissions,
    ) {
        scope.session
            .operations()
            .updateRole(id, FfiRoleReplacement(newName, newColor, newPermissions))
        definitions.reload()
    }
    SettingsColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-role-editor")) {
        // A read that failed leaves the role as last read; saving would send that.
        if (definitions.failed)
            SettingsError(ui(R.string.role_edit_requires_refresh)) {
                coroutines.launch { definitions.reload() }
            }
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.role_name),
                    summary = name,
                    end = RowEnd.Edit,
                    target = "role-name",
                    onClick = { if (!calls.busy) sheet = RoleSheet.Name },
                )
            }
        }
        SheetLabel(ui(R.string.color))
        RoleColourRow(
            color,
            onPick = { picked ->
                if (!calls.busy) calls.run(ui(R.string.role_saved)) { replace(newColor = picked) }
            },
            onCustom = { if (!calls.busy) sheet = RoleSheet.Colour },
        )
        RowGroup(label = ui(R.string.permissions)) {
            ROLE_PERMISSIONS.forEach { permission ->
                row {
                    SettingRow(
                        ui(permission.labelId),
                        end =
                            RowEnd.Switch(permission.of(permissions), !calls.busy) { on ->
                                calls.run(ui(R.string.role_saved)) {
                                    replace(newPermissions = permission.with(permissions, on))
                                }
                            },
                        target = permission.target,
                    )
                }
            }
        }
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.people_with_this_role),
                    summary = administrationPeople(scope.holders(id)),
                    icon = Icons.Outlined.PeopleOutline,
                    end = RowEnd.Opens(),
                    onClick = { openPeople(id) },
                )
            }
        }
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.delete_role),
                    icon = Icons.Outlined.DeleteOutline,
                    danger = true,
                    target = "role-delete",
                    onClick = { if (!calls.busy) sheet = RoleSheet.Delete },
                )
            }
        }
    }
    val close = { sheet = null }
    when (sheet) {
        RoleSheet.Name ->
            TextSettingSheet(
                title = ui(R.string.role_name),
                initial = name,
                placeholder = ui(R.string.role_name),
                onSave = {
                    replace(newName = it.trim())
                    calls.note(ui(R.string.role_saved))
                },
                onDismiss = close,
                validate = ::roleNameProblem,
            )
        RoleSheet.Colour ->
            RoleColourSheet(
                color,
                onSave = {
                    replace(newColor = it)
                    calls.note(ui(R.string.role_saved))
                },
                onDismiss = close,
            )
        RoleSheet.Delete ->
            AdministrationDelete(
                ui(R.string.delete_named, name),
                ui(R.string.delete_role_confirmation),
                calls.busy,
                calls.error,
                close,
            ) {
                calls.run(
                    ui(R.string.role_deleted),
                    done = {
                        sheet = null
                        onDeleted()
                    },
                ) {
                    // The Roles list follows the SDK's roles; a role page reads them as it opens.
                    scope.session.operations().deleteRole(id)
                }
            }
        null -> {}
    }
}
