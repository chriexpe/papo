// Server settings › Webhooks (`docs/design.md` §8): Create webhook as a row that opens a sheet
// (the name, and the channel as a step of the sheet), then every webhook as a row with its picture,
// how it displays and its channel; a webhook opens its page (`ServerWebhookIdentity`). The list is
// read with `webhooks()` when the page opens and after each change.

@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiChannelKind
import com.papo.sdk.generated.FfiCreateWebhookRequest
import com.papo.sdk.generated.FfiCreatedWebhook
import com.papo.sdk.generated.FfiOperationValue
import com.papo.sdk.generated.FfiWebhook
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.MediaImages
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.Avatar
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.common.avatarShape
import io.github.chriexpe.papo.compose.ui.common.rowGroupItems
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.Tag
import io.github.chriexpe.papo.compose.ui.icons.VolumeUp
import io.github.chriexpe.papo.compose.ui.media.ManagedAsyncImage
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.SettingsError
import io.github.chriexpe.papo.compose.ui.settings.SettingsLazyColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** A webhook name's longest length, in characters (the backend's). */
private const val WEBHOOK_NAME_MOST = 80

/**
 * The server's webhooks, read with `webhooks()` when the page opens and after each change. A
 * creation whose answer was lost is not repeated: the list is read again instead.
 */
@Stable
internal class ServerWebhookList(private val scope: AccountScope) {
    var hooks by mutableStateOf<List<FfiWebhook>?>(null)
        private set

    var failed by mutableStateOf(false)
        private set

    /** The token of a webhook just created, shown once; never saved. */
    var issued by mutableStateOf<FfiCreatedWebhook?>(null)

    suspend fun reload() {
        failed = false
        hooks =
            try {
                (scope.session.operations().webhooks().value as? FfiOperationValue.Webhooks)
                    ?.value
                    ?.webhooks
                    .orEmpty()
                    .filter { it.revokedAt == null && it.id != null }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                failed = true
                hooks
            }
    }
}

/** A webhook's picture, or its letter tile, from the account's SDK media. */
@Composable
internal fun WebhookPicture(scope: AccountScope, hook: FfiWebhook, modifier: Modifier = Modifier) {
    val id = hook.id ?: return
    val name = hook.displayName?.ifBlank { null } ?: hook.name.orEmpty()
    val image = scope.webhookAvatar(id)
    val context = LocalContext.current
    var loaded by remember(image) { mutableStateOf(false) }
    Box(modifier.size(40.dp).clip(avatarShape())) {
        if (!loaded) Avatar(name, Modifier.fillMaxSize())
        if (image != null)
            ManagedAsyncImage(
                image,
                null,
                MediaImages.loader(context),
                Modifier.fillMaxSize(),
                androidx.compose.ui.layout.ContentScale.Crop,
                onSuccess = { loaded = true },
                onError = { loaded = false },
                retentionKey = "webhook/${image.identity}",
                eager = true,
            )
    }
}

@Composable
internal fun ServerWebhooks(
    scope: AccountScope,
    calls: AdminCalls,
    list: ServerWebhookList,
    open: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    var creating by remember { mutableStateOf(false) }
    LaunchedEffect(list) { list.reload() }
    val hooks = list.hooks
    SettingsLazyColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-webhooks")) {
        if (hooks != null)
            item {
                RowGroup {
                    row {
                        SettingRow(
                            ui(R.string.create_webhook),
                            Modifier.testTag("create-webhook"),
                            icon = Icons.Outlined.Add,
                            onClick = { if (!calls.busy) creating = true },
                        )
                    }
                }
            }
        if (list.failed) item { SettingsError(ui(R.string.webhook_request_failed)) }
        if (hooks == null && !list.failed)
            item {
                LinearProgressIndicator(
                    Modifier.fillMaxWidth(),
                    color = colors.accent,
                    trackColor = colors.well,
                )
            }
        if (hooks != null && hooks.isEmpty()) item { SettingsNote(ui(R.string.no_webhooks)) }
        else item { Spacer(Modifier.size(PapoTheme.look.spaceSm)) }
        rowGroupItems(hooks.orEmpty(), key = { it.id!! }) { hook ->
            val shown = hook.displayName.orEmpty()
            val channel =
                scope.channels.rows.items.firstOrNull { it.id == hook.channelId }?.name
                    ?: hook.channelId.orEmpty()
            SettingRow(
                hook.name.orEmpty(),
                Modifier.testTag("webhook-${hook.id}"),
                summary =
                    listOfNotNull(
                            shown
                                .takeIf { it.isNotBlank() }
                                ?.let { ui(R.string.webhook_displays_as, it) },
                            "#$channel",
                        )
                        .joinToString(" · "),
                leading = { WebhookPicture(scope, hook, Modifier.size(36.dp)) },
                end = RowEnd.Opens(),
                onClick = { if (!calls.busy) open(hook.id!!) },
            )
        }
    }
    if (creating) CreateWebhookSheet(scope, list) { creating = false }
}

/**
 * Create webhook: its name and its channel (a step of the sheet, one thing at a time), then Create.
 * Its token is shown once afterwards; an uncertain answer reads the list again and asks to check it
 * rather than creating a second one.
 */
@Composable
private fun CreateWebhookSheet(scope: AccountScope, list: ServerWebhookList, onClose: () -> Unit) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var name by remember { mutableStateOf("") }
    var selected by remember { mutableStateOf("") }
    var choosing by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var unconfirmed by remember { mutableStateOf(false) }
    val coroutines = rememberCoroutineScope()
    val channels = scope.channels.rows.items.filter { it.kind != FfiChannelKind.CATEGORY }
    val nameValid =
        name.trim().isNotEmpty() && name.codePointCount(0, name.length) <= WEBHOOK_NAME_MOST
    PapoSheet(
        onDismiss = onClose,
        title = ui(if (choosing) R.string.choose_channel else R.string.create_webhook),
        onBack = if (choosing) ({ choosing = false }) else null,
        rows = true,
        dismissible = !busy,
    ) {
        if (choosing) {
            RowGroup {
                channels.forEach { channel ->
                    row {
                        SettingRow(
                            channel.name.orEmpty(),
                            icon =
                                if (channel.kind == FfiChannelKind.VOICE) Icons.Outlined.VolumeUp
                                else Icons.Outlined.Tag,
                            selected = channel.id == selected,
                            onClick = {
                                selected = channel.id
                                choosing = false
                            },
                        )
                    }
                }
            }
            return@PapoSheet
        }
        Column(verticalArrangement = Arrangement.spacedBy(look.spaceMd)) {
            // On a tile, as rows are: the well alone would barely show on the panel.
            Column(
                Modifier.fillMaxWidth()
                    .clip(RoundedCornerShape(look.blockOuter))
                    .background(colors.surfaceTile)
                    .padding(look.spaceSm)
            ) {
                WellField(
                    name,
                    { name = it },
                    ui(R.string.webhook_name),
                    Modifier.testTag("webhook-name"),
                    enabled = !busy,
                )
            }
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.channel),
                        Modifier.testTag("webhook-channel"),
                        end =
                            RowEnd.Choice(
                                channels.firstOrNull { it.id == selected }?.name
                                    ?: ui(R.string.choose_channel)
                            ),
                        onClick = { if (!busy) choosing = true },
                    )
                }
            }
            if (channels.isEmpty()) SettingsNote(ui(R.string.webhook_no_channels))
            if (unconfirmed) SettingsNote(ui(R.string.webhook_check_list))
            SheetButton(
                ui(R.string.create_webhook),
                onClick = {
                    busy = true
                    coroutines.launch {
                        try {
                            val result =
                                scope.session
                                    .operations()
                                    .createWebhook(FfiCreateWebhookRequest(selected, name.trim()))
                            list.issued = (result.value as? FfiOperationValue.CreatedWebhook)?.value
                            list.reload()
                            onClose()
                        } catch (cancellation: CancellationException) {
                            throw cancellation
                        } catch (_: Exception) {
                            // It may exist now: read the list, never create it again from here.
                            unconfirmed = true
                            list.reload()
                        } finally {
                            busy = false
                        }
                    }
                },
                container = colors.accent,
                content = colors.accentOn,
                modifier = Modifier.fillMaxWidth().testTag("save-new-webhook"),
                enabled = nameValid && channels.any { it.id == selected } && !busy && !unconfirmed,
                busy = busy,
            )
        }
    }
}
