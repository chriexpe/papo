package io.github.chriexpe.papo.compose.ui.onboarding

import android.content.ClipData
import android.content.ClipboardManager
import android.os.PersistableBundle
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiOperationValue
import com.papo.sdk.generated.FfiPasswordResetPreparation
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.SheetButtonPair
import io.github.chriexpe.papo.compose.ui.common.WellText
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** A recovery link issued for someone else: its address and when it stops working. */
private class IssuedLink(val url: String, val expiresAt: String)

/**
 * The owner's Generate recovery link for [userId] (`preparePasswordReset`), in a sheet: Cancel and
 * Generate link, then the link with Copy and Done. The link is a secret: it lives only while the
 * sheet is open, is kept out of screenshots and is copied as sensitive. A failure is never retried
 * by itself; a second link replaces the first on the server.
 */
@Composable
internal fun RecoveryLinkDialog(
    scope: AccountScope,
    userId: String,
    name: String,
    onDismiss: () -> Unit,
) {
    var issued by remember { mutableStateOf<IssuedLink?>(null) }
    var busy by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var copied by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val coroutines = rememberCoroutineScope()
    val link = issued
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    PapoSheet(
        onDismiss = onDismiss,
        title =
            ui(if (link == null) R.string.generate_recovery_link else R.string.recovery_link_ready),
        dismissible = !busy,
        secure = true,
    ) {
        Column(
            Modifier.weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = look.spaceXs)
                .testTag("generate-recovery-link"),
            verticalArrangement = Arrangement.spacedBy(look.spaceSm),
        ) {
            Text(
                ui(R.string.account_name, name),
                style = look.type.bodyMedium,
                color = colors.textPrimary,
            )
            if (link == null)
                Text(
                    ui(R.string.recovery_generate_description),
                    style = look.type.body,
                    color = colors.textSecondary,
                )
            else {
                Text(
                    ui(R.string.share_this_link_privately_with_the_account_owner),
                    style = look.type.body,
                    color = colors.textSecondary,
                )
                WellText(link.url)
                Text(
                    ui(R.string.expires_at, recoveryExpiry(link.expiresAt)),
                    style = look.type.small,
                    color = colors.textMuted,
                )
            }
            if (failed)
                Text(
                    ui(R.string.recovery_unavailable),
                    style = look.type.small,
                    color = colors.danger,
                )
        }
        if (link == null)
            SheetButtonPair(
                ui(R.string.generate_link),
                onAction = {
                    busy = true
                    failed = false
                    coroutines.launch {
                        try {
                            issued = issueLink(scope, userId)
                            failed = issued == null
                        } catch (cancellation: CancellationException) {
                            throw cancellation
                        } catch (_: Exception) {
                            failed = true
                        } finally {
                            busy = false
                        }
                    }
                },
                onCancel = onDismiss,
                container = colors.accent,
                content = colors.accentOn,
                busy = busy,
            )
        else
            Row(
                Modifier.fillMaxWidth().padding(top = look.spaceMd),
                horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
            ) {
                SheetButton(
                    ui(if (copied) R.string.copied else R.string.copy_link),
                    onClick = {
                        val clip = ClipData.newPlainText(ui(R.string.papo_recovery_link), link.url)
                        clip.description.extras =
                            PersistableBundle().apply {
                                putBoolean("android.content.extra.IS_SENSITIVE", true)
                            }
                        context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
                        copied = true
                    },
                    container = colors.surfacePillHover,
                    content = colors.textPrimary,
                    modifier = Modifier.weight(1f),
                )
                SheetButton(
                    ui(R.string.done),
                    onClick = onDismiss,
                    container = colors.accent,
                    content = colors.accentOn,
                    modifier = Modifier.weight(1f),
                )
            }
    }
}

/** Asks the SDK for [userId]'s link; none when the server issued no link. */
private suspend fun issueLink(scope: AccountScope, userId: String): IssuedLink? {
    val result = scope.session.operations().preparePasswordReset(userId)
    val preparation = (result.value as? FfiOperationValue.PasswordReset)?.value ?: return null
    try {
        val link = (preparation as? FfiPasswordResetPreparation.Link)?.link ?: return null
        return IssuedLink(String(link.exposeUrl().copyBytes()), link.expiresAt())
    } finally {
        preparation.destroy()
    }
}

/** A link's expiry in the reader's time zone and language; the server's text when unreadable. */
internal fun recoveryExpiry(raw: String): String = runCatching {
    java.time.OffsetDateTime.parse(raw)
        .atZoneSameInstant(java.time.ZoneId.systemDefault())
        .format(
            java.time.format.DateTimeFormatter.ofLocalizedDateTime(
                    java.time.format.FormatStyle.MEDIUM
                )
                .withLocale(AppLanguage.locale)
        )
}
    .getOrDefault(raw)
