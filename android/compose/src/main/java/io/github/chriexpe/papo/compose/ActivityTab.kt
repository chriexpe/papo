// Activity (papo-compose-design §9): every signed-in account's notifications in one list, under
// its own header pill (title, Mark all as read, All · Mentions · Direct). Rows, not cards, grouped
// by day as date separators write them; a mention reads as a name, times as the timeline writes
// them. Opening a row marks it read; a long press offers Mark as read alone. The inbox itself, its
// pages and its read state are `AccountInboxes`'.

package io.github.chriexpe.papo.compose

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.DoneAll
import androidx.compose.material.icons.outlined.NotificationsNone
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.displayName
import dev.chrisbanes.haze.hazeSource
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

/** Activity's filter (§9). */
internal enum class ActivityFilter(val labelId: Int) {
    All(R.string.activity_all),
    Mentions(R.string.activity_mentions),
    Direct(R.string.activity_direct),
}

/**
 * The Activity tab. [serverNames] name each account's server; [showServers] adds the name to a row
 * when two or more servers are saved (`docs/design.md` §8, D9). [bottom] is the bar's room.
 */
@Composable
internal fun ActivityTab(
    inboxes: AccountInboxes,
    scopes: Map<FfiAccountId, AccountScope>,
    serverNames: Map<FfiAccountId, String>,
    showServers: Boolean,
    bottom: Dp,
    onOpen: (FfiAccountId, String, String) -> Unit,
    onFailure: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val coroutines = rememberCoroutineScope()
    var filter by rememberSaveable { mutableStateOf(ActivityFilter.All) }
    var loading by remember { mutableStateOf(true) }
    var acting by remember { mutableStateOf<InboxEntry?>(null) }
    LaunchedEffect(inboxes) {
        loading = true
        inboxes.reload()
        loading = false
    }
    fun read(entries: List<InboxEntry>) {
        coroutines.launch {
            if (!inboxes.markRead(entries))
                onFailure(ui(R.string.couldn_t_mark_notification_as_read))
        }
    }
    val rows = inboxes.entries.filter { it.matches(filter, scopes[it.view.account]) }
    val unread = inboxes.entries.count { !inboxes.read(it) }
    Column(Modifier.fillMaxSize().testTag("activity")) {
        ActivityHeader(
            filter,
            onFilter = { filter = it },
            canMarkAll = unread > 0 && !inboxes.marking,
            marking = inboxes.marking,
            unread = unread,
            onMarkAll = {
                coroutines.launch {
                    if (!inboxes.markLoaded())
                        onFailure(ui(R.string.couldn_t_mark_notification_as_read))
                }
            },
        )
        LazyColumn(
            Modifier.weight(1f).hazeSource(LocalHaze.current).testTag("notification-list"),
            contentPadding = PaddingValues(look.spaceLg, look.spaceMd, look.spaceLg, bottom),
            verticalArrangement = Arrangement.spacedBy(look.spaceXs),
        ) {
            if (rows.isEmpty() && !loading && inboxes.accounts.values.none { it.failed })
                item {
                    EmptyState(
                        ui(R.string.all_quiet_for_now),
                        ui(R.string.notifications_from_your_signed_in_servers_will_appear_here),
                    )
                }
            rows
                .groupBy { it.day() }
                .forEach { (day, entries) ->
                    item("day/$day") {
                        Text(
                            day?.let(::dayLabel).orEmpty(),
                            Modifier.padding(
                                    start = look.spaceMd,
                                    top = look.spaceMd,
                                    bottom = look.spaceXs,
                                )
                                .semantics { heading() },
                            style = look.type.captionMedium,
                            color = colors.textMuted,
                        )
                    }
                    items(entries, key = { it.key }) { entry ->
                        val scope = scopes[entry.view.account]
                        CompositionLocalProvider(LocalAccountScope provides scope) {
                            ActivityRow(
                                entry,
                                scope,
                                server = if (showServers) serverNames[entry.view.account] else null,
                                read = inboxes.read(entry),
                                onOpen = { channel, message ->
                                    if (!inboxes.read(entry)) read(listOf(entry))
                                    onOpen(entry.view.account, channel, message)
                                },
                                onLongPress = { if (!inboxes.read(entry)) acting = entry },
                            )
                        }
                    }
                }
            items(
                inboxes.accounts.entries
                    .filter { it.value.next != null || it.value.failed }
                    .map { it.key to it.value },
                key = { "page/${it.first.serverId}/${it.first.userId}" },
            ) { (account, inbox) ->
                OlderPage(inboxes, account, inbox, serverNames[account].orEmpty())
            }
        }
    }
    acting?.let { entry ->
        PapoSheet(onDismiss = { acting = null }, rows = true) {
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.mark_notification_as_read),
                        icon = Icons.Outlined.DoneAll,
                        onClick = {
                            acting = null
                            read(listOf(entry))
                        },
                    )
                }
            }
        }
    }
}

/** Activity's own header pill (Christian, 2026-12-12): title, Mark all, and the filter. */
@Composable
private fun ActivityHeader(
    filter: ActivityFilter,
    onFilter: (ActivityFilter) -> Unit,
    canMarkAll: Boolean,
    marking: Boolean,
    unread: Int,
    onMarkAll: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    GlassPill(
        Modifier.fillMaxWidth()
            .statusBarsPadding()
            .padding(horizontal = look.spaceLg, vertical = look.spaceMd),
        radius = 27,
    ) {
        Column(Modifier.padding(look.spaceSm)) {
            Row(
                Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(start = look.spaceMd),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    ui(R.string.nav_activity),
                    Modifier.weight(1f).semantics { heading() },
                    style = look.type.title,
                    color = colors.textPrimary,
                )
                IconButton(
                    onClick = onMarkAll,
                    enabled = canMarkAll,
                    modifier =
                        Modifier.testTag("mark-loaded-notifications").semantics {
                            contentDescription = uiQuantity(R.plurals.inbox_mark_loaded, unread)
                        },
                ) {
                    if (marking) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                    else
                        Icon(
                            Icons.Outlined.DoneAll,
                            null,
                            tint = if (canMarkAll) colors.textSecondary else colors.textMuted,
                        )
                }
            }
            SegmentedControl(
                ActivityFilter.entries,
                filter,
                label = { ui(it.labelId) },
                onSelect = onFilter,
                size = SegmentedSize.InPill,
            )
        }
    }
}

/** One notification (§9): avatar, name, where, two lines of text, the time, unread lit. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ActivityRow(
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
    val at = isoMillis(view.createdAt)
    val ink = PreviewInk(colors.link, colors.accentSoft, colors.textMuted)
    val text =
        remember(view.messageContent, scope, ink) {
            previewText(view.messageContent.orEmpty(), { scope?.memberName(it) }, ink)
        }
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
                if (channelId != null && messageId != null) onOpen(channelId, messageId)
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
            if (at > 0)
                Text(
                    timeLabel(at),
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
private fun OlderPage(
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

/** Whether [this] belongs under [filter]: a mention of you, or a direct message. */
private fun InboxEntry.matches(filter: ActivityFilter, scope: AccountScope?): Boolean =
    when (filter) {
        ActivityFilter.All -> true
        ActivityFilter.Mentions -> view.actualMention
        ActivityFilter.Direct ->
            scope?.directs?.rows?.items?.any { it.channelId == view.channelId } == true
    }

/** The local day it arrived, for the day groups; null when the server gave no time. */
private fun InboxEntry.day(): LocalDate? {
    val at = isoMillis(view.createdAt)
    if (at <= 0) return null
    return Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).toLocalDate()
}
