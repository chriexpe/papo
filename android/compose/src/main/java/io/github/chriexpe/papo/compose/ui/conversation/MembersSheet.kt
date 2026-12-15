// The conversation's people (papo-compose-design §4: a list from the header opens as a sheet): the
// server's members as rows in the SDK's groups, Online then Offline, each with their status or
// presence; a press opens their profile. The groups and their order are the SDK's.

package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiListedMember
import com.papo.sdk.generated.FfiMemberGroupKind
import com.papo.sdk.generated.FfiPresenceMark
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.rowGroupItems
import io.github.chriexpe.papo.compose.ui.common.userNameColor
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/** A person's avatar in a row. */
private val AVATAR = 36.dp

/** A presence as the member list words it, as before. */
internal fun FfiPresenceMark?.label(): String =
    when (this) {
        FfiPresenceMark.AVAILABLE -> uiLabel("Online")
        FfiPresenceMark.AWAY -> uiLabel("Away")
        FfiPresenceMark.BUSY -> uiLabel("Busy")
        else -> uiLabel("Offline")
    }

@Composable
internal fun MembersSheet(
    scope: AccountScope,
    serverName: String,
    onDismiss: () -> Unit,
    onProfile: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val members = scope.members
    PapoSheet(onDismiss = onDismiss, title = ui(R.string.people_in_1_s, serverName), rows = true) {
        if (members.kind == FfiMemberGroupKind.LOADING) {
            Box(Modifier.fillMaxWidth().padding(PapoTheme.look.spaceXl), Alignment.Center) {
                CircularProgressIndicator(
                    Modifier.size(24.dp),
                    color = colors.accent,
                    strokeWidth = 2.dp,
                )
            }
            return@PapoSheet
        }
        LazyColumn(Modifier.fillMaxWidth().testTag("members-sheet")) {
            // Before presence is known the SDK lists everyone unsorted, under no label.
            memberRows(members.unsorted.items, null, onDismiss, onProfile)
            memberRows(members.online.items, ui(R.string.online), onDismiss, onProfile)
            memberRows(members.offline.items, ui(R.string.offline), onDismiss, onProfile)
        }
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.memberRows(
    people: List<FfiListedMember>,
    label: String?,
    onDismiss: () -> Unit,
    onProfile: (String) -> Unit,
) {
    rowGroupItems(
        people,
        key = { it.member.id },
        label = label?.let { "$it · ${people.size}" },
    ) { listed ->
        val person = listed.member
        SettingRow(
            person.name,
            Modifier.testTag("member-name-${person.id}"),
            summary = listed.statusMessage?.takeIf { it.isNotBlank() } ?: listed.presence.label(),
            leading = { UserAvatar(person.id, person.name, Modifier.size(AVATAR)) },
            titleColor = userNameColor(person.id),
            onClick = {
                onDismiss()
                onProfile(person.id)
            },
        )
    }
}
