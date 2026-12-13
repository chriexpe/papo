@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package io.github.chriexpe.papo.compose

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.SecureFlagPolicy
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.papo.sdk.generated.FfiCreatedWebhook
import com.papo.sdk.generated.FfiUpdateWebhookIdentityRequest
import com.papo.sdk.generated.webhookPostUrl
import dev.chrisbanes.haze.hazeSource
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** A webhook display name's longest length, in characters (the backend's). */
private const val WEBHOOK_DISPLAY_MOST = 100

/** Which of a webhook's sheets is open. */
private enum class WebhookSheet {
    DisplayName,
    Picture,
    Revoke,
}

/**
 * A webhook's page: its name; Display name in its sheet (`updateWebhook`); its picture, framed in
 * the image editor and cut by the SDK (`updateWebhookImage`) when the editor saves, or removed; and
 * Revoke, last, which asks first. Each saves on its own.
 */
@Composable
internal fun ServerWebhookIdentity(
    scope: AccountScope,
    calls: AdminCalls,
    list: ServerWebhookList,
    id: String,
    onRevoked: () -> Unit,
) {
    val colors = PapoTheme.colors
    LaunchedEffect(list) { if (list.hooks == null) list.reload() }
    val hook = list.hooks?.firstOrNull { it.id == id }
    if (hook == null) {
        SettingsColumn {
            if (list.hooks == null && !list.failed)
                LinearProgressIndicator(
                    Modifier.fillMaxWidth(),
                    color = colors.accent,
                    trackColor = colors.well,
                )
            else SettingsError(ui(R.string.webhook_missing))
        }
        return
    }
    val saved = hook.displayName.orEmpty()
    var sheet by remember { mutableStateOf<WebhookSheet?>(null) }
    var picture by remember { mutableStateOf<EditorPicture?>(null) }
    val context = LocalContext.current
    val coroutines = rememberCoroutineScope()
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            if (uri == null) return@rememberLauncherForActivityResult
            coroutines.launch {
                try {
                    picture = scope.stagePicture(context, uri)
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (_: Exception) {
                    calls.error = ui(R.string.couldn_t_open_this_image)
                }
            }
        }
    val pick = { picker.launch(arrayOf("image/png", "image/jpeg", "image/gif", "image/webp")) }
    SettingsColumn(Modifier.hazeSource(LocalHaze.current).testTag("admin-webhook")) {
        RowGroup {
            row { SettingRow(ui(R.string.webhook_name), summary = hook.name.orEmpty()) }
            row {
                SettingRow(
                    ui(R.string.display_name),
                    Modifier.testTag("webhook-nickname"),
                    summary = saved.ifBlank { ui(R.string.not_set) },
                    end = RowEnd.Edit,
                    onClick = { sheet = WebhookSheet.DisplayName },
                )
            }
            row {
                SettingRow(
                    ui(R.string.change_photo),
                    summary = ui(R.string.webhook_avatar_hint),
                    leading = { WebhookPicture(scope, hook, Modifier.size(36.dp)) },
                    end = RowEnd.Opens(),
                    onClick = { if (!calls.busy) sheet = WebhookSheet.Picture },
                )
            }
        }
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.revoke_webhook),
                    Modifier.testTag("revoke-$id"),
                    icon = Icons.Outlined.LinkOff,
                    danger = true,
                    onClick = { if (!calls.busy) sheet = WebhookSheet.Revoke },
                )
            }
        }
    }
    val close = { sheet = null }
    when (sheet) {
        WebhookSheet.DisplayName ->
            TextSettingSheet(
                title = ui(R.string.display_name),
                initial = saved,
                placeholder = hook.name.orEmpty(),
                note = ui(R.string.webhook_nickname_hint),
                onSave = { name ->
                    scope.session
                        .operations()
                        .updateWebhook(id, FfiUpdateWebhookIdentityRequest(name.trim(), null, null))
                    list.reload()
                    calls.note(ui(R.string.webhook_identity_saved))
                },
                onDismiss = close,
                validate = { text ->
                    ui(R.string.webhook_nickname_hint).takeIf {
                        text.codePointCount(0, text.length) > WEBHOOK_DISPLAY_MOST
                    }
                },
            )
        WebhookSheet.Picture ->
            PapoSheet(onDismiss = close, rows = true) {
                RowGroup {
                    row {
                        SettingRow(
                            ui(R.string.change_photo),
                            icon = Icons.Outlined.Image,
                            onClick = {
                                sheet = null
                                pick()
                            },
                        )
                    }
                    row {
                        SettingRow(
                            ui(R.string.remove_photo),
                            icon = Icons.Outlined.DeleteOutline,
                            onClick = {
                                sheet = null
                                calls.run(ui(R.string.webhook_identity_saved)) {
                                    scope.session
                                        .operations()
                                        .updateWebhook(
                                            id,
                                            FfiUpdateWebhookIdentityRequest(null, "", ""),
                                        )
                                    list.reload()
                                }
                            },
                        )
                    }
                }
            }
        WebhookSheet.Revoke ->
            ConfirmSheet(
                Confirmation(
                    question = ui(R.string.revoke_webhook_title, hook.name.orEmpty()),
                    message = ui(R.string.revoke_webhook_explanation),
                    action = ui(R.string.revoke_webhook),
                ),
                onConfirm = {
                    calls.run(
                        ui(R.string.webhook_revoked),
                        done = {
                            sheet = null
                            onRevoked()
                        },
                    ) {
                        // The Webhooks page reads the list again as it shows.
                        scope.session.operations().deleteWebhook(id)
                    }
                },
                onCancel = close,
                busy = calls.busy,
                error = calls.error,
            )
        null -> {}
    }
    picture?.let { picked ->
        ImageEditor(
            picked,
            ImageUse.WebhookImage,
            onDismiss = {
                picture = null
                picked.staged.release()
            },
        ) { edit ->
            scope.session
                .operations()
                .updateWebhookImage(id, picked.staged, edit.turns.toUByte(), edit.crop)
            list.reload()
            calls.note(ui(R.string.webhook_identity_saved))
        }
    }
}

/**
 * A new webhook's token, shown once: never saved, closed when the app leaves the screen, kept out
 * of screenshots, and copied as sensitive.
 */
@Composable
internal fun WebhookTokenDialog(
    address: String,
    created: FfiCreatedWebhook,
    onDismiss: () -> Unit,
) {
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
    AlertDialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(securePolicy = SecureFlagPolicy.SecureOn),
        modifier = Modifier.testTag("webhook-token-dialog"),
        title = { Text(ui(R.string.webhook_token_title, created.webhook.name.orEmpty())) },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(ui(R.string.webhook_token_warning))
                Text(token, fontFamily = FontFamily.Monospace)
                FilledTonalButton(
                    enabled = token.isNotBlank(),
                    modifier = Modifier.testTag("copy-webhook-token"),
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
                ) {
                    Text(ui(if (copied) R.string.copied else R.string.copy_token))
                }
                Text(
                    ui(R.string.webhook_execution_endpoint),
                    style = MaterialTheme.typography.labelLarge,
                )
                Text(
                    runCatching { webhookPostUrl(address, created.webhook.id.orEmpty()) }
                        .getOrDefault(""),
                    fontFamily = FontFamily.Monospace,
                )
                Text(
                    ui(R.string.webhook_token_header_hint),
                    style = MaterialTheme.typography.bodySmall,
                )
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(ui(R.string.done)) } },
    )
}
