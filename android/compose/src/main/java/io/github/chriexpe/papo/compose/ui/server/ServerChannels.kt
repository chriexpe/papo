// Server settings › Channels (papo-compose-design §8.1; `docs/design.md` §8): Create channel and
// Create category as rows that open a sheet, then every channel and category in the SDK's order,
// each moving up or down among its siblings with ↑ ↓ at its end. A channel opens its page, where
// each setting saves on its own (Christian, 2026-12-12): Name and Description in their sheets,
// Access › and Delete, which asks first. The SDK authorizes and applies every change.

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiChangeChannelPositionRequest
import com.papo.sdk.generated.FfiChannelItem
import com.papo.sdk.generated.FfiChannelKind
import com.papo.sdk.generated.FfiCreateChannelRequest
import com.papo.sdk.generated.FfiUpdateChannelRequest
import com.papo.sdk.generated.administrationChannelMoveGroup
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.TextSettingSheet
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.common.rowGroupItems
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ArrowDownward
import io.github.chriexpe.papo.compose.ui.icons.ArrowUpward
import io.github.chriexpe.papo.compose.ui.icons.CreateNewFolder
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.icons.Folder
import io.github.chriexpe.papo.compose.ui.icons.Tag
import io.github.chriexpe.papo.compose.ui.icons.VolumeUp
import io.github.chriexpe.papo.compose.ui.messages.emoji
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.SettingsColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsLazyColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** A channel name's longest length, in characters (the backend's). */
private const val CHANNEL_NAME_MOST = 32

/** A channel description's longest length, in characters (the backend's). */
private const val CHANNEL_TOPIC_MOST = 512

/** A ↑ or ↓ button's side: the touch target, kept when a direction is left out. */
private val MOVE_BUTTON = 48.dp

private fun String.characters() = codePointCount(0, length)

/** Why a name cannot be saved, or null. */
private fun channelNameProblem(name: String): String? {
    val trimmed = name.trim()
    return ui(R.string.server_name_rule, CHANNEL_NAME_MOST).takeIf {
        trimmed.isEmpty() || trimmed.characters() > CHANNEL_NAME_MOST
    }
}

/** A channel's kind, as its rows name it. */
private fun FfiChannelKind.label(): String =
    when (this) {
        FfiChannelKind.CATEGORY -> uiLabel("Category")
        FfiChannelKind.VOICE -> ui(R.string.voice_channel)
        else -> ui(R.string.text_channel)
    }

@Composable
internal fun ServerChannelList(scope: AccountScope, calls: AdminCalls, open: (String) -> Unit) {
    val channels = scope.channels.rows.items
    var creating by remember { mutableStateOf<FfiChannelKind?>(null) }
    SettingsLazyColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-channels")) {
        item {
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.create_channel),
                        icon = Icons.Outlined.Add,
                        onClick = { if (!calls.busy) creating = FfiChannelKind.TEXT },
                    )
                }
                row {
                    SettingRow(
                        ui(R.string.create_category),
                        icon = Icons.Outlined.CreateNewFolder,
                        onClick = { if (!calls.busy) creating = FfiChannelKind.CATEGORY },
                    )
                }
            }
        }
        if (channels.isEmpty())
            item { SettingsNote(ui(R.string.no_channels_yet_create_a_text_channel_to_get_started)) }
        else item { Spacer(Modifier.size(PapoTheme.look.spaceSm)) }
        rowGroupItems(channels, key = { it.id }) { channel ->
            ChannelRow(scope, calls, channels, channel) { open(channel.id) }
        }
    }
    creating?.let { kind -> CreateChannelSheet(scope, calls, kind) { creating = null } }
}

/**
 * One channel or category: its name, its kind (with its category), and ↑ ↓ among its siblings
 * (categories among categories, channels among one category's, as the SDK groups them).
 */
@Composable
private fun ChannelRow(
    scope: AccountScope,
    calls: AdminCalls,
    channels: List<FfiChannelItem>,
    channel: FfiChannelItem,
    onOpen: () -> Unit,
) {
    val category = channel.kind == FfiChannelKind.CATEGORY
    val group = administrationChannelMoveGroup(category, channel.parentId)
    val siblings = channels.filter {
        administrationChannelMoveGroup(it.kind == FfiChannelKind.CATEGORY, it.parentId) == group
    }
    val index = siblings.indexOfFirst { it.id == channel.id }
    fun move(to: FfiChannelItem) {
        val from = channel.position ?: return
        val target = to.position ?: return
        calls.run(ui(R.string.channel_moved)) {
            scope.session
                .operations()
                .moveChannel(
                    channel.id,
                    FfiChangeChannelPositionRequest(from, target, channel.parentId),
                )
        }
    }
    SettingRow(
        channel.name.orEmpty(),
        summary =
            if (category) channel.kind.label()
            else
                listOfNotNull(
                        channels.find { it.id == channel.parentId }?.name,
                        channel.kind.label(),
                    )
                    .joinToString(" · "),
        icon =
            when (channel.kind) {
                FfiChannelKind.CATEGORY -> Icons.Outlined.Folder
                FfiChannelKind.VOICE -> Icons.Outlined.VolumeUp
                else -> Icons.Outlined.Tag
            },
        onClick = onOpen,
    ) {
        // A direction it cannot go is left out; its place is kept so the arrows line up.
        if (index > 0)
            IconButton(enabled = !calls.busy, onClick = { move(siblings[index - 1]) }) {
                Icon(
                    Icons.Outlined.ArrowUpward,
                    ui(R.string.move_1_s_up, channel.name.orEmpty()),
                    tint = PapoTheme.colors.textSecondary,
                )
            }
        else Spacer(Modifier.size(MOVE_BUTTON))
        if (index >= 0 && index < siblings.lastIndex)
            IconButton(enabled = !calls.busy, onClick = { move(siblings[index + 1]) }) {
                Icon(
                    Icons.Outlined.ArrowDownward,
                    ui(R.string.move_1_s_down, channel.name.orEmpty()),
                    tint = PapoTheme.colors.textSecondary,
                )
            }
        else Spacer(Modifier.size(MOVE_BUTTON))
    }
}

/**
 * Create channel (Text · Voice) or Create category: the name, the type for a channel, and Create.
 * The sheet waits while the call runs; a failure keeps it open with one line in danger.
 */
@Composable
private fun CreateChannelSheet(
    scope: AccountScope,
    calls: AdminCalls,
    start: FfiChannelKind,
    onClose: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val coroutines = rememberCoroutineScope()
    val category = start == FfiChannelKind.CATEGORY
    var name by remember { mutableStateOf("") }
    var kind by remember { mutableStateOf(start) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val problem = channelNameProblem(name)
    PapoSheet(
        onDismiss = onClose,
        title = ui(if (category) R.string.create_category else R.string.create_channel),
        dismissible = !busy,
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(look.spaceMd)) {
            WellField(
                name,
                {
                    name = it
                    error = ""
                },
                ui(if (category) R.string.category_name else R.string.channel_name),
                Modifier.testTag("admin-channel-name"),
                enabled = !busy,
            )
            if (!category)
                SegmentedControl(
                    listOf(FfiChannelKind.TEXT, FfiChannelKind.VOICE),
                    kind,
                    label = {
                        if (it == FfiChannelKind.VOICE) uiLabel("Voice") else uiLabel("Text")
                    },
                    onSelect = { kind = it },
                    enabled = !busy,
                )
            val line = error.ifBlank { problem.takeIf { name.isNotEmpty() }.orEmpty() }
            if (line.isNotBlank()) Text(line, style = look.type.small, color = colors.danger)
            SheetButton(
                ui(if (category) R.string.create_category else R.string.create_channel),
                onClick = {
                    busy = true
                    error = ""
                    coroutines.launch {
                        try {
                            scope.session
                                .operations()
                                .createChannel(
                                    FfiCreateChannelRequest(
                                        name.trim(),
                                        when (kind) {
                                            FfiChannelKind.CATEGORY -> "category"
                                            FfiChannelKind.VOICE -> "voice"
                                            else -> "text"
                                        },
                                        null,
                                        null,
                                        null,
                                    )
                                )
                            calls.note(
                                ui(
                                    if (category) R.string.category_created
                                    else R.string.channel_created
                                )
                            )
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
                modifier = Modifier.fillMaxWidth().testTag("save-channel"),
                enabled = problem == null && !busy,
                busy = busy,
            )
        }
    }
}

/** Which of a channel's sheets is open. */
private enum class ChannelSheet {
    Name,
    Description,
    Delete,
}

/**
 * One channel or category's page: Name and (for a channel) Description, each in its sheet with the
 * server's emoji at hand; the type, fixed once created; Access ›; and Delete, last and separate,
 * which asks first.
 */
@Composable
internal fun ServerChannelEditor(
    scope: AccountScope,
    calls: AdminCalls,
    id: String,
    onDeleted: () -> Unit,
    openAccess: (String) -> Unit,
) {
    val channel = scope.channels.rows.items.firstOrNull { it.id == id }
    if (channel == null) {
        SettingsColumn { SettingsNote(ui(R.string.this_channel_no_longer_exists)) }
        return
    }
    val category = channel.kind == FfiChannelKind.CATEGORY
    val name = channel.name.orEmpty()
    val topic = channel.topic.orEmpty()
    var sheet by remember { mutableStateOf<ChannelSheet?>(null) }
    // The backend takes the name and the description together: each save sends the other as it is.
    suspend fun update(newName: String, newTopic: String) {
        scope.session
            .operations()
            .updateChannel(id, FfiUpdateChannelRequest(newName, newTopic.takeIf { !category }))
        calls.note(ui(R.string.channel_saved))
    }
    val nameTitle = ui(if (category) R.string.category_name else R.string.channel_name)
    SettingsColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-channel-editor")) {
        RowGroup {
            row {
                SettingRow(
                    nameTitle,
                    summary = name,
                    end = RowEnd.Edit,
                    target = "channel-name",
                    onClick = { if (!calls.busy) sheet = ChannelSheet.Name },
                )
            }
            if (!category)
                row {
                    SettingRow(
                        ui(R.string.description),
                        summary = topic.ifBlank { ui(R.string.not_set) },
                        end = RowEnd.Edit,
                        target = "channel-topic",
                        onClick = { if (!calls.busy) sheet = ChannelSheet.Description },
                    )
                }
            row {
                SettingRow(
                    ui(R.string.type),
                    summary =
                        "${channel.kind.label()} · ${ui(R.string.the_channel_type_is_fixed_after_creation)}",
                )
            }
        }
        if (!category)
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.channel_access),
                        summary = ui(R.string.read_send_moderate_and_connect_by_role),
                        icon = Icons.Outlined.Lock,
                        end = RowEnd.Opens(),
                        onClick = { openAccess(id) },
                    )
                }
            }
        RowGroup {
            row {
                SettingRow(
                    ui(if (category) R.string.delete_category else R.string.delete_channel),
                    icon = Icons.Outlined.DeleteOutline,
                    danger = true,
                    target = "channel-delete",
                    onClick = { if (!calls.busy) sheet = ChannelSheet.Delete },
                )
            }
        }
    }
    val close = { sheet = null }
    when (sheet) {
        ChannelSheet.Name ->
            TextSettingSheet(
                title = nameTitle,
                initial = name,
                placeholder = nameTitle,
                note = ui(R.string.up_to_32_characters),
                onSave = { update(it.trim(), topic) },
                onDismiss = close,
                validate = ::channelNameProblem,
                emoji = scope,
            )
        ChannelSheet.Description ->
            TextSettingSheet(
                title = ui(R.string.description),
                initial = topic,
                placeholder = ui(R.string.description),
                multiline = true,
                onSave = { update(name, it) },
                onDismiss = close,
                validate = { text ->
                    "${text.characters()} / $CHANNEL_TOPIC_MOST"
                        .takeIf {
                            text.characters() > CHANNEL_TOPIC_MOST
                        }
                },
                emoji = scope,
            )
        ChannelSheet.Delete ->
            AdministrationDelete(
                ui(R.string.delete_named, name.ifBlank { ui(R.string.channel) }),
                if (category) ui(R.string.this_removes_the_category_other_channels_remain_available)
                else ui(R.string.this_permanently_deletes_the_channel_and_its_messages),
                calls.busy,
                calls.error,
                close,
            ) {
                calls.run(
                    ui(R.string.channel_deleted),
                    done = {
                        sheet = null
                        onDeleted()
                    },
                ) {
                    scope.session.operations().deleteChannel(id)
                }
            }
        null -> {}
    }
}
