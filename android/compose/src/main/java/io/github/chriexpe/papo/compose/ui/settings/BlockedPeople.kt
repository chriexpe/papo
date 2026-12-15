// Settings › Privacy and security › Blocked people: the SDK's block list for this account, read
// again from the server when the page opens. Unblock acts at once (`docs/design.md` §8: undone the
// same way, so it does not ask), and the list follows the SDK.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

@Composable
internal fun BlockedPeopleSettings(scope: AccountScope, accountScope: String, onBack: () -> Unit) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var loading by remember(scope.account) { mutableStateOf(true) }
    var error by remember(scope.account) { mutableStateOf("") }
    var retry by remember(scope.account) { mutableIntStateOf(0) }
    var pending by remember(scope.account) { mutableStateOf<Set<String>>(emptySet()) }
    val coroutines = rememberCoroutineScope()
    val people = scope.blockedPeople
    LaunchedEffect(scope.account, retry) {
        loading = true
        error = ""
        try {
            scope.session.operations().blockedUsers()
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            error = ui(R.string.social_request_failed)
        } finally {
            loading = false
        }
    }
    SettingsPage(
        ui(R.string.blocked_people),
        onBack,
        Modifier.testTag("blocked-people"),
        scope = accountScope,
    ) {
        SettingsNote(ui(R.string.blocked_people_summary))
        if (loading && people.isEmpty())
            LinearProgressIndicator(
                Modifier.fillMaxWidth(),
                color = colors.accent,
                trackColor = colors.well,
            )
        if (error.isNotBlank()) SettingsError(error) { retry++ }
        if (!loading && error.isBlank() && people.isEmpty())
            SettingsNote(ui(R.string.no_blocked_people))
        if (people.isNotEmpty())
            RowGroup {
                people.forEach { person ->
                    row {
                        SettingRow(
                            person.name,
                            summary = person.username?.let { "@$it" },
                            leading = { UserAvatar(person.id, person.name, Modifier.size(36.dp)) },
                        ) {
                            TextButton(
                                enabled = person.id !in pending,
                                modifier = Modifier.testTag("unblock-${person.id}"),
                                onClick = {
                                    pending = pending + person.id
                                    error = ""
                                    coroutines.launch {
                                        try {
                                            scope.session.operations().unblockUser(person.id)
                                        } catch (cancellation: CancellationException) {
                                            throw cancellation
                                        } catch (_: Exception) {
                                            error = ui(R.string.social_request_failed)
                                        } finally {
                                            pending = pending - person.id
                                        }
                                    }
                                },
                            ) {
                                Text(
                                    ui(R.string.unblock_person),
                                    style = look.type.smallMedium,
                                    color = colors.link,
                                )
                            }
                        }
                    }
                }
            }
    }
}
