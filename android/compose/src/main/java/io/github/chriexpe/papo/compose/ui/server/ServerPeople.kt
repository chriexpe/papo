// Server settings › People and a role's people (`docs/design.md` §8): the search, then the members
// with Ban and those banned with Unban; who holds a role, with a switch each. Ban asks first;
// Unban and a role switch apply at once, each undone the same way. The owner and this account
// have no Ban, as before.

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiMemberItem
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.ConfirmSheet
import io.github.chriexpe.papo.compose.ui.common.Confirmation
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.rowGroupItems
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.navigation.SettingsSearchField
import io.github.chriexpe.papo.compose.ui.settings.SettingsColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsLazyColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.holds
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.searchFold
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop

/** A person's avatar in a row. */
private val AVATAR = 36.dp

@Composable
internal fun ServerRolePeople(scope: AccountScope, calls: AdminCalls, id: String) {
    val role = scope.roles.firstOrNull { it.id == id }
    var query by rememberSaveable { mutableStateOf("") }
    if (role == null) {
        SettingsColumn { SettingsNote(ui(R.string.this_role_no_longer_exists)) }
        return
    }
    // Those who hold it first, then by name.
    val people =
        scope.roster
            .filter { searchFold("${it.name} ${it.username}").contains(searchFold(query)) }
            .sortedWith(
                compareByDescending<FfiMemberItem> { member -> member.roles.any { it.id == id } }
                    .thenBy { it.name.lowercase() }
            )
    SettingsLazyColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-role-people")) {
        item {
            SettingsSearchField(
                query,
                { query = it },
                placeholder = ui(R.string.search_people),
                clearLabel = ui(R.string.clear_settings_search),
            )
        }
        if (people.isEmpty()) item { SettingsNote(ui(R.string.no_matching_people)) }
        rowGroupItems(people, key = { it.id }, label = role.name.orEmpty()) { person ->
            val holds = person.roles.any { it.id == id }
            SettingRow(
                person.name,
                Modifier.testTag("assign-${person.id}"),
                summary =
                    "@${person.username.orEmpty()}" +
                        if (person.banned == true) " · ${ui(R.string.banned)}" else "",
                leading = { UserAvatar(person.id, person.name, Modifier.size(AVATAR)) },
                end =
                    RowEnd.Switch(holds, !calls.busy) { assigned ->
                        calls.run(
                            if (assigned) ui(R.string.role_assigned) else ui(R.string.role_removed)
                        ) {
                            val operations = scope.session.operations()
                            if (assigned) operations.assignRole(person.id, id)
                            else operations.removeRole(person.id, id)
                        }
                    },
            )
        }
    }
}

@Composable
internal fun ServerPeople(scope: AccountScope, calls: AdminCalls) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var query by rememberSaveable { mutableStateOf("") }
    var banning by remember { mutableStateOf<FfiMemberItem?>(null) }
    val owner = scope.metadata?.server?.ownerId
    val me = scope.account.userId
    val people =
        scope.roster.filter {
            searchFold("${it.name} ${it.username} ${it.id}").contains(searchFold(query))
        }
    val (banned, members) = people.partition { it.banned == true }
    SettingsLazyColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-people")) {
        item {
            SettingsSearchField(
                query,
                { query = it },
                placeholder = ui(R.string.search_people),
                clearLabel = ui(R.string.clear_settings_search),
            )
        }
        if (people.isEmpty()) item { SettingsNote(ui(R.string.no_matching_people)) }
        rowGroupItems(members, key = { it.id }, label = ui(R.string.members)) { person ->
            val isOwner = person.id == owner
            SettingRow(
                person.name,
                summary =
                    "@${person.username.orEmpty()}" + if (isOwner) " · ${uiLabel("Owner")}" else "",
                leading = { UserAvatar(person.id, person.name, Modifier.size(AVATAR)) },
            ) {
                if (!isOwner && person.id != me)
                    TextButton(enabled = !calls.busy, onClick = { banning = person }) {
                        Text(uiLabel("Ban"), style = look.type.smallMedium, color = colors.danger)
                    }
            }
        }
        rowGroupItems(banned, key = { "banned/${it.id}" }, label = ui(R.string.banned)) { person ->
            SettingRow(
                person.name,
                summary = "@${person.username.orEmpty()}",
                leading = { UserAvatar(person.id, person.name, Modifier.size(AVATAR)) },
            ) {
                TextButton(
                    enabled = !calls.busy,
                    onClick = {
                        calls.run(ui(R.string.person_unbanned)) {
                            scope.session.operations().setBanned(person.id, false)
                        }
                    },
                ) {
                    Text(uiLabel("Unban"), style = look.type.smallMedium, color = colors.link)
                }
            }
        }
    }
    banning?.let { person ->
        ConfirmSheet(
            Confirmation(
                question = ui(R.string.ban_person, person.name),
                message = ui(R.string.ban_member_confirmation),
                action = uiLabel("Ban"),
            ),
            onConfirm = {
                calls.run(ui(R.string.person_banned), done = { banning = null }) {
                    scope.session.operations().setBanned(person.id, true)
                }
            },
            onCancel = { banning = null },
            busy = calls.busy,
            error = calls.error,
        )
    }
}
