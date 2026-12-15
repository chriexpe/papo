// Activity (papo-compose-design §9): every signed-in account's notifications in one list, under
// its own header pill (title, Mark all as read, All · Mentions · Direct), grouped by day as date
// separators write them. Opening a row marks it read; a long press offers Mark as read alone. The
// row is `ActivityRow`'s; the inbox, its pages, its loading and its read state are
// `AccountInboxes`'.

package io.github.chriexpe.papo.compose.ui.navigation

import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAccountId
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountInboxes
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.InboxEntry
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiQuantity
import io.github.chriexpe.papo.compose.ui.call.CallRowSlot
import io.github.chriexpe.papo.compose.ui.common.EmptyState
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SegmentedSize
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.dayLabel
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.DoneAll
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.server.labelId
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.labelId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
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
    var acting by remember { mutableStateOf<InboxEntry?>(null) }
    val failed = ui(R.string.couldn_t_mark_notification_as_read)
    // Opening a row leaves this tab, so its acknowledgement runs on the account's own scope.
    fun read(entry: InboxEntry) {
        val work = scopes[entry.view.account]?.work ?: coroutines
        work.launch { if (!inboxes.markRead(listOf(entry))) onFailure(failed) }
    }
    val entries = inboxes.entries
    val rows = entries.filter { it.matches(filter, scopes[it.view.account]) }
    val unread = entries.count { !inboxes.read(it) }
    val loading = inboxes.accounts.values.any { it.loading }
    Column(Modifier.fillMaxSize().testTag("activity")) {
        ActivityHeader(
            filter,
            onFilter = { filter = it },
            canMarkAll = unread > 0 && !inboxes.marking,
            marking = inboxes.marking,
            unread = unread,
            onMarkAll = { coroutines.launch { if (!inboxes.markLoaded()) onFailure(failed) } },
        )
        if (loading && entries.isEmpty())
            LinearProgressIndicator(Modifier.fillMaxWidth().padding(horizontal = look.spaceXl))
        LazyColumn(
            Modifier.weight(1f).glassBackdrop(LocalHaze.current).testTag("notification-list"),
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
                                    if (!inboxes.read(entry)) read(entry)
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
                            read(entry)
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
        shape = RoundedCornerShape(look.pillCorner(54.dp)),
    ) {
        Column {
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
                        if (marking)
                            CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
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
            // The call's place on this tab (papo-compose-design §2.1).
            CallRowSlot()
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
    if (atMillis <= 0) return null
    return Instant.ofEpochMilli(atMillis).atZone(ZoneId.systemDefault()).toLocalDate()
}
