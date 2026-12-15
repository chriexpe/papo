@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package io.github.chriexpe.papo.compose.ui.server

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiUpdateWebhookIdentityRequest
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ConfirmSheet
import io.github.chriexpe.papo.compose.ui.common.Confirmation
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.TextSettingSheet
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.icons.Image
import io.github.chriexpe.papo.compose.ui.icons.LinkOff
import io.github.chriexpe.papo.compose.ui.media.EditorPicture
import io.github.chriexpe.papo.compose.ui.media.ImageEditor
import io.github.chriexpe.papo.compose.ui.media.ImageUse
import io.github.chriexpe.papo.compose.ui.media.stagePicture
import io.github.chriexpe.papo.compose.ui.settings.SettingsColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsError
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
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
    SettingsColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-webhook")) {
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
