// The Chats tab's search: the filter suggestions under its field, and what a query finds on the
// active server (channels, people, then messages). The message results are shared with a
// conversation's own search (`ConversationSearch`). The field, the query and opening what is
// picked are the caller's; the search itself is `MessageSearch`'s.

package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiChannelItem
import com.papo.sdk.generated.FfiChannelKind
import com.papo.sdk.generated.FfiMemberItem
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.everyone
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.DensityListItem
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.userNameColor
import io.github.chriexpe.papo.compose.ui.icons.FilterAlt
import io.github.chriexpe.papo.compose.ui.icons.PersonOutline
import io.github.chriexpe.papo.compose.ui.media.LocalMediaRowId
import io.github.chriexpe.papo.compose.ui.media.LocalTimelineMediaVisible
import io.github.chriexpe.papo.compose.ui.messages.MessageItem
import io.github.chriexpe.papo.compose.ui.messages.MessageResultCard
import io.github.chriexpe.papo.compose.ui.messages.MessageSearch
import io.github.chriexpe.papo.compose.ui.messages.SearchPick
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.messages.messageId
import io.github.chriexpe.papo.compose.ui.messages.standaloneItem
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/** The filter suggestions' most height before they scroll: four rows. */
private val PICKS_HEIGHT = 216.dp

/** A filter suggestion's least height: the touch target with room for its two lines. */
private val PICK_HEIGHT = 52.dp

/** How message results play their media: what [MessageResultsMediaHost] hands its list. */
internal class ResultMedia(
    val active: String?,
    val onPlayer: (String?) -> Unit,
    val visible: Set<String>,
)

/** The search filters that fit what is typed at the cursor, as a block of rows; a tap picks one. */
@Composable
internal fun SearchPicks(
    picks: List<SearchPick>,
    modifier: Modifier = Modifier,
    onPick: (SearchPick) -> Unit,
) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    LazyColumn(
        modifier
            .fillMaxWidth()
            .heightIn(max = PICKS_HEIGHT)
            .clip(RoundedCornerShape(look.blockOuter))
            .background(colors.surfaceTile)
            .testTag("search-suggestions"),
        contentPadding = PaddingValues(vertical = look.spaceXs),
    ) {
        items(picks, key = { it.binding }) { pick ->
            Row(
                Modifier.fillMaxWidth()
                    .heightIn(min = PICK_HEIGHT)
                    .clickable { onPick(pick) }
                    .padding(horizontal = look.spaceLg, vertical = look.spaceSm),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
            ) {
                Icon(Icons.Outlined.FilterAlt, null, Modifier.size(20.dp), tint = colors.textMuted)
                Column(Modifier.weight(1f)) {
                    Text(
                        pick.label,
                        style = look.type.body,
                        color = colors.textPrimary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    pick.detail?.let {
                        Text(
                            it,
                            style = look.type.caption,
                            color = colors.textMuted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }
}

/**
 * What [query] finds on the active server: the text channels and people whose names hold it, then
 * the messages [search] found. A query with a filter (`from:`, `in:`…) looks for messages only.
 */
internal fun LazyListScope.chatsSearchResults(
    scope: AccountScope,
    query: String,
    layout: List<FfiChannelItem>,
    search: MessageSearch,
    online: Boolean,
    media: ResultMedia,
    onOpen: (String) -> Unit,
    onProfile: (String) -> Unit,
    onOpenMessage: (channelId: String, messageId: String) -> Unit,
    onActions: (channelId: String, MessageItem) -> Unit,
    onMore: () -> Unit,
) {
    val needle = if (':' !in query) query.trim().removePrefix("@").removePrefix("#") else ""
    val channels = layout.filter {
        it.kind == FfiChannelKind.TEXT &&
            needle.isNotBlank() &&
            it.name.orEmpty().contains(needle, true)
    }
    val people =
        scope.members.everyone.filter {
            val person = it.member
            person.id != scope.account.userId &&
                (needle.isNotBlank() || query.trim() == "@") &&
                (person.name.contains(needle, true) ||
                    person.username.orEmpty().contains(needle, true))
        }
    if (channels.isNotEmpty()) item { ChatsHeading(ui(R.string.channels)) }
    items(channels, key = { "channel/${it.id}" }) { ChannelItem(it, scope.badgeOf(it), onOpen) }
    if (people.isNotEmpty()) item { ChatsHeading(ui(R.string.people)) }
    items(people, key = { "person/${it.member.id}" }) { PersonItem(it.member, onProfile) }
    item { ChatsHeading(ui(R.string.messages)) }
    messageSearchResults(scope, search, online, media, onOpenMessage, onActions, onMore)
}

/**
 * What [search] found, as message cards, with its state when there are none yet: offline, a filter
 * to finish or a name to pick, searching, failed or empty. A card opens its message
 * ([onOpenMessage]) or its actions; More loads the next page.
 */
internal fun LazyListScope.messageSearchResults(
    scope: AccountScope,
    search: MessageSearch,
    online: Boolean,
    media: ResultMedia,
    onOpenMessage: (channelId: String, messageId: String) -> Unit,
    onActions: (channelId: String, MessageItem) -> Unit,
    onMore: () -> Unit,
) {
    val hits = search.batch?.items.orEmpty()
    val ambiguous = search.ambiguous
    when {
        !online -> item { SearchNotice(ui(R.string.connect_to_search_messages_across_this_server)) }
        ambiguous != null -> item { SearchNotice(ui(R.string.search_which, ambiguous)) }
        !search.runnable ->
            item { SearchNotice(ui(R.string.complete_a_filter_above_or_enter_a_search_term)) }
        search.loading && search.batch == null ->
            item {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(
                        Modifier.size(24.dp),
                        color = PapoTheme.colors.accent,
                        strokeWidth = 2.dp,
                    )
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
            remember(hit) { scope.standaloneItem(shownHit.message, shownHit.content) }
                ?: return@items
        val row = "message/${hit.hashCode()}"
        CompositionLocalProvider(
            LocalMediaRowId provides row,
            LocalTimelineMediaVisible provides (row in media.visible),
        ) {
            MessageResultCard(
                message,
                shownHit.channelName.orEmpty(),
                pinned = false,
                media.active,
                media.onPlayer,
                onOpen = {
                    val target = search.target(hit)
                    onOpenMessage(
                        target?.channelId ?: shownHit.channelId,
                        target?.messageId ?: message.id,
                    )
                },
                onActions = { onActions(shownHit.channelId, message) },
                tag = "search-hit-${message.id}",
                modifier = Modifier.padding(horizontal = 4.dp, vertical = 6.dp),
            )
        }
    }
    if (search.batch?.next != null)
        item {
            TextButton(
                onClick = onMore,
                enabled = !search.loading,
                modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp),
            ) {
                Text(ui(R.string.load_more_messages), color = PapoTheme.colors.link)
            }
        }
}

/** A heading in the Chats list: a category's name, or a kind of search result. */
@Composable
internal fun ChatsHeading(text: String) {
    Text(
        text,
        Modifier.padding(start = 20.dp, top = 20.dp, bottom = 8.dp).semantics { heading() },
        style = PapoTheme.look.type.captionMedium,
        color = PapoTheme.colors.textMuted,
    )
}

@Composable
private fun SearchNotice(text: String) {
    Text(
        text,
        Modifier.padding(20.dp),
        style = PapoTheme.look.type.body,
        color = PapoTheme.colors.textMuted,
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
        trailingContent = {
            Icon(Icons.Outlined.PersonOutline, null, tint = PapoTheme.colors.textMuted)
        },
        modifier = Modifier.clip(RoundedCornerShape(18.dp)).clickable { onProfile(person.id) },
    )
}
