// Account recovery before sign-in (`docs/design.md` §7, Recovery): the recovery link, the server it
// is for, and a new password twice, in the column the screens before an account share; then
// Password updated and Back to sign in. Reading the link and resetting are the SDK's.

package io.github.chriexpe.papo.compose.ui.onboarding

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.readRecoveryLink
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.settings.SettingsPageHeader
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlinx.coroutines.launch

internal fun isRecoveryIntent(raw: String): Boolean = runCatching {
    val uri = android.net.Uri.parse(raw)
    uri.scheme == "papo-reset" && uri.host == "passwordchange" ||
        uri.scheme == "https" &&
            uri.host == "papo.cyberasilo.online" &&
            uri.path.orEmpty().startsWith("/passwordchange/")
}
    .getOrDefault(false)

/**
 * Tokens and passwords deliberately use remember, never saved instance state, preferences,
 * navigation arguments or the diagnostic action stream.
 */
@Composable
internal fun AccountRecovery(
    initialLink: String,
    initialServer: String,
    onDismiss: () -> Unit,
    reset: suspend (server: String, link: String, password: String) -> Int?,
) {
    var link by remember { mutableStateOf(initialLink) }
    var server by remember { mutableStateOf(initialServer) }
    var password by remember { mutableStateOf("") }
    var confirmation by remember { mutableStateOf("") }
    var error by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var success by remember { mutableStateOf(false) }
    // Null until the link reads as a recovery link; empty when it names no server.
    val hint = remember(link) { readRecoveryLink(link)?.let { it.server.orEmpty() } }
    val scope = rememberCoroutineScope()
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val mismatch = confirmation.isNotEmpty() && password != confirmation
    val ready =
        !busy &&
            hint != null &&
            server.isNotBlank() &&
            newPasswordAccepted(password) &&
            password == confirmation
    val submit = {
        busy = true
        error = ""
        scope.launch {
            try {
                val problem = reset(server.trim(), link.trim(), password)
                if (problem == null) {
                    password = ""
                    confirmation = ""
                    link = ""
                    success = true
                } else error = ui(problem)
            } finally {
                busy = false
            }
        }
    }
    Dialog(
        onDismissRequest = { if (!busy) onDismiss() },
        properties =
            DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        Column(
            Modifier.fillMaxSize()
                .background(colors.surfaceContent)
                .statusBarsPadding()
                .navigationBarsPadding()
                .imePadding()
                .testTag("account-recovery")
        ) {
            Box(Modifier.padding(horizontal = look.spaceMd, vertical = look.spaceSm)) {
                SettingsPageHeader(
                    ui(R.string.account_recovery),
                    scope = null,
                    onBack = { if (!busy) onDismiss() },
                    close = true,
                    closeLabel = ui(R.string.close),
                )
            }
            Box(Modifier.weight(1f)) {
                OnboardingColumn {
                    if (success) {
                        Icon(
                            Icons.Outlined.CheckCircle,
                            null,
                            Modifier.size(40.dp),
                            tint = colors.success,
                        )
                        Spacer(Modifier.height(look.spaceMd))
                        Text(
                            ui(R.string.password_updated),
                            style = look.type.display,
                            color = colors.textPrimary,
                            textAlign = TextAlign.Center,
                        )
                        Spacer(Modifier.height(look.spaceSm))
                        Text(
                            ui(R.string.recovery_completed_description),
                            style = look.type.body,
                            color = colors.textSecondary,
                            textAlign = TextAlign.Center,
                        )
                        Spacer(Modifier.height(look.spaceXl))
                        SheetButton(
                            ui(R.string.back_to_sign_in),
                            onClick = onDismiss,
                            container = colors.accent,
                            content = colors.accentOn,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    } else
                        Column(
                            Modifier.fillMaxWidth(),
                            verticalArrangement = Arrangement.spacedBy(look.spaceSm),
                        ) {
                            Text(
                                ui(R.string.use_the_single_use_link_provided_by_your_server_owner),
                                Modifier.padding(bottom = look.spaceMd),
                                style = look.type.body,
                                color = colors.textSecondary,
                                textAlign = TextAlign.Center,
                            )
                            WellField(
                                link,
                                {
                                    link = it
                                    error = ""
                                },
                                ui(R.string.recovery_link),
                                Modifier.testTag("recovery-link"),
                                enabled = !busy,
                                keyboard = uriKeyboard,
                            )
                            when {
                                link.isNotBlank() && hint == null ->
                                    FieldNote(ui(R.string.not_a_recovery_link), colors.danger)
                                !hint.isNullOrBlank() ->
                                    FieldNote(
                                        ui(R.string.this_link_belongs_to_1_s, hint),
                                        colors.textMuted,
                                    )
                            }
                            Spacer(Modifier.height(look.spaceSm))
                            WellField(
                                server,
                                {
                                    server = it
                                    error = ""
                                },
                                ui(R.string.server_address),
                                Modifier.testTag("recovery-server"),
                                enabled = !busy,
                                keyboard = uriKeyboard,
                            )
                            FieldNote(ui(R.string.recovery_server_confirmation), colors.textMuted)
                            Spacer(Modifier.height(look.spaceSm))
                            WellField(
                                password,
                                { password = it },
                                ui(R.string.new_password),
                                Modifier.testTag("recovery-password"),
                                enabled = !busy,
                                password = true,
                            )
                            NewPasswordRule()
                            WellField(
                                confirmation,
                                { confirmation = it },
                                ui(R.string.confirm_password),
                                Modifier.testTag("recovery-confirmation"),
                                enabled = !busy,
                                password = true,
                                keyboard =
                                    KeyboardOptions(
                                        keyboardType = KeyboardType.Password,
                                        imeAction = ImeAction.Done,
                                    ),
                                actions = KeyboardActions(onDone = { if (ready) submit() }),
                            )
                            if (mismatch)
                                FieldNote(ui(R.string.passwords_do_not_match), colors.danger)
                            Spacer(Modifier.height(look.spaceSm))
                            if (error.isNotBlank())
                                Box(Modifier.testTag("recovery-error")) { FeedbackLine(error) }
                            SheetButton(
                                ui(R.string.reset_password),
                                onClick = { submit() },
                                container = colors.accent,
                                content = colors.accentOn,
                                modifier = Modifier.fillMaxWidth().testTag("recover-account"),
                                enabled = ready,
                                busy = busy,
                            )
                        }
                }
            }
        }
    }
}

/** The address keyboard, without corrections: a link or a server address. */
private val uriKeyboard =
    KeyboardOptions(keyboardType = KeyboardType.Uri, autoCorrectEnabled = false)

/** One line under a field: a hint muted, a problem in danger. */
@Composable
private fun FieldNote(text: String, color: androidx.compose.ui.graphics.Color) {
    Text(
        text,
        Modifier.padding(horizontal = PapoTheme.look.spaceXs),
        style = PapoTheme.look.type.small,
        color = color,
    )
}
