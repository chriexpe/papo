// One Activity row (papo-compose-design §9): avatar, name, where it happened (and the server when
// several are saved), the message in two lines at most with mentions as names, the time as the
// timeline writes it, unread lit with a dot; and an account's next older page. The list around
// them is `ActivityTab`'s.

package io.github.chriexpe.papo.compose.ui.navigation

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.displayName
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountInbox
import io.github.chriexpe.papo.compose.session.AccountInboxes
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.InboxEntry
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.avatarShape
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.conversation.timeLabel
import io.github.chriexpe.papo.compose.ui.icons.NotificationsNone
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.messages.messageId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlinx.coroutines.launch

/** One notification (§9): avatar, name, where, two lines of text, the time, unread lit. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun ActivityRow(
    entry: InboxEntry,
    scope: AccountScope?,
    server: String?,
    read: Boolean,
    onOpen: (channelId: String, messageId: String) -> Unit,
    onLongPress: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val view = entry.view
    val channelId = view.channelId
    val messageId = view.messageId
    val channel = scope?.channels?.rows?.items?.firstOrNull { it.id == channelId }
    val direct = scope?.directs?.rows?.items?.firstOrNull { it.channelId == channelId }
    val place =
        channel?.name?.let { ui(R.string.activity_in, it) }
            ?: direct?.let { ui(R.string.activity_dm) }
            ?: ""
    val author =
        view.externalAuthor?.name
            ?: view.authorId?.let { scope?.memberName(it) }
            ?: direct
                ?.takeIf { view.authorId == it.userId }
                ?.let { displayName(it.nickname, it.username) }
            ?: ui(R.string.someone)
    val canOpen = channelId != null && messageId != null && (channel != null || direct != null)
    val at = entry.atMillis
    val time = remember(at) { if (at > 0) timeLabel(at) else "" }
    val ink = remember(colors) { PreviewInk(colors.link, colors.accentSoft, colors.textMuted) }
    // Parsed once per message; laid out each time, so names that load later still show.
    val blocks = remember(view.messageContent) { previewBlocks(view.messageContent.orEmpty()) }
    val text = previewText(blocks, { scope?.memberName(it) }, ink)
    Row(
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(look.radiusPill))
            .background(
                if (read) androidx.compose.ui.graphics.Color.Transparent else colors.surfaceSelected
            )
            .combinedClickable(
                enabled = canOpen,
                onClickLabel = ui(R.string.open_notification_message),
                onLongClickLabel = if (read) null else ui(R.string.mark_notification_as_read),
                onLongClick = onLongPress,
            ) {
                if (canOpen && channelId != null && messageId != null) onOpen(channelId, messageId)
            }
            .semantics { stateDescription = if (read) uiLabel("Read") else ui(R.string.unread) }
            .padding(look.spaceMd)
            .testTag("notification-${entry.key}"),
        horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
    ) {
        val authorId = view.authorId
        if (authorId != null) UserAvatar(authorId, author, Modifier.size(40.dp))
        else
            Box(
                Modifier.size(40.dp).clip(avatarShape()).background(colors.well),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Outlined.NotificationsNone, null, tint = colors.textSecondary)
            }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(verticalAlignment = Alignment.Bottom) {
                Text(
                    author,
                    style = look.type.bodyStrong,
                    color = colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                Text(
                    listOfNotNull(place.ifBlank { null }, server).joinToString(" · "),
                    Modifier.padding(start = look.spaceSm).weight(1f, fill = false),
                    style = look.type.small,
                    color = colors.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Text(
                if (text.isEmpty())
                    androidx.compose.ui.text.AnnotatedString(ui(R.string.new_message))
                else text,
                style = look.type.body,
                color = colors.textSecondary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (!canOpen)
                Text(
                    ui(R.string.conversation_unavailable),
                    style = look.type.caption,
                    color = colors.textMuted,
                )
        }
        Column(
            horizontalAlignment = Alignment.End,
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            if (time.isNotEmpty())
                Text(
                    time,
                    style = look.type.caption,
                    color = colors.textMuted,
                    fontWeight = if (read) FontWeight.Normal else FontWeight.Medium,
                )
            if (!read) Box(Modifier.size(8.dp).background(colors.accent, CircleShape))
        }
    }
}

/** One account's next page: loaded as the list's end shows, or Retry after a failure. */
@Composable
internal fun OlderPage(
    inboxes: AccountInboxes,
    account: FfiAccountId,
    inbox: AccountInbox,
    serverName: String,
) {
    val look = PapoTheme.look
    val coroutines = rememberCoroutineScope()
    Column(
        Modifier.fillMaxWidth().padding(look.spaceLg),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(serverName, style = look.type.captionMedium, color = PapoTheme.colors.textMuted)
        if (inbox.failed)
            TextButton(
                enabled = !inbox.loading,
                onClick = {
                    coroutines.launch {
                        if (inbox.next != null) inboxes.more(account) else inboxes.reload()
                    }
                },
            ) {
                Text(ui(R.string.retry))
            }
        else {
            LaunchedEffect(account, inbox.next, inbox.loading) {
                if (!inbox.loading) inboxes.more(account)
            }
            TextButton(
                enabled = !inbox.loading,
                onClick = { coroutines.launch { inboxes.more(account) } },
            ) {
                if (inbox.loading)
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                else Text(ui(R.string.inbox_load_older))
            }
        }
    }
}
