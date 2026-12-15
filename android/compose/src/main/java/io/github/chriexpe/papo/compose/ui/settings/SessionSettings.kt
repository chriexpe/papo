// Settings › Privacy and security › Sessions: the account's signed-in sessions, from the SDK's
// connected devices. Ending one asks first (§4.1); Refresh reads them again.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiConnectedDevice
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ConfirmSheet
import io.github.chriexpe.papo.compose.ui.common.Confirmation
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

@Composable
internal fun SessionSettings(
    account: AccountScope,
    accountScope: String,
    onBack: () -> Unit,
    feedback: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val coroutines = rememberCoroutineScope()
    var sessions by remember { mutableStateOf<List<FfiConnectedDevice>?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    var ending by remember { mutableStateOf<FfiConnectedDevice?>(null) }
    suspend fun load() {
        busy = true
        error = ""
        try {
            sessions = account.session.auth().connectedDevices().devices.orEmpty()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            error = ui(R.string.couldn_t_load_sessions)
        } finally {
            busy = false
        }
    }
    LaunchedEffect(account.account) { load() }
    // A session the server sent without an id cannot be named or ended.
    val shown = sessions.orEmpty().filter { it.id != null }
    SettingsPage(
        ui(R.string.sessions),
        onBack,
        Modifier.testTag("session-settings"),
        scope = accountScope,
    ) {
        SettingsNote(ui(R.string.sessions_metadata_description))
        if (busy)
            LinearProgressIndicator(
                Modifier.fillMaxWidth(),
                color = colors.accent,
                trackColor = colors.well,
            )
        if (error.isNotBlank()) SettingsError(error) { coroutines.launch { load() } }
        if (sessions?.isEmpty() == true && !busy)
            SettingsNote(ui(R.string.the_server_returned_no_active_sessions))
        if (shown.isNotEmpty())
            RowGroup {
                shown.forEach { session ->
                    row {
                        val dates =
                            listOfNotNull(
                                session.createdAt
                                    ?.takeIf { it.isNotBlank() }
                                    ?.let { ui(R.string.created_at, settingsDate(it)) },
                                session.expiresAt
                                    ?.takeIf { it.isNotBlank() }
                                    ?.let { ui(R.string.expires_at, settingsDate(it)) },
                            )
                        SettingRow(
                            ui(R.string.session_short, session.id.orEmpty().takeLast(8)),
                            summary = dates.joinToString(" · ").ifEmpty { null },
                        ) {
                            TextButton(enabled = !busy, onClick = { ending = session }) {
                                Text(
                                    ui(R.string.end_session),
                                    style = look.type.smallMedium,
                                    color = colors.danger,
                                )
                            }
                        }
                    }
                }
            }
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.refresh_sessions),
                    icon = Icons.Outlined.Refresh,
                    onClick = { if (!busy) coroutines.launch { load() } },
                )
            }
        }
    }
    ending?.let { session ->
        ConfirmSheet(
            Confirmation(
                question = ui(R.string.end_this_session),
                message = ui(R.string.end_session_confirmation, session.id.orEmpty().takeLast(8)),
                action = ui(R.string.end_session),
            ),
            onConfirm = {
                ending = null
                busy = true
                coroutines.launch {
                    try {
                        account.session.auth().dropConnection(session.id.orEmpty())
                        sessions = sessions.orEmpty().filterNot { it.id == session.id }
                        feedback(ui(R.string.session_ended))
                        load()
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        error = ui(R.string.couldn_t_end_session)
                    } finally {
                        busy = false
                    }
                }
            },
            onCancel = { ending = null },
        )
    }
}

private fun settingsDate(raw: String) = runCatching {
    OffsetDateTime.parse(raw)
        .atZoneSameInstant(java.time.ZoneId.systemDefault())
        .format(
            DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)
                .withLocale(AppLanguage.locale)
        )
}
    .getOrDefault(raw)
