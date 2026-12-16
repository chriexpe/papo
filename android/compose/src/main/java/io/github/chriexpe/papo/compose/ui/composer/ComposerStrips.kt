// What sits on the composer's text pill besides the field: the reply and edit bars, the custom
// cards waiting to be sent, and the progress pill while an original or earlier unread loads.
// The composer bar places them; the state they show is the composer's.

package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiTimelineItem
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.ConversationComposer
import io.github.chriexpe.papo.compose.composer.embedFiles
import io.github.chriexpe.papo.compose.composer.embedIssues
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.rememberAccountSwitches
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiQuantity
import io.github.chriexpe.papo.compose.ui.common.ChipRow
import io.github.chriexpe.papo.compose.ui.common.ChipSize
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.ViewAgenda
import io.github.chriexpe.papo.compose.ui.icons.WarningAmber
import io.github.chriexpe.papo.compose.ui.icons.automirrored.Reply
import io.github.chriexpe.papo.compose.ui.messages.messageItem
import io.github.chriexpe.papo.compose.ui.messages.snippetText
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** A bar on top of the field (reply, edit): its icon, its line, and ✕. */
@Composable
internal fun ComposerBar(
    icon: ImageVector,
    text: String,
    closeLabel: String,
    onClose: () -> Unit,
    tag: String,
    modifier: Modifier = Modifier,
    closeEnabled: Boolean = true,
    beforeClose: (@Composable () -> Unit)? = null,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Row(
        modifier.fillMaxWidth().testTag(tag).padding(start = 16.dp, top = look.spaceXs),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, Modifier.size(16.dp), tint = colors.link)
        Text(
            text,
            Modifier.weight(1f).padding(start = look.spaceMd),
            style = look.type.smallMedium,
            color = colors.textSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        beforeClose?.invoke()
        IconButton(onClick = onClose, enabled = closeEnabled) {
            Icon(Icons.Outlined.Close, closeLabel, Modifier.size(18.dp), tint = colors.textMuted)
        }
    }
}

/**
 * The reply bar: "Reply to name: text", a tap opening the original, and the @ switch (whether the
 * reply notifies its author), left out when replying to yourself (`docs/design.md` §11).
 */
@Composable
internal fun ReplyBar(
    scope: AccountScope,
    composer: ConversationComposer,
    rows: List<FfiTimelineItem>,
    onOpenOriginal: (String) -> Unit,
) {
    val reply = composer.reply ?: return
    val original =
        remember(rows.size, reply) {
            rows.firstNotNullOfOrNull { row ->
                (row as? FfiTimelineItem.Message)
                    ?.takeIf { it.id == reply }
                    ?.let { scope.replyOriginal(it) }
            }
        }
    // A draft saved before the choice existed starts at the account's setting, as a new reply does.
    val mention = composer.notifyReply ?: rememberAccountSwitches(scope)?.notifyReply ?: true
    ComposerBar(
        Icons.AutoMirrored.Outlined.Reply,
        original?.line ?: ui(R.string.reply_to_message),
        ui(R.string.cancel_reply),
        onClose = { composer.replyTo(null) },
        tag = "composer-reply",
        beforeClose =
            if (original != null && !original.mine) {
                { MentionSwitch(original.author, mention) { composer.mentionInReply(!mention) } }
            } else null,
        modifier =
            Modifier.clickable(
                role = Role.Button,
                onClickLabel = ui(R.string.open_original_message),
            ) {
                onOpenOriginal(reply)
            },
    )
}

/** The custom cards waiting with the message, and whether they need attention. */
@Composable
internal fun EmbedsChip(composer: ConversationComposer, onOpen: () -> Unit) {
    if (composer.embeds.isEmpty()) return
    val valid = embedIssues(composer.embeds, composer.tiles.embedFiles()).isEmpty()
    val label =
        uiQuantity(
            if (valid) R.plurals.embed_draft_count else R.plurals.embed_draft_needs_attention,
            composer.embeds.size,
        )
    ChipRow(
        Modifier.testTag("composer-embeds"),
        contentPadding = PaddingValues(horizontal = 12.dp),
    ) {
        chip(
            "embeds",
            label = { label },
            selected = false,
            onClick = onOpen,
            size = ChipSize.InPicker,
            leading = {
                Icon(
                    if (valid) Icons.Outlined.ViewAgenda else Icons.Outlined.WarningAmber,
                    null,
                    Modifier.size(16.dp),
                    tint = if (valid) PapoTheme.colors.textSecondary else PapoTheme.colors.warning,
                )
            },
        )
    }
}

/** Loading earlier unread messages, or opening an original: progress with Cancel. */
@Composable
internal fun OpeningPill(seeking: Boolean, onCancel: () -> Unit) {
    val look = PapoTheme.look
    GlassPill(Modifier.fillMaxWidth().padding(bottom = 8.dp), shape = look.pillShape) {
        Row(
            Modifier.padding(start = 16.dp, end = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
            Text(
                if (seeking) ui(R.string.loading_earlier_unread_messages)
                else ui(R.string.opening_original_message),
                style = look.type.small,
                modifier = Modifier.weight(1f),
            )
            TextButton(onClick = onCancel) {
                Text(ui(R.string.cancel), color = PapoTheme.colors.link)
            }
        }
    }
}

/** The message a reply answers, as the reply bar shows it: its "Reply to name: text" line. */
private class ReplyOriginalLine(val line: String, val author: String, val mine: Boolean)

private fun AccountScope.replyOriginal(row: FfiTimelineItem.Message): ReplyOriginalLine {
    val item = messageItem(row)
    val author =
        if (item.personAuthor) memberName(item.authorId) ?: ui(R.string.someone) else item.author
    return ReplyOriginalLine(
        ui(R.string.reply_to_1_s_2_s, author, snippetText(row.message.snippet(row.content))),
        author,
        item.mine,
    )
}

/**
 * The reply bar's @: on, the link colour on `accent.soft`; off, `text.muted` with a `line.subtle`
 * border (`docs/design.md` §11). TalkBack hears "Mention name" and its state.
 */
@Composable
private fun MentionSwitch(author: String, on: Boolean, onToggle: () -> Unit) {
    val colors = PapoTheme.colors
    val shape = RoundedCornerShape(50)
    Box(
        Modifier.padding(start = 8.dp)
            .heightIn(min = 32.dp)
            .clip(shape)
            .background(if (on) colors.accentSoft else Color.Transparent, shape)
            .border(1.dp, if (on) Color.Transparent else colors.lineSubtle, shape)
            .toggleable(value = on, role = Role.Switch, onValueChange = { onToggle() })
            .semantics { contentDescription = ui(R.string.mention_named, author) }
            .padding(horizontal = 12.dp, vertical = 4.dp)
            .testTag("composer-reply-mention"),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            "@",
            style = PapoTheme.look.type.smallMedium,
            color = if (on) colors.link else colors.textMuted,
        )
    }
}
