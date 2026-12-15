@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

// A conversation's own search (Christian, 2026-12-13): the header's search button grows the
// header pill into a search well, the filter suggestions, the result count with where it looks,
// and the message results, over a scrim on the timeline. A channel searches itself, and "This
// channel ⌄" widens it to the server; a direct conversation searches only itself, as desktop's.
// Owns the grown pill, its query and its place; the search is `MessageSearch`'s, the result cards
// `messageSearchResults`', and opening a result the conversation's.

package io.github.chriexpe.papo.compose.ui.conversation

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.layout.LazyLayoutCacheWindow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ArrowBack
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiConnectionState
import com.papo.sdk.generated.FfiSearchCount
import com.papo.sdk.generated.FfiSearchScope
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiQuantity
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.SearchWell
import io.github.chriexpe.papo.compose.ui.icons.ExpandMore
import io.github.chriexpe.papo.compose.ui.messages.MessageItem
import io.github.chriexpe.papo.compose.ui.messages.MessageResultsMediaHost
import io.github.chriexpe.papo.compose.ui.messages.MessageSearch
import io.github.chriexpe.papo.compose.ui.messages.ResultMessageActions
import io.github.chriexpe.papo.compose.ui.messages.rememberMessageSearch
import io.github.chriexpe.papo.compose.ui.messages.searchFieldStyling
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.launch

/** The scrim over the timeline while the search is grown (the sheets' veil). */
private val SCRIM = Color.Black.copy(alpha = 0.45f)

/** Where a channel's search looks: the channel, or its whole server. */
private enum class SearchPlace {
    Channel,
    Server,
}

/**
 * The grown search, drawn over the conversation's header in the same place. [open] shows it. A
 * result in this conversation opens here ([onOpenHere]); one elsewhere on the server opens its own
 * conversation ([onOpenElsewhere]).
 */
@Composable
internal fun ConversationSearch(
    open: Boolean,
    scope: AccountScope,
    channelId: String,
    channelName: String,
    direct: Boolean,
    onClose: () -> Unit,
    onOpenHere: (messageId: String) -> Unit,
    onOpenElsewhere: (channelId: String, messageId: String) -> Unit,
) {
    BackHandler(open, onClose)
    AnimatedVisibility(
        open,
        enter = fadeIn(PapoTheme.motion.fade()),
        exit = fadeOut(PapoTheme.motion.exit()),
    ) {
        Box(
            Modifier.fillMaxSize()
                .background(SCRIM)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClickLabel = ui(R.string.close),
                    onClick = onClose,
                )
                .testTag("conversation-search-scrim")
        )
    }
    AnimatedVisibility(
        open,
        enter =
            expandVertically(PapoTheme.motion.grow(), expandFrom = Alignment.Top) +
                fadeIn(PapoTheme.motion.fade()),
        exit =
            shrinkVertically(PapoTheme.motion.exit(), shrinkTowards = Alignment.Top) +
                fadeOut(PapoTheme.motion.exit()),
    ) {
        // Above the keyboard, so every result the list holds can be scrolled to.
        Box(Modifier.fillMaxSize().imePadding()) {
            SearchPill(
                scope,
                channelId,
                channelName,
                direct,
                onClose,
                onOpen = { target, message ->
                    onClose()
                    if (target == channelId) onOpenHere(message)
                    else onOpenElsewhere(target, message)
                },
            )
        }
    }
}

@Composable
private fun SearchPill(
    scope: AccountScope,
    channelId: String,
    channelName: String,
    direct: Boolean,
    onClose: () -> Unit,
    onOpen: (channelId: String, messageId: String) -> Unit,
) {
    val dimensions = LocalUiDimensions.current
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    var query by
        rememberSaveable(channelId, stateSaver = TextFieldValue.Saver) {
            mutableStateOf(TextFieldValue())
        }
    var place by rememberSaveable(channelId) { mutableStateOf(SearchPlace.Channel) }
    var focused by remember { mutableStateOf(false) }
    val searchPlace =
        when {
            direct -> FfiSearchScope.Direct(channelId)
            place == SearchPlace.Channel -> FfiSearchScope.Channel(channelId)
            else -> FfiSearchScope.Server
        }
    val search = rememberMessageSearch(scope, query.text, searchPlace)
    // Focused: the filters to start while empty, then the values of the filter at the caret.
    val picks =
        when {
            !focused -> emptyList()
            query.text.isNotBlank() -> search.picks(query.selection.end)
            else -> search.filters()
        }
    var selectedResult by remember(scope) { mutableStateOf<Pair<String, MessageItem>?>(null) }
    val coroutines = rememberCoroutineScope()
    val keyboard = LocalSoftwareKeyboardController.current
    val focus = LocalFocusManager.current
    val fieldFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) { fieldFocus.requestFocus() }
    val results =
        rememberLazyListState(
            cacheWindow =
                remember { LazyLayoutCacheWindow(aheadFraction = 2f, behindFraction = 2f) }
        )
    val hits = search.batch?.items.orEmpty()
    val listHeight = LocalConfiguration.current.screenHeightDp.dp * 0.7f
    GlassPill(
        Modifier.statusBarsPadding()
            .padding(horizontal = dimensions.floatingPadding, vertical = 8.dp)
            .fillMaxWidth()
            .testTag("conversation-search"),
        shape = RoundedCornerShape(look.pillCorner(dimensions.headerHeight)),
    ) {
        Column(
            Modifier.padding(dimensions.surfaceInset),
            verticalArrangement = Arrangement.spacedBy(look.spaceXs),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClose, Modifier.testTag("conversation-search-close")) {
                    Icon(Icons.Outlined.ArrowBack, ui(R.string.close))
                }
                SearchWell(
                    query,
                    { query = it },
                    when {
                        direct -> ui(R.string.search_in_direct, channelName)
                        place == SearchPlace.Channel -> ui(R.string.search_in_channel, channelName)
                        else ->
                            ui(
                                R.string.search_in_server,
                                scope.metadata?.server?.name.orEmpty(),
                            )
                    },
                    ui(R.string.clear_search),
                    Modifier.weight(1f),
                    fieldModifier =
                        Modifier.focusRequester(fieldFocus)
                            .onFocusChanged { focused = it.isFocused }
                            .testTag("conversation-search-field"),
                    height = 44.dp,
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
            }
            if (picks.isNotEmpty()) SearchPicks(picks) { query = search.apply(query, it) }
            if (query.text.isNotBlank()) {
                SearchCountLine(search, direct, place) { place = it }
                Box(Modifier.weight(1f, fill = false).heightIn(max = listHeight)) {
                    MessageResultsMediaHost(
                        results,
                        hits.map { "message/${it.hashCode()}" },
                        "$channelId/search",
                    ) { active, onPlayer, visible ->
                        LazyColumn(
                            state = results,
                            modifier = Modifier.testTag("conversation-search-results"),
                            contentPadding = PaddingValues(bottom = look.spaceSm),
                        ) {
                            messageSearchResults(
                                scope,
                                search,
                                online = scope.connection is FfiConnectionState.Online,
                                media = ResultMedia(active, onPlayer, visible),
                                onOpenMessage = { target, message ->
                                    focus.clearFocus()
                                    keyboard?.hide()
                                    onOpen(target, message)
                                },
                                onActions = { target, message ->
                                    selectedResult = target to message
                                },
                                onMore = { coroutines.launch { search.more() } },
                            )
                        }
                    }
                }
            }
        }
    }
    selectedResult?.let { (target, message) ->
        ResultMessageActions(scope, target, message, null) { selectedResult = null }
    }
}

/**
 * "{n} results" and where the search looks. A channel offers "This channel ⌄" / "This server ⌄"; a
 * direct conversation searches only itself, so it shows the count alone.
 */
@Composable
private fun SearchCountLine(
    search: MessageSearch,
    direct: Boolean,
    place: SearchPlace,
    onPlace: (SearchPlace) -> Unit,
) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    var choosing by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().padding(start = look.spaceMd),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val count =
            when (val known = search.batch?.count) {
                // None found says so in the list ("No matching messages").
                is FfiSearchCount.Exact ->
                    if (known.count == 0uL) ""
                    else uiQuantity(R.plurals.search_results, known.count.toInt())
                is FfiSearchCount.AtLeast -> ui(R.string.search_results_more, known.count.toInt())
                null -> ""
            }
        Text(count, Modifier.weight(1f), style = look.type.small, color = colors.textMuted)
        if (!direct)
            Box {
                Row(
                    Modifier.clip(RoundedCornerShape(look.blockInner))
                        .background(colors.accentSoft)
                        .clickable { choosing = true }
                        .heightIn(min = 36.dp)
                        .padding(horizontal = look.spaceMd)
                        .testTag("conversation-search-place"),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(look.spaceXs),
                ) {
                    Text(
                        ui(placeLabel(place)),
                        style = look.type.bodyStrong,
                        color = colors.link,
                    )
                    Icon(Icons.Outlined.ExpandMore, null, Modifier.size(16.dp), tint = colors.link)
                }
                DropdownMenu(choosing, { choosing = false }) {
                    SearchPlace.entries.forEach { option ->
                        DropdownMenuItem(
                            text = {
                                Text(
                                    ui(placeLabel(option)),
                                    color =
                                        if (option == place) colors.link else colors.textPrimary,
                                )
                            },
                            onClick = {
                                choosing = false
                                onPlace(option)
                            },
                            modifier = Modifier.testTag("conversation-search-place-${option.name}"),
                        )
                    }
                }
            }
    }
}

private fun placeLabel(place: SearchPlace) =
    when (place) {
        SearchPlace.Channel -> R.string.search_this_channel
        SearchPlace.Server -> R.string.search_this_server
    }
