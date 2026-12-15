// Settings › Privacy and security (papo-compose-design §2.5): Blocked people › and Sessions ›
// (lists,
// so sub-pages, §8.1), Change password in a sheet, and Sign out, last and separate, which asks
// first
// (§4.1). The password goes through the account's own call and lives only in this composition.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ConfirmSheet
import io.github.chriexpe.papo.compose.ui.common.Confirmation
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.icons.Devices
import io.github.chriexpe.papo.compose.ui.icons.PersonOff
import io.github.chriexpe.papo.compose.ui.icons.VisibilityOff
import io.github.chriexpe.papo.compose.ui.icons.automirrored.Logout
import io.github.chriexpe.papo.compose.ui.onboarding.NewPasswordRule
import io.github.chriexpe.papo.compose.ui.onboarding.newPasswordAccepted
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

@Composable
internal fun PrivacySettings(
    scope: AccountScope,
    serverName: String,
    accountScope: String,
    onBack: () -> Unit,
    onOpen: (String) -> Unit,
    onLogout: () -> Unit,
    feedback: (String) -> Unit,
) {
    val prefs = LocalClientPreferences.current
    var password by remember { mutableStateOf(false) }
    var signOut by remember { mutableStateOf(false) }
    SettingsPage(
        ui(R.string.privacy_and_security),
        onBack,
        Modifier.testTag("privacy-settings"),
        scope = accountScope,
    ) {
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.blocked_people),
                    icon = Icons.Outlined.PersonOff,
                    end = RowEnd.Opens(),
                    target = "blocked-users",
                    onClick = { onOpen(SettingsPages.BLOCKED) },
                )
            }
            row {
                SettingRow(
                    ui(R.string.active_sessions),
                    summary = ui(R.string.review_and_end_signed_in_sessions),
                    icon = Icons.Outlined.Devices,
                    end = RowEnd.Opens(),
                    target = "sessions",
                    onClick = { onOpen(SettingsPages.SESSIONS) },
                )
            }
            row {
                SettingRow(
                    ui(R.string.change_password),
                    summary = ui(R.string.choose_a_new_password_for_this_server),
                    icon = Icons.Outlined.Lock,
                    end = RowEnd.Opens(),
                    target = "password",
                    onClick = { password = true },
                )
            }
        }
        // A device setting on the account's page, where docs/design.md §14.10 places it.
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.anonymize_new_attachments),
                    summary = ui(R.string.anonymize_new_attachments_summary),
                    icon = Icons.Outlined.VisibilityOff,
                    end =
                        RowEnd.Switch(
                            prefs.anonymizeNewAttachments,
                            onChange = prefs::setAnonymizeNewAttachments,
                        ),
                    target = "anonymize-new-attachments",
                )
            }
        }
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.sign_out),
                    summary = ui(R.string.end_this_account_s_session_on_1_s, serverName),
                    icon = Icons.AutoMirrored.Outlined.Logout,
                    danger = true,
                    target = "logout",
                    onClick = { signOut = true },
                )
            }
        }
    }
    if (password) PasswordSheet(scope, serverName, feedback) { password = false }
    if (signOut)
        ConfirmSheet(
            Confirmation(
                question = ui(R.string.sign_out_2),
                message = ui(R.string.you_ll_need_to_sign_in_again_on_1_s, serverName),
                action = ui(R.string.sign_out),
            ),
            onConfirm = {
                signOut = false
                onLogout()
            },
            onCancel = { signOut = false },
        )
}

/**
 * Change password: the new one twice, then Save. While the call runs the sheet stays open; a
 * failure keeps it open with one line in danger.
 */
@Composable
private fun PasswordSheet(
    scope: AccountScope,
    serverName: String,
    feedback: (String) -> Unit,
    onClose: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val coroutines = rememberCoroutineScope()
    var first by remember { mutableStateOf("") }
    var repeat by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val valid = newPasswordAccepted(first) && first == repeat
    PapoSheet(
        onDismiss = onClose,
        title = ui(R.string.change_password),
        dismissible = !busy,
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(look.spaceMd)) {
            Text(
                ui(R.string.change_password_description, serverName),
                style = look.type.small,
                color = colors.textSecondary,
            )
            WellField(
                first,
                { first = it },
                ui(R.string.new_password),
                Modifier.testTag("new-password"),
                enabled = !busy,
                password = true,
            )
            NewPasswordRule()
            WellField(
                repeat,
                { repeat = it },
                ui(R.string.repeat_password),
                Modifier.testTag("repeat-password"),
                enabled = !busy,
                password = true,
            )
            if (error.isNotBlank()) Text(error, style = look.type.small, color = colors.danger)
            SheetButton(
                ui(R.string.change_password),
                onClick = {
                    val chosen = first
                    busy = true
                    error = ""
                    coroutines.launch {
                        try {
                            scope.session.operations().changePassword(chosen)
                            feedback(ui(R.string.password_changed))
                            onClose()
                        } catch (cancellation: CancellationException) {
                            throw cancellation
                        } catch (_: Exception) {
                            error = ui(R.string.couldn_t_save_changes)
                        } finally {
                            busy = false
                        }
                    }
                },
                container = colors.accent,
                content = colors.accentOn,
                modifier = Modifier.fillMaxWidth(),
                enabled = valid && !busy,
                busy = busy,
            )
        }
    }
}
