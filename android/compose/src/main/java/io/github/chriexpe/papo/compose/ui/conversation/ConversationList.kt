@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

// The Chats tab: the active server's channels under its search field, and a channel's row. What a
// search finds is `ChatsSearch`'s; opening a channel, a message or a profile is the shell's.

package io.github.chriexpe.papo.compose.ui.conversation

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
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
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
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
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.call.CallChannelPeople
import io.github.chriexpe.papo.compose.ui.call.callImageState
import io.github.chriexpe.papo.compose.ui.call.isIn
import io.github.chriexpe.papo.compose.ui.common.ConnectionBanner
import io.github.chriexpe.papo.compose.ui.common.DensityListItem
import io.github.chriexpe.papo.compose.ui.common.EmptyState
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.SearchWell
import io.github.chriexpe.papo.compose.ui.icons.ChevronRight
import io.github.chriexpe.papo.compose.ui.icons.NotificationsOff
import io.github.chriexpe.papo.compose.ui.icons.VolumeUp
import io.github.chriexpe.papo.compose.ui.messages.MessageItem
import io.github.chriexpe.papo.compose.ui.messages.MessageResultsMediaHost
import io.github.chriexpe.papo.compose.ui.messages.ResultMessageActions
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.messages.messageId
import io.github.chriexpe.papo.compose.ui.messages.rememberMessageSearch
import io.github.chriexpe.papo.compose.ui.messages.searchFieldStyling
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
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
    // Focused: the filters to start while empty, then the values of the filter at the caret.
    val picks =
        when {
            !focused -> emptyList()
            searching -> search.picks(query.selection.end)
            else -> search.filters()
        }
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
        SearchWell(
            query,
            { query = it },
            ui(R.string.search_channels_people_messages),
            ui(R.string.clear_search),
            Modifier.padding(horizontal = dimensions.screenPadding, vertical = 8.dp),
            fieldModifier =
                Modifier.testTag("global-search").onFocusChanged { focused = it.isFocused },
            keyboard = KeyboardOptions(imeAction = ImeAction.Search),
            styling = searchFieldStyling(search),
            actions =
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
        )
        if (picks.isNotEmpty())
            SearchPicks(picks, Modifier.padding(horizontal = dimensions.screenPadding)) {
                query = search.apply(query, it)
            }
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
                            .glassBackdrop(LocalHaze.current)
                            .testTag("conversation-results"),
                    contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = bottom),
                ) {
                    if (searching) {
                        chatsSearchResults(
                            scope,
                            query.text,
                            layout,
                            search,
                            online = connection is FfiConnectionState.Online,
                            media = ResultMedia(active, onPlayer, visible),
                            onOpen = onOpen,
                            onProfile = onProfile,
                            onOpenMessage = { channelId, messageId ->
                                focus.clearFocus()
                                keyboard?.hide()
                                onOpenMessage(channelId, messageId)
                            },
                            onActions = { channelId, message ->
                                selectedResult = channelId to message
                            },
                            onMore = { coroutines.launch { search.more() } },
                        )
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
                                ChatsHeading(channel.name.orEmpty().uppercase())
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
