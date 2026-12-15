// A new webhook's token, shown once (`docs/design.md` §8, Webhooks): a sheet kept out of
// screenshots, with the token and its Copy, the address to post to and how to send the token.
// The token is never saved, and the sheet closes when the app leaves the screen.

package io.github.chriexpe.papo.compose.ui.server

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.papo.sdk.generated.FfiCreatedWebhook
import com.papo.sdk.generated.webhookPostUrl
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.WellText
import io.github.chriexpe.papo.compose.ui.conversation.SheetLabel
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.token
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

@Composable
internal fun WebhookTokenDialog(
    address: String,
    created: FfiCreatedWebhook,
    onDismiss: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val token = remember(created) { String(created.token.copyBytes()) }
    var copied by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val dismiss by rememberUpdatedState(onDismiss)
    DisposableEffect(lifecycle, created) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP) dismiss()
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    val endpoint =
        remember(address, created) {
            runCatching { webhookPostUrl(address, created.webhook.id.orEmpty()) }.getOrDefault("")
        }
    PapoSheet(
        onDismiss = onDismiss,
        title = ui(R.string.webhook_token_title, created.webhook.name.orEmpty()),
        secure = true,
    ) {
        Column(
            Modifier.weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .testTag("webhook-token-dialog")
        ) {
            Text(
                ui(R.string.webhook_token_warning),
                Modifier.padding(horizontal = look.spaceXs),
                style = look.type.body,
                color = colors.textSecondary,
            )
            WellText(token, Modifier.padding(top = look.spaceMd))
            SheetButton(
                ui(if (copied) R.string.copied else R.string.copy_token),
                onClick = {
                    val clip = ClipData.newPlainText(ui(R.string.webhook_token), token)
                    clip.description.extras =
                        PersistableBundle().apply {
                            putBoolean("android.content.extra.IS_SENSITIVE", true)
                        }
                    (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager)
                        .setPrimaryClip(clip)
                    copied = true
                },
                container = colors.surfacePillHover,
                content = colors.textPrimary,
                modifier =
                    Modifier.fillMaxWidth()
                        .padding(top = look.spaceSm)
                        .testTag("copy-webhook-token"),
                enabled = token.isNotBlank(),
            )
            if (endpoint.isNotBlank()) {
                Spacer(Modifier.height(look.spaceMd))
                SheetLabel(ui(R.string.webhook_execution_endpoint))
                WellText(endpoint)
            }
            Text(
                ui(R.string.webhook_token_header_hint),
                Modifier.padding(horizontal = look.spaceXs, vertical = look.spaceSm),
                style = look.type.small,
                color = colors.textMuted,
            )
        }
        SheetButton(
            ui(R.string.done),
            onClick = onDismiss,
            container = colors.accent,
            content = colors.accentOn,
            modifier = Modifier.fillMaxWidth().padding(top = look.spaceSm),
        )
    }
}
