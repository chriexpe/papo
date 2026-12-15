// The custom embed editor (`docs/design.md` §6, embeds): stages a message's cards and hands the
// complete list to its owner. The rules are the SDK's (`embedIssues`).

@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.automirrored.outlined.ArrowForward
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.papo.sdk.generated.FfiEmbedInput
import com.papo.sdk.generated.FfiEmbedInputIssue
import com.papo.sdk.generated.FfiEmbedInputPart
import com.papo.sdk.generated.FfiEmbedInputProblem
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.EmbedFile
import io.github.chriexpe.papo.compose.composer.embedIssues
import io.github.chriexpe.papo.compose.composer.newEmbed
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ChipRow
import io.github.chriexpe.papo.compose.ui.common.ConfirmSheet
import io.github.chriexpe.papo.compose.ui.common.Confirmation
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.SettingsPageHeader
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/** The most custom embeds one message carries (the SDK's `MAX_EMBEDS`). */
private const val MAX_EMBEDS = 10

/**
 * The custom embed editor: the header pill with Cancel and Apply, the cards as a chip row with Add
 * card, Edit · Preview and the card's ← →, the backend's rules from the SDK under them. Cancel
 * discards the staged list; Apply hands the complete list to its owner at once.
 */
@Composable
internal fun EmbedDraftEditor(
    original: List<FfiEmbedInput>,
    files: List<EmbedFile>,
    onApply: (List<FfiEmbedInput>) -> Unit,
    onDismiss: () -> Unit,
    initialIndex: Int = 0,
    saving: Boolean = false,
    saveError: String = "",
    editingMessage: Boolean = false,
) {
    var drafts by remember { mutableStateOf(original.ifEmpty { listOf(newEmbed()) }) }
    var selected by rememberSaveable { mutableIntStateOf(initialIndex) }
    var preview by rememberSaveable { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }
    val issues = remember(drafts, files) { embedIssues(drafts, files) }
    val current = selected.coerceIn(0, (drafts.size - 1).coerceAtLeast(0))
    fun replace(next: List<FfiEmbedInput>) {
        if (!saving) drafts = next
    }
    fun close() {
        if (saving) return
        if (drafts == original || (original.isEmpty() && drafts == listOf(newEmbed()))) onDismiss()
        else confirmDiscard = true
    }
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Dialog(
        onDismissRequest = ::close,
        properties =
            DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        Box(Modifier.fillMaxSize().background(colors.surfaceContent)) {
            Column(
                Modifier.fillMaxSize().navigationBarsPadding().imePadding().testTag("embed-editor")
            ) {
                SettingsPageHeader(
                    ui(R.string.embed_editor_title),
                    scope = null,
                    onBack = ::close,
                    close = true,
                    closeLabel = ui(R.string.cancel),
                ) {
                    TextButton(
                        enabled = !saving && issues.isEmpty(),
                        onClick = { onApply(drafts) },
                    ) {
                        Text(
                            ui(if (editingMessage) R.string.save else R.string.embed_apply),
                            style = look.type.bodyStrong,
                            color =
                                if (!saving && issues.isEmpty()) colors.link else colors.textMuted,
                        )
                    }
                }
                // The cards, then Add card: one row that scrolls sideways (§3 chips).
                ChipRow {
                    drafts.indices.forEach { index ->
                        chip(
                            "card/$index",
                            { ui(R.string.embed_number, index + 1) },
                            selected = current == index,
                            onClick = { selected = index },
                        )
                    }
                    if (drafts.size < MAX_EMBEDS)
                        chip(
                            "add",
                            { ui(R.string.embed_add) },
                            selected = false,
                            onClick = {
                                replace(drafts + newEmbed())
                                selected = drafts.size - 1
                                preview = false
                            },
                            leading = {
                                Icon(
                                    Icons.Outlined.Add,
                                    null,
                                    Modifier.size(18.dp),
                                    tint = colors.textSecondary,
                                )
                            },
                        )
                }
                Row(
                    Modifier.fillMaxWidth()
                        .padding(horizontal = look.spaceLg, vertical = look.spaceSm),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    SegmentedControl(
                        listOf(false, true),
                        preview,
                        label = {
                            ui(if (it) R.string.embed_preview else R.string.embed_edit_tab)
                        },
                        onSelect = { preview = it },
                        modifier = Modifier.weight(1f),
                    )
                    if (drafts.size > 1) {
                        // Where a card cannot move, its arrow is left out; its place is kept.
                        MoveButton(
                            current > 0,
                            Icons.AutoMirrored.Outlined.ArrowBack,
                            ui(R.string.embed_move_before),
                        ) {
                            val next = drafts.toMutableList()
                            java.util.Collections.swap(next, current, current - 1)
                            replace(next)
                            selected = current - 1
                        }
                        MoveButton(
                            current < drafts.lastIndex,
                            Icons.AutoMirrored.Outlined.ArrowForward,
                            ui(R.string.embed_move_after),
                        ) {
                            val next = drafts.toMutableList()
                            java.util.Collections.swap(next, current, current + 1)
                            replace(next)
                            selected = current + 1
                        }
                    }
                }
                Column(
                    Modifier.weight(1f)
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = look.spaceLg, vertical = look.spaceSm),
                    verticalArrangement = Arrangement.spacedBy(look.spaceMd),
                ) {
                    if (saveError.isNotEmpty())
                        Text(saveError, style = look.type.small, color = colors.danger)
                    issues.forEach {
                        Text(embedIssueText(it), style = look.type.small, color = colors.danger)
                    }
                    if (drafts.isEmpty()) SettingsNote(ui(R.string.embed_no_cards))
                    else if (preview) {
                        SettingsNote(ui(R.string.embed_preview_note))
                        EmbedAuthoringPreview(drafts[current])
                    } else
                        key(current) {
                            EmbedForm(
                                drafts[current],
                                files,
                                onChange = { next ->
                                    replace(drafts.toMutableList().also { it[current] = next })
                                },
                            )
                            RowGroup {
                                row {
                                    SettingRow(
                                        ui(R.string.embed_remove),
                                        icon = Icons.Outlined.DeleteOutline,
                                        danger = true,
                                        onClick = {
                                            replace(
                                                drafts.filterIndexed { index, _ ->
                                                    index != current
                                                }
                                            )
                                            selected = (current - 1).coerceAtLeast(0)
                                        },
                                    )
                                }
                            }
                        }
                }
            }
            // Keep the staged cards mounted on failure, and hold edits and Back while the server
            // mutation is pending. The owner's unsent chat draft is never involved.
            if (saving)
                Box(
                    Modifier.fillMaxSize().background(colors.scrim).pointerInput(Unit) {
                        awaitPointerEventScope { while (true) awaitPointerEvent() }
                    },
                    contentAlignment = Alignment.Center,
                ) {
                    Row(
                        Modifier.clip(look.pillShape)
                            .background(colors.surfacePill)
                            .padding(horizontal = look.spaceLg, vertical = look.spaceMd),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
                    ) {
                        CircularProgressIndicator(
                            Modifier.size(20.dp),
                            color = colors.accent,
                            strokeWidth = 2.dp,
                        )
                        Text(
                            ui(R.string.saving),
                            style = look.type.body,
                            color = colors.textPrimary,
                        )
                    }
                }
        }
        if (confirmDiscard)
            ConfirmSheet(
                Confirmation(
                    question = ui(R.string.embed_discard_title),
                    message = ui(R.string.embed_discard_description),
                    action = ui(R.string.discard),
                ),
                onConfirm = onDismiss,
                onCancel = { confirmDiscard = false },
            )
    }
}

/** ← or → for the current card; one that cannot move keeps its place, empty. */
@Composable
private fun MoveButton(
    enabled: Boolean,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    onClick: () -> Unit,
) {
    if (enabled)
        IconButton(onClick = onClick) {
            Icon(icon, label, tint = PapoTheme.colors.textSecondary)
        }
    else Spacer(Modifier.size(48.dp))
}

/** One broken rule, as before: "Embed 2 · Title: at most 256 characters". */
private fun embedIssueText(issue: FfiEmbedInputIssue): String {
    val part =
        ui(
            when (issue.part) {
                FfiEmbedInputPart.TITLE -> R.string.embed_title
                FfiEmbedInputPart.DESCRIPTION -> R.string.embed_description
                FfiEmbedInputPart.SITE_NAME -> R.string.embed_site
                FfiEmbedInputPart.AUTHOR -> R.string.embed_author
                FfiEmbedInputPart.FOOTER -> R.string.embed_footer
                FfiEmbedInputPart.COLOUR -> R.string.embed_color
                FfiEmbedInputPart.LINK -> R.string.embed_url
                FfiEmbedInputPart.AUTHOR_LINK -> R.string.embed_author_url
                FfiEmbedInputPart.AUTHOR_ICON -> R.string.embed_author_icon
                FfiEmbedInputPart.IMAGE -> R.string.embed_image
                FfiEmbedInputPart.THUMBNAIL -> R.string.embed_thumbnail
                FfiEmbedInputPart.VIDEO -> R.string.embed_video
                FfiEmbedInputPart.FIELD_NAME -> R.string.embed_field_name
                FfiEmbedInputPart.FIELD_VALUE -> R.string.embed_field_value
                FfiEmbedInputPart.FIELDS -> R.string.embed_fields_label
                FfiEmbedInputPart.TOTAL_TEXT -> R.string.embed_total
                FfiEmbedInputPart.EMBEDS,
                FfiEmbedInputPart.EMBED,
                FfiEmbedInputPart.UNSUPPORTED -> R.string.embed_editor_title
            }
        )
    val reason =
        when (val problem = issue.problem) {
            is FfiEmbedInputProblem.TooLong -> ui(R.string.embed_limit, problem.limit.toInt())
            is FfiEmbedInputProblem.TooMany -> ui(R.string.embed_limit, problem.limit.toInt())
            FfiEmbedInputProblem.Colour -> ui(R.string.embed_invalid_color)
            FfiEmbedInputProblem.Attachment -> ui(R.string.embed_invalid_attachment)
            FfiEmbedInputProblem.MediaType -> ui(R.string.embed_invalid_mime)
            FfiEmbedInputProblem.Empty -> ui(R.string.embed_empty_card)
            FfiEmbedInputProblem.Link,
            FfiEmbedInputProblem.Unsupported -> ui(R.string.embed_invalid_url)
        }
    return ui(R.string.embed_issue, issue.embedIndex.toInt() + 1, part, reason)
}
