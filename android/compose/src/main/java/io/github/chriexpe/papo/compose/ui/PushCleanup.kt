package io.github.chriexpe.papo.compose.ui

import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiPushCleanupStatus
import com.papo.sdk.generated.FfiRemovalJob
import com.papo.sdk.generated.FfiRemovalMode
import com.papo.sdk.generated.FfiRemovalStep
import com.papo.sdk.generated.FfiRemovalTarget
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ConfirmSheet
import io.github.chriexpe.papo.compose.ui.common.Confirmation
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.SheetButtonPair
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * A failed remote cleanup survives local sign-out. Dismissing this notice never discards recovery
 * credentials or retries an uncertain write.
 */
@Composable
internal fun PushCleanup(client: FfiClient, jobs: List<FfiRemovalJob>) {
    var dismissed by remember(client) { mutableStateOf(emptySet<Long>()) }
    val coroutines = rememberCoroutineScope()
    val job =
        jobs.firstOrNull {
            it.id !in dismissed &&
                it.target is FfiRemovalTarget.Account &&
                it.step == FfiRemovalStep.REMOTE_PUSH &&
                (it.push == FfiPushCleanupStatus.UNKNOWN || it.push == FfiPushCleanupStatus.PENDING)
        } ?: return
    // A new removal publishes Pending before its first DELETE completes. Give normal
    // cleanup time to finish, but also offer recovery after a crash before dispatch.
    var ready by remember(job.id) { mutableStateOf(false) }
    LaunchedEffect(job.id, job.pushFailure, job.push) {
        if (job.push == FfiPushCleanupStatus.PENDING && job.pushFailure == null) delay(30_000)
        ready = true
    }
    if (!ready) return
    var confirming by remember(job.id) { mutableStateOf(false) }
    var busy by remember(job.id) { mutableStateOf(false) }
    var failed by remember(job.id) { mutableStateOf(false) }
    val dismiss = { dismissed = dismissed + job.id }
    fun resolve(forget: Boolean) {
        busy = true
        coroutines.launch {
            try {
                if (forget) {
                    client.forgetRemovalLocally(job.id)
                    return@launch
                }
                if (client.retryPushCleanup(job.id) != FfiPushCleanupStatus.REMOVED) {
                    failed = true
                    return@launch
                }
                // Sign-out keeps a saved account. Complete the same removal as PapoShell.
                if (job.mode == FfiRemovalMode.SIGN_OUT) {
                    client.removeAccount((job.target as FfiRemovalTarget.Account).account)
                }
            } catch (stopped: CancellationException) {
                throw stopped
            } catch (_: Exception) {
                failed = true
                confirming = false
            } finally {
                busy = false
            }
        }
    }
    if (confirming) {
        ConfirmSheet(
            Confirmation(
                ui(R.string.push_forget_title),
                ui(R.string.push_forget_body),
                ui(R.string.push_forget_action),
            ),
            onConfirm = { resolve(true) },
            onCancel = { confirming = false },
            busy = busy,
        )
        return
    }
    val colors = PapoTheme.colors
    PapoSheet(onDismiss = dismiss, title = ui(R.string.push_cleanup_title), dismissible = !busy) {
        Text(
            ui(
                if (job.push == FfiPushCleanupStatus.UNKNOWN) R.string.push_cleanup_unknown
                else R.string.push_cleanup_pending
            ),
            color = colors.textSecondary,
        )
        if (failed) Text(ui(R.string.push_cleanup_failed), color = colors.danger)
        TextButton(onClick = { confirming = true }, enabled = !busy) {
            Text(ui(R.string.push_forget_action))
        }
        SheetButtonPair(
            ui(R.string.retry),
            onAction = { resolve(false) },
            onCancel = dismiss,
            container = colors.accent,
            content = colors.accentOn,
            busy = busy,
        )
    }
}
