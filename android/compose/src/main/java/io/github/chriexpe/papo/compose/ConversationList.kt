@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

package io.github.chriexpe.papo.compose

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.layout.LazyLayoutCacheWindow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.outlined.FilterAlt
import androidx.compose.material3.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.papo.sdk.generated.FfiChannelItem
import com.papo.sdk.generated.FfiChannelKind
import com.papo.sdk.generated.FfiConnectionState
import com.papo.sdk.generated.FfiMemberItem
import com.papo.sdk.generated.displayName
import dev.chrisbanes.haze.hazeSource
import kotlinx.coroutines.launch

@Composable
internal fun ConversationList(
    scope: AccountScope,
    header: @Composable () -> Unit,
    bottom: Dp,
    onOpen: (String) -> Unit,
    onOpenMessage: (channelId: String, messageId: String) -> Unit,
    onProfile: (String) -> Unit,
) {
    val dimensions = LocalUiDimensions.current
    val runningCall by callImageState()
    // A server owns its search; changing accounts never leaks terms.
    var query by
        rememberSaveable(scope.account, stateSaver = TextFieldValue.Saver) {
            mutableStateOf(TextFieldValue())
        }
    var focused by remember { mutableStateOf(false) }
    val searching = query.text.isNotBlank()
    val resultsList =
        rememberLazyListState(
            cacheWindow =
                remember { LazyLayoutCacheWindow(aheadFraction = 2f, behindFraction = 2f) }
        )
    val keyboard = LocalSoftwareKeyboardController.current
    val focus = LocalFocusManager.current
    BackHandler(searching) {
        query = TextFieldValue()
        focus.clearFocus()
        keyboard?.hide()
    }
    val connection = scope.connection
    val search = rememberMessageSearch(scope, query.text)
    val picks = if (focused && searching) search.picks(query.selection.end) else emptyList()
    var selectedResult by remember(scope) { mutableStateOf<Pair<String, MessageItem>?>(null) }
    // The channel whose long-press sheet is open.
    var channelActions by remember(scope) { mutableStateOf<String?>(null) }
    val coroutines = rememberCoroutineScope()
    Column(Modifier.fillMaxSize().statusBarsPadding().imePadding()) {
        header()
        if (connection != null && connection !is FfiConnectionState.Online)
            ConnectionBanner(
                if (connection is FfiConnectionState.Offline) "offline" else "connecting"
            ) {
                runCatching { scope.session.reconnect() }
            }
        OutlinedTextField(
            query,
            { query = it },
            placeholder = { Text(ui(R.string.search_channels_people_messages)) },
            leadingIcon = { Icon(Icons.Outlined.Search, null) },
            trailingIcon =
                if (query.text.isNotEmpty())
                    ({
                        IconButton(onClick = { query = TextFieldValue() }) {
                            Icon(Icons.Outlined.Close, ui(R.string.clear_search))
                        }
                    })
                else null,
            singleLine = true,
            shape = RoundedCornerShape(24.dp),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions =
                KeyboardActions(
                    onSearch = {
                        val first = picks.firstOrNull()
                        if (first != null) query = search.apply(query, first)
                        else {
                            focus.clearFocus()
                            keyboard?.hide()
                        }
                    }
                ),
            modifier =
                Modifier.fillMaxWidth()
                    .padding(horizontal = dimensions.screenPadding, vertical = 8.dp)
                    .testTag("global-search")
                    .onFocusChanged { focused = it.isFocused },
        )
        if (picks.isNotEmpty())
            Surface(
                Modifier.padding(horizontal = dimensions.screenPadding).fillMaxWidth(),
                shape = RoundedCornerShape(18.dp),
                color = MaterialTheme.colorScheme.surfaceContainer,
            ) {
                LazyColumn(Modifier.heightIn(max = 216.dp).testTag("search-suggestions")) {
                    items(picks, key = { it.binding }) { pick ->
                        ListItem(
                            headlineContent = {
                                Text(pick.label, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            },
                            supportingContent = pick.detail?.let { { Text(it, maxLines = 1) } },
                            leadingContent = { Icon(Icons.Outlined.FilterAlt, null) },
                            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                            modifier = Modifier.clickable { query = search.apply(query, pick) },
                        )
                    }
                }
            }
        val needle =
            if (searching && ':' !in query.text)
                query.text.trim().removePrefix("@").removePrefix("#")
            else ""
        // Recomputed only when the SDK publishes channel edits, not on every recomposition.
        val layout by
            remember(scope) { derivedStateOf { channelLayout(scope.channels.rows.items) } }
        val hits = search.batch?.items.orEmpty()
        Box(Modifier.weight(1f)) {
            MessageResultsMediaHost(
                resultsList,
                hits.map { "message/${it.hashCode()}" },
                scope.account.toString(),
            ) { active, onPlayer, visible ->
                LazyColumn(
                    state = resultsList,
                    modifier =
                        Modifier.fillMaxSize()
                            .hazeSource(LocalHaze.current)
                            .testTag("conversation-results"),
                    contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = bottom),
                ) {
                    if (searching) {
                        val channels = layout.filter {
                            it.kind == FfiChannelKind.TEXT &&
                                needle.isNotBlank() &&
                                it.name.orEmpty().contains(needle, true)
                        }
                        val people =
                            scope.members.everyone.filter {
                                val person = it.member
                                person.id != scope.account.userId &&
                                    (needle.isNotBlank() || query.text.trim() == "@") &&
                                    (person.name.contains(needle, true) ||
                                        person.username.orEmpty().contains(needle, true))
                            }
                        if (channels.isNotEmpty()) item { SearchHeading("Channels") }
                        items(channels, key = { "channel/${it.id}" }) {
                            ChannelItem(it, scope.badgeOf(it), onOpen)
                        }
                        if (people.isNotEmpty()) item { SearchHeading("People") }
                        items(people, key = { "person/${it.member.id}" }) {
                            PersonItem(it.member, onProfile)
                        }
                        item { SearchHeading("Messages") }
                        val online = connection is FfiConnectionState.Online
                        when {
                            !online ->
                                item {
                                    SearchNotice(
                                        ui(R.string.connect_to_search_messages_across_this_server)
                                    )
                                }
                            !search.runnable ->
                                item {
                                    SearchNotice(
                                        ui(R.string.complete_a_filter_above_or_enter_a_search_term)
                                    )
                                }
                            search.loading && search.batch == null ->
                                item {
                                    Box(
                                        Modifier.fillMaxWidth().padding(24.dp),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        CircularProgressIndicator(Modifier.size(24.dp))
                                    }
                                }
                            search.failed && search.batch == null ->
                                item { SearchNotice(ui(R.string.couldn_t_search_messages)) }
                            search.batch != null && hits.isEmpty() && !search.loading ->
                                item { SearchNotice(ui(R.string.no_matching_messages)) }
                        }
                        items(hits.size, key = { "message/${hits[it].hashCode()}" }) { index ->
                            val hit = hits[index]
                            val shownHit = remember(hit) { hit.snapshot() }
                            val message =
                                remember(hit) {
                                    scope.standaloneItem(shownHit.message, shownHit.content)
                                } ?: return@items
                            val row = "message/${hit.hashCode()}"
                            CompositionLocalProvider(
                                LocalMediaRowId provides row,
                                LocalTimelineMediaVisible provides (row in visible),
                            ) {
                                MessageResultCard(
                                    message,
                                    shownHit.channelName.orEmpty(),
                                    pinned = false,
                                    active,
                                    onPlayer,
                                    onOpen = {
                                        focus.clearFocus()
                                        keyboard?.hide()
                                        val target = search.target(hit)
                                        onOpenMessage(
                                            target?.channelId ?: shownHit.channelId,
                                            target?.messageId ?: message.id,
                                        )
                                    },
                                    onActions = { selectedResult = shownHit.channelId to message },
                                    tag = "search-hit-${message.id}",
                                    modifier = Modifier.padding(horizontal = 4.dp, vertical = 6.dp),
                                )
                            }
                        }
                        if (search.batch?.next != null)
                            item {
                                TextButton(
                                    onClick = { coroutines.launch { search.more() } },
                                    enabled = !search.loading,
                                    modifier = Modifier.fillMaxWidth(),
                                ) {
                                    Text(ui(R.string.load_more_messages))
                                }
                            }
                    } else {
                        if (layout.isEmpty())
                            item {
                                EmptyState(
                                    ui(R.string.a_little_quiet_here),
                                    ui(R.string.your_text_channels_will_appear_here),
                                )
                            }
                        items(layout, key = { it.id }) { channel ->
                            if (channel.kind == FfiChannelKind.CATEGORY)
                                SearchHeading(channel.name.orEmpty().uppercase())
                            else {
                                val call =
                                    if (channel.kind == FfiChannelKind.VOICE)
                                        ChannelCall(
                                            scope.voice.people(channel.id),
                                            youHere = runningCall?.isIn(scope, channel.id) == true,
                                        )
                                    else null
                                ChannelItem(
                                    channel,
                                    scope.badgeOf(channel),
                                    onOpen,
                                    onSettings = { channelActions = it },
                                    muted = scope.channelMute(channel.id) != null,
                                    call = call,
                                )
                                if (!call?.people.isNullOrEmpty())
                                    CallChannelPeople(
                                        call.people,
                                        indent = channelNameIndent(),
                                        onPerson = onProfile,
                                        onMore = { onOpen(channel.id) },
                                    )
                            }
                        }
                    }
                }
                selectedResult?.let { (channelId, message) ->
                    ResultMessageActions(scope, channelId, message, null) { selectedResult = null }
                }
                channelActions?.let { id ->
                    scope.channels.rows.items
                        .firstOrNull { it.id == id }
                        ?.let { channel ->
                            ChannelActionsSheet(scope, channel) { channelActions = null }
                        } ?: run { channelActions = null }
                }
            }
        }
    }
}

/** A channel's badge: the list's own evidence, which the SDK keeps in step with its row. */
internal fun AccountScope.badgeOf(channel: FfiChannelItem) = ConversationBadge.of(channel.badges)

/** A member's name as the app shows it: nickname, else username. */
internal val FfiMemberItem.name: String
    get() = displayName(nickname, username) ?: username.orEmpty()

@Composable
private fun SearchHeading(text: String) {
    Text(
        text,
        Modifier.padding(start = 20.dp, top = 20.dp, bottom = 8.dp),
        style = MaterialTheme.typography.labelLarge,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

@Composable
private fun SearchNotice(text: String) {
    Text(
        text,
        Modifier.padding(20.dp),
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

@Composable
private fun PersonItem(person: FfiMemberItem, onProfile: (String) -> Unit) {
    DensityListItem(
        headlineContent = {
            Text(
                person.name,
                color = userNameColor(person.id),
                modifier = Modifier.testTag("member-name-${person.id}"),
                fontWeight = FontWeight.Medium,
            )
        },
        supportingContent = { Text("@${person.username.orEmpty()}") },
        leadingContent = { UserAvatar(person.id, person.name) },
        trailingContent = { Icon(Icons.Outlined.PersonOutline, null) },
        modifier = Modifier.clip(RoundedCornerShape(18.dp)).clickable { onProfile(person.id) },
    )
}

@Composable
internal fun ChannelItem(
    channel: FfiChannelItem,
    badge: ConversationBadge,
    onOpen: (String) -> Unit,
    onSettings: ((String) -> Unit)? = null,
    muted: Boolean = false,
    call: ChannelCall? = null,
) {
    val topic = channel.topic.orEmpty()
    val colors = PapoTheme.colors
    val here = call?.youHere == true
    // A call channel says whether you are in it, else its topic, else that nobody is there.
    val line =
        when {
            here -> ui(R.string.call_you_here)
            topic.isNotBlank() -> topic
            call != null && call.people.isEmpty() -> ui(R.string.call_nobody)
            else -> null
        }
    DensityListItem(
        headlineContent = {
            Text(
                channel.name.orEmpty(),
                fontWeight = if (!muted && badge.unread) FontWeight.Bold else FontWeight.Medium,
                color = MaterialTheme.colorScheme.onSurface.copy(alpha = if (muted) .55f else 1f),
            )
        },
        supportingContent =
            line?.let { text ->
                {
                    Text(
                        text,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            },
        leadingContent = {
            Box(
                Modifier.size(LocalUiDimensions.current.listIcon)
                    .clip(RoundedCornerShape(14.dp))
                    .background(MaterialTheme.colorScheme.surfaceContainer),
                contentAlignment = Alignment.Center,
            ) {
                if (channel.kind == FfiChannelKind.VOICE)
                    Icon(
                        Icons.Outlined.VolumeUp,
                        ui(R.string.voice_channel),
                        // The call you are in: its speaker in `call.speaking` (§7.5).
                        tint = if (here) colors.callSpeaking else colors.textSecondary,
                    )
                else Text("#", fontSize = 23.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        },
        trailingContent = {
            if (muted) Icon(Icons.Outlined.NotificationsOff, ui(R.string.channel_muted_state))
            else if (badge.label != null) Badge { Text(badge.label!!) }
            else if (!call?.people.isNullOrEmpty())
                // Everyone in the call (docs/design.md §17.1).
                Text(
                    call.people.size.toString(),
                    Modifier.padding(end = 8.dp),
                    style = PapoTheme.look.type.small,
                    color = colors.textMuted,
                )
            else if (badge.unread)
                Box(Modifier.size(8.dp).background(MaterialTheme.colorScheme.primary, CircleShape))
            else
                Icon(
                    Icons.Outlined.ChevronRight,
                    null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                )
        },
        modifier =
            Modifier.clip(RoundedCornerShape(18.dp))
                .then(if (here) Modifier.background(colors.surfaceSelected) else Modifier)
                .combinedClickable(
                    onClick = { onOpen(channel.id) },
                    onLongClick = onSettings?.let { action -> { action(channel.id) } },
                    onLongClickLabel = ui(R.string.channel_settings),
                ),
    )
}

/** Where a channel row's name starts, less the talking ring's room, for the rows under it. */
@Composable
private fun channelNameIndent(): Dp {
    val dimensions = LocalUiDimensions.current
    return dimensions.rowPadding + dimensions.listIcon + dimensions.contentGap - 4.dp
}

/** A call channel's call as its row shows it: who is in it, and whether you are. */
internal data class ChannelCall(val people: List<CallPerson>, val youHere: Boolean)
