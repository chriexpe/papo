// The audit log's pieces (`docs/design.md` §8, Audit log): an entry's time and day, the deleted
// text a server kept, an entry as a row of its day's block, and a filter's choices in a sheet.

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAuditDeed
import com.papo.sdk.generated.FfiAuditEntry
import com.papo.sdk.generated.FfiAuditFamily
import com.papo.sdk.generated.FfiAuditValueView
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ChatBubbleOutline
import io.github.chriexpe.papo.compose.ui.icons.Dns
import io.github.chriexpe.papo.compose.ui.icons.EmojiEmotions
import io.github.chriexpe.papo.compose.ui.icons.PersonOutline
import io.github.chriexpe.papo.compose.ui.icons.Shield
import io.github.chriexpe.papo.compose.ui.icons.Tag
import io.github.chriexpe.papo.compose.ui.icons.Webhook
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

internal fun auditInstant(entry: FfiAuditEntry): Instant? =
    entry.event.atUs?.let { Instant.ofEpochMilli(it / 1000) }

internal fun auditDay(entry: FfiAuditEntry): String =
    auditInstant(entry)
        ?.atZone(ZoneId.systemDefault())
        ?.format(
            DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(AppLanguage.locale)
        )
        .orEmpty()

/** The message text a deletion kept, when the server's entry carries it (legacy's rule). */
internal fun deletedText(entry: FfiAuditEntry): String {
    if (entry.action != "message.delete") return ""
    val value = entry.metadata?.firstOrNull { it.name == "content" }?.value?.view()
    return (value as? FfiAuditValueView.Text)?.value.orEmpty()
}

/**
 * One audit event as a row of its day's block: the family's line icon in a circle (danger for what
 * removes something), the sentence in the desktop's words, the deleted text the server kept, and
 * the time.
 */
@Composable
internal fun AuditEntryRow(entry: FfiAuditEntry, sentence: List<AuditPiece>) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val deed = entry.event.deed
    val icon =
        when (entry.event.family) {
            FfiAuditFamily.CHANNELS -> Icons.Outlined.Tag
            FfiAuditFamily.ROLES -> Icons.Outlined.Shield
            FfiAuditFamily.MEMBERS -> Icons.Outlined.PersonOutline
            FfiAuditFamily.SERVER ->
                when (deed) {
                    is FfiAuditDeed.Emoji -> Icons.Outlined.EmojiEmotions
                    is FfiAuditDeed.Webhook -> Icons.Outlined.Webhook
                    else -> Icons.Outlined.Dns
                }
            else -> Icons.Outlined.ChatBubbleOutline
        }
    val danger = entry.event.removes
    Row(
        Modifier.fillMaxWidth()
            .clip(rowShape())
            .background(colors.surfaceTile)
            .padding(horizontal = look.spaceLg, vertical = look.spaceMd)
            .testTag("audit-entry-${entry.id}"),
        horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
    ) {
        Box(
            Modifier.size(36.dp).clip(CircleShape).background(colors.well),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                icon,
                null,
                Modifier.size(20.dp),
                tint = if (danger) colors.danger else colors.textSecondary,
            )
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(look.spaceXs)) {
            val text = buildAnnotatedString {
                sentence.forEach { piece ->
                    when (piece) {
                        is AuditPiece.Text -> append(piece.text)
                        is AuditPiece.Person ->
                            withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) {
                                append(piece.name)
                            }
                        is AuditPiece.Channel ->
                            withStyle(
                                SpanStyle(color = colors.link, fontWeight = FontWeight.Medium)
                            ) {
                                append(piece.name)
                            }
                        is AuditPiece.Name ->
                            withStyle(SpanStyle(fontWeight = FontWeight.SemiBold)) {
                                append(piece.name)
                            }
                    }
                }
            }
            SelectionContainer {
                Text(text, style = look.type.body, color = colors.textPrimary)
            }
            val kept = deletedText(entry)
            if (kept.isNotBlank())
                SelectionContainer {
                    Text(
                        "“$kept”",
                        style = look.type.small,
                        color = colors.textSecondary,
                    )
                }
        }
        Text(
            auditInstant(entry)
                ?.atZone(ZoneId.systemDefault())
                ?.format(
                    DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)
                        .withLocale(AppLanguage.locale)
                )
                .orEmpty(),
            style = look.type.small,
            color = colors.textMuted,
        )
    }
}

/**
 * A filter's choices in a sheet (Christian, 2026-12-12: chip choices open a sheet): a checked list;
 * a choice applies and closes the sheet.
 */
@Composable
internal fun AuditChoiceSheet(
    title: String,
    value: String,
    choices: List<Pair<String, String>>,
    onChange: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = PapoTheme.colors
    PapoSheet(onDismiss = onDismiss, title = title, rows = true) {
        Column(Modifier.verticalScroll(rememberScrollState())) {
            RowGroup {
                choices.forEach { (id, text) ->
                    row {
                        SettingRow(
                            text,
                            selected = id == value,
                            onClick = {
                                onChange(id)
                                onDismiss()
                            },
                        ) {
                            if (id == value)
                                Icon(
                                    Icons.Outlined.Check,
                                    null,
                                    Modifier.size(20.dp),
                                    tint = colors.link,
                                )
                        }
                    }
                }
            }
        }
    }
}
