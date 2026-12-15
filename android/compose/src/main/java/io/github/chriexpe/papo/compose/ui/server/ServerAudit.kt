// Server settings › Audit log (`docs/design.md` §8): the person search, a row of filter chips
// (Deleted messages, Type ⌄, Channel ⌄, Date ⌄, Clear filters), and the events by day.

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiAuditCursor
import com.papo.sdk.generated.FfiAuditEntry
import com.papo.sdk.generated.FfiAuditFamily
import com.papo.sdk.generated.FfiAuditRequest
import com.papo.sdk.generated.FfiChannelKind
import com.papo.sdk.generated.FfiOperationValue
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.ChipRow
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.rowGroupItems
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.navigation.SettingsSearchField
import io.github.chriexpe.papo.compose.ui.settings.SettingsError
import io.github.chriexpe.papo.compose.ui.settings.SettingsLazyColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.searchFold
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Microseconds in a day, for Last 7 days and Last 30 days. */
private const val DAY_US = 86_400L * 1_000_000

/**
 * The server's audit log: the person search, the filter chips (each choice in a sheet, Christian
 * 2026-12-12), then each event as a sentence in desktop's words, by day, with older pages on
 * request. The backend reads deleted messages (as the action), the date and the channel; the person
 * and the type are matched on what was read, as desktop does.
 */
@Composable
internal fun ServerAudit(scope: AccountScope) {
    var person by rememberSaveable { mutableStateOf("") }
    // One Type choice, as before: "deleted" asks the server for deleted messages; a family is
    // matched on what was read.
    var kind by rememberSaveable { mutableStateOf("all") }
    val deleted = kind == "deleted"
    var channel by rememberSaveable { mutableStateOf("") }
    var period by rememberSaveable { mutableStateOf("all") }
    var rows by remember { mutableStateOf<List<FfiAuditEntry>>(emptyList()) }
    var cursor by remember { mutableStateOf<FfiAuditCursor?>(null) }
    var loading by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var generation by remember { mutableIntStateOf(0) }
    val coroutines = rememberCoroutineScope()
    fun request(): FfiAuditRequest {
        val now = System.currentTimeMillis() * 1000
        val since =
            when (period) {
                "today" ->
                    java.time.LocalDate.now()
                        .atStartOfDay(ZoneId.systemDefault())
                        .toInstant()
                        .toEpochMilli() * 1000
                "week" -> now - 7 * DAY_US
                "month" -> now - 30 * DAY_US
                else -> null
            }
        return FfiAuditRequest(
            action = if (deleted) "message.delete" else null,
            actor = null,
            entityType = null,
            since = since?.let { Instant.ofEpochMilli(it / 1000).toString() },
            until = null,
            order = null,
            channel = channel.ifEmpty { null },
            deletions = null,
        )
    }
    suspend fun fetch(reset: Boolean) {
        val asked = generation
        loading = true
        failed = false
        try {
            val result =
                scope.session.operations().auditLogs(request(), if (reset) null else cursor)
            val page = (result.value as? FfiOperationValue.Audit)?.value
            if (asked == generation && page != null) {
                rows =
                    if (reset) page.entries
                    else {
                        // An entry without an id is never taken for another one.
                        val seen = rows.mapNotNull { it.id }.toSet()
                        rows + page.entries.filter { it.id == null || it.id !in seen }
                    }
                cursor = page.next
            }
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            if (asked == generation) failed = true
        } finally {
            if (asked == generation) loading = false
        }
    }
    LaunchedEffect(deleted, channel, period) {
        generation++
        rows = emptyList()
        cursor = null
        loading = true
        delay(250)
        fetch(true)
    }
    val names =
        AuditNames(
            person = scope::memberName,
            byUsername = { username ->
                scope.roster.firstOrNull { it.username == username }?.name
            },
            channel = { id -> scope.channels.rows.items.firstOrNull { it.id == id }?.name },
            role = { id -> scope.roles.firstOrNull { it.id == id }?.name },
        )
    val catalog = remember { AuditCatalog.of() }
    val wanted = searchFold(person.trim().removePrefix("@"))
    val shown = rows.filter { entry ->
        val familyMatches =
            kind == "all" || deleted || entry.event.family?.name?.lowercase() == kind
        val personMatches =
            wanted.isEmpty() ||
                listOfNotNull(
                        entry.event.actor,
                        entry.event.actor?.let(names.byUsername),
                        entry.event.target,
                        entry.event.target?.let(names.person),
                    )
                    .any { searchFold(it).contains(wanted) }
        familyMatches && personMatches
    }
    // Which filter's choices are open in a sheet.
    var choosing by remember { mutableStateOf<String?>(null) }
    val typeChoices =
        listOf(
            "all" to uiLabel("All"),
            "deleted" to ui(R.string.deleted_messages),
            FfiAuditFamily.MESSAGES.name.lowercase() to ui(R.string.messages),
            FfiAuditFamily.CHANNELS.name.lowercase() to uiLabel("Channels"),
            FfiAuditFamily.ROLES.name.lowercase() to uiLabel("Roles"),
            FfiAuditFamily.MEMBERS.name.lowercase() to uiLabel("People"),
            FfiAuditFamily.SERVER.name.lowercase() to ui(R.string.server),
        )
    val channelChoices =
        listOf("" to uiLabel("All")) +
            scope.channels.rows.items
                .filter { it.kind != FfiChannelKind.CATEGORY }
                .map { it.id to it.name.orEmpty() }
    val dateChoices =
        listOf(
            "all" to ui(R.string.audit_date_any),
            "today" to ui(R.string.audit_date_today),
            "week" to ui(R.string.audit_date_week),
            "month" to ui(R.string.audit_date_month),
        )
    val filtered = kind != "all" || channel.isNotEmpty() || period != "all"
    val colors = PapoTheme.colors
    // The entries by day, each day a block of rows under its date.
    val days = shown.groupBy(::auditDay).toList()
    SettingsLazyColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-audit")) {
        item {
            SettingsSearchField(
                person,
                { person = it },
                placeholder = ui(R.string.name_username_or_id),
                clearLabel = ui(R.string.clear_person_filter),
                modifier = Modifier.testTag("audit-person-search"),
            )
        }
        item {
            // A chip is lit when its filter is not at its default; a choice opens a sheet.
            ChipRow(contentPadding = PaddingValues(vertical = PapoTheme.look.spaceSm)) {
                chip(
                    "deleted",
                    { ui(R.string.deleted_messages) },
                    selected = deleted,
                    onClick = { kind = if (deleted) "all" else "deleted" },
                )
                chip(
                    "type",
                    {
                        typeChoices.find { it.first == kind && kind != "all" }?.second
                            ?: ui(R.string.type)
                    },
                    selected = kind != "all" && !deleted,
                    onClick = { choosing = "type" },
                    opensChoice = true,
                )
                chip(
                    "channel",
                    {
                        channelChoices.find { it.first == channel && channel.isNotEmpty() }?.second
                            ?: ui(R.string.channel)
                    },
                    selected = channel.isNotEmpty(),
                    onClick = { choosing = "channel" },
                    opensChoice = true,
                )
                chip(
                    "date",
                    {
                        dateChoices.find { it.first == period && period != "all" }?.second
                            ?: ui(R.string.date)
                    },
                    selected = period != "all",
                    onClick = { choosing = "date" },
                    opensChoice = true,
                )
                if (filtered)
                    chip(
                        "clear",
                        { ui(R.string.clear_filters) },
                        selected = false,
                        onClick = {
                            kind = "all"
                            channel = ""
                            period = "all"
                        },
                    )
            }
        }
        if (loading)
            item {
                LinearProgressIndicator(
                    Modifier.fillMaxWidth(),
                    color = colors.accent,
                    trackColor = colors.well,
                )
            }
        if (failed)
            item {
                SettingsError(ui(R.string.couldn_t_load_the_audit_log)) {
                    if (!loading) coroutines.launch { fetch(cursor == null) }
                }
            }
        if (!loading && !failed && shown.isEmpty())
            item {
                SettingsNote(
                    if (person.isBlank() && !filtered) ui(R.string.no_server_activity_yet)
                    else ui(R.string.no_matching_activity_in_these_entries)
                )
            }
        days.forEachIndexed { dayIndex, (day, entries) ->
            rowGroupItems(
                entries.mapIndexed { index, entry -> Triple(dayIndex, index, entry) },
                key = { (d, i, entry) -> "entry/$d/$i/${entry.id}" },
                label = day,
            ) { (_, _, entry) ->
                AuditEntryRow(entry, auditSentence(entry.event, names, catalog))
            }
        }
        if (cursor != null)
            item {
                RowGroup(Modifier.padding(top = PapoTheme.look.spaceMd)) {
                    row {
                        SettingRow(
                            if (loading) ui(R.string.loading) else ui(R.string.load_older_activity),
                            Modifier.testTag("audit-load-more"),
                            onClick = { if (!loading) coroutines.launch { fetch(false) } },
                        )
                    }
                }
            }
    }
    when (choosing) {
        "type" ->
            AuditChoiceSheet(ui(R.string.type), kind, typeChoices, { kind = it }) {
                choosing = null
            }
        "channel" ->
            AuditChoiceSheet(ui(R.string.channel), channel, channelChoices, { channel = it }) {
                choosing = null
            }
        "date" ->
            AuditChoiceSheet(ui(R.string.date), period, dateChoices, { period = it }) {
                choosing = null
            }
    }
}
