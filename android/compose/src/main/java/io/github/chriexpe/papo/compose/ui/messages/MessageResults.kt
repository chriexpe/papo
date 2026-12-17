@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.ExperimentalFoundationApi::class,
)

package io.github.chriexpe.papo.compose.ui.messages

import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.layout.LazyLayoutCacheWindow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.papo.sdk.generated.FfiConnectionState
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.AppBadge
import io.github.chriexpe.papo.compose.ui.common.EmptyState
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.rowGroupItems
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.common.userNameColor
import io.github.chriexpe.papo.compose.ui.conversation.ConversationPins
import io.github.chriexpe.papo.compose.ui.icons.PushPin
import io.github.chriexpe.papo.compose.ui.media.LocalCardPreviews
import io.github.chriexpe.papo.compose.ui.media.LocalInlinePlayer
import io.github.chriexpe.papo.compose.ui.media.LocalMediaOverlayBlocking
import io.github.chriexpe.papo.compose.ui.media.LocalMediaRowId
import io.github.chriexpe.papo.compose.ui.media.LocalMediaViewer
import io.github.chriexpe.papo.compose.ui.media.LocalMediaViewport
import io.github.chriexpe.papo.compose.ui.media.LocalMediaVisibilityRegistry
import io.github.chriexpe.papo.compose.ui.media.LocalPlaybackBookmarks
import io.github.chriexpe.papo.compose.ui.media.LocalTimelineMediaVisible
import io.github.chriexpe.papo.compose.ui.media.LocalViewedMedia
import io.github.chriexpe.papo.compose.ui.media.MediaViewer
import io.github.chriexpe.papo.compose.ui.media.MediaVisibilityRegistry
import io.github.chriexpe.papo.compose.ui.media.MessageMedia
import io.github.chriexpe.papo.compose.ui.media.PlaybackBookmarks
import io.github.chriexpe.papo.compose.ui.media.ViewerMedia
import io.github.chriexpe.papo.compose.ui.settings.SettingsError
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import java.text.SimpleDateFormat
import java.util.Date

/**
 * Media in a list of standalone messages (pins, search) plays and opens the viewer as in the
 * conversation, with its own player, viewer and visibility, paused while covered.
 */
@Composable
internal fun MessageResultsMediaHost(
    list: LazyListState,
    keys: List<String>,
    sessionKey: String = "",
    content: @Composable (String?, (String?) -> Unit, Set<String>) -> Unit,
) {
    val registry = remember(sessionKey) { MediaVisibilityRegistry() }
    val bookmarks = remember(sessionKey) { PlaybackBookmarks() }
    var active by remember(sessionKey) { mutableStateOf<String?>(null) }
    var viewed by remember(sessionKey) { mutableStateOf<ViewerMedia?>(null) }
    var bounds by remember { mutableStateOf(Rect.Zero) }
    val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateFlow.collectAsState()
    val blocked = LocalMediaOverlayBlocking.current
    val currentKeys by rememberUpdatedState(keys)
    val enabled = viewed == null && !blocked && lifecycle.isAtLeast(Lifecycle.State.RESUMED)
    val visible by
        remember(list) {
            derivedStateOf {
                list.layoutInfo.let { layout ->
                    layout.visibleItemsInfo
                        .filter {
                            it.offset < layout.viewportEndOffset &&
                                it.offset + it.size > layout.viewportStartOffset
                        }
                        .mapNotNull { it.key as? String }
                        .toSet()
                }
            }
        }
    LaunchedEffect(registry, list, enabled) {
        snapshotFlow { list.layoutInfo to currentKeys }
            .collect { (layout, order) ->
                registry.sync(
                    layout,
                    order,
                    layout.visibleItemsInfo
                        .filter {
                            it.offset < layout.viewportEndOffset &&
                                it.offset + it.size > layout.viewportStartOffset
                        }
                        .mapNotNull { it.key as? String }
                        .toSet(),
                    enabled,
                )
            }
    }
    DisposableEffect(registry) { onDispose { registry.close() } }
    CompositionLocalProvider(
        LocalMediaViewer provides
            { media ->
                active = if (media.playback != null) media.id else null
                viewed = media
            },
        LocalViewedMedia provides viewed,
        LocalInlinePlayer provides active,
        LocalPlaybackBookmarks provides bookmarks,
        LocalMediaVisibilityRegistry provides registry,
        LocalMediaViewport provides bounds,
        // Standalone messages offer no Quick Preview, as on the desktop: no Read more, no Preview
        // item. Not the conversation's either, which an in-channel search sits inside.
        LocalCardPreviews provides null,
    ) {
        Box(Modifier.fillMaxSize().onGloballyPositioned { bounds = it.boundsInWindow() }) {
            content(active, { active = it }, if (enabled) visible else emptySet())
        }
        viewed?.let { media -> MediaViewer(media) { viewed = null } }
    }
}

/**
 * One standalone message (a pin, a search hit) as a row: on the tile surface, in the shape its
 * group gives it (`rowShape`); a press opens it in place, a hold opens its actions.
 */
@Composable
internal fun MessageResultCard(
    message: MessageItem,
    channelName: String,
    pinned: Boolean,
    active: String?,
    onPlayer: (String?) -> Unit,
    onOpen: () -> Unit,
    onActions: () -> Unit,
    tag: String,
    modifier: Modifier = Modifier,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val external = message.external
    val author = message.authorName()
    val date =
        remember(message.atMillis, AppLanguage.locale) {
            SimpleDateFormat("dd MMM yyyy · HH:mm", AppLanguage.locale)
                .format(Date(message.atMillis))
        }
    Column(
        modifier
            .fillMaxWidth()
            .testTag(tag)
            .clip(rowShape())
            .background(colors.surfaceTile)
            .combinedClickable(
                onClick = onOpen,
                onClickLabel = ui(R.string.go_to_original_message),
                onLongClick = onActions,
                onLongClickLabel = ui(R.string.message_actions),
            )
            .padding(horizontal = look.spaceLg, vertical = look.spaceMd),
        verticalArrangement = Arrangement.spacedBy(look.spaceSm),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            if (external != null || message.avatar is com.papo.sdk.generated.FfiAvatarOwner.Webhook)
                WebhookAvatar(message, Modifier.size(36.dp))
            else UserAvatar(message.authorId, author, Modifier.size(36.dp))
            Column(Modifier.weight(1f)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(look.spaceXs),
                ) {
                    Text(
                        author,
                        Modifier.weight(1f, false),
                        style = look.type.bodyStrong,
                        color =
                            if (external == null) userNameColor(message.authorId)
                            else colors.textPrimary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (external != null) AppBadge()
                    if (pinned)
                        Icon(
                            Icons.Outlined.PushPin,
                            ui(R.string.pinned_message),
                            Modifier.size(14.dp),
                            tint = colors.textMuted,
                        )
                }
                Text(
                    if (channelName.isBlank()) date else "#$channelName · $date",
                    style = look.type.small,
                    color = colors.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        MessageContent(message, onActions) {
            MessageMedia(message, active, onPlayer, onActions)
        }
    }
}

/** A standalone message's actions (search, pins): the conversation's sheet, standalone. */
@Composable
internal fun ResultMessageActions(
    scope: AccountScope,
    channelId: String,
    message: MessageItem,
    pinned: Boolean?,
    onDismiss: () -> Unit,
) {
    MessageActionsSheet(scope, channelId, message, pinned, standalone = true, onDismiss = onDismiss)
}

/** The conversation's pinned messages, newest pin first as the SDK lists them. */
@Composable
internal fun PinnedMessages(
    scope: AccountScope,
    channelId: String,
    channelName: String,
    pins: ConversationPins,
    onDismiss: () -> Unit,
    onOpen: (String) -> Unit,
) {
    var selected by remember { mutableStateOf<String?>(null) }
    val items = remember(pins.messages) { pins.messages.mapNotNull { scope.standaloneItem(it) } }
    val waiting = !pins.known && !pins.failed
    val list =
        rememberLazyListState(
            cacheWindow =
                remember { LazyLayoutCacheWindow(aheadFraction = 2f, behindFraction = 2f) }
        )
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    PapoSheet(onDismiss = onDismiss, title = ui(R.string.pinned_messages), rows = true) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = look.spaceXs),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
        ) {
            Text(
                "#$channelName",
                Modifier.weight(1f),
                style = look.type.small,
                color = colors.textMuted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (waiting)
                CircularProgressIndicator(
                    Modifier.size(18.dp),
                    color = colors.accent,
                    strokeWidth = 2.dp,
                )
        }
        if (pins.failed) SettingsError(ui(R.string.couldn_t_load_pins_try_again), pins::retry)
        if (scope.connection != null && scope.connection !is FfiConnectionState.Online)
            SettingsNote(ui(R.string.offline_showing_saved_pins))
        if (pins.known && items.isEmpty())
            EmptyState(ui(R.string.no_pinned_messages_yet), ui(R.string.pins_empty_description))
        else
            Box(Modifier.fillMaxWidth().weight(1f).testTag("pinned-messages")) {
                MessageResultsMediaHost(list, items.map { "pin/${it.id}" }, channelId) {
                    active,
                    onPlayer,
                    visible ->
                    LazyColumn(
                        state = list,
                        modifier = Modifier.fillMaxSize().testTag("pinned-message-list"),
                    ) {
                        rowGroupItems(items, key = { "pin/${it.id}" }) { message ->
                            CompositionLocalProvider(
                                LocalMediaRowId provides "pin/${message.id}",
                                LocalTimelineMediaVisible provides ("pin/${message.id}" in visible),
                            ) {
                                // Every row here is pinned: the sheet's title says so once.
                                MessageResultCard(
                                    message,
                                    "",
                                    pinned = false,
                                    active,
                                    onPlayer,
                                    onOpen = {
                                        onDismiss()
                                        onOpen(message.id)
                                    },
                                    onActions = { selected = message.id },
                                    tag = "pin-${message.id}",
                                )
                            }
                        }
                    }
                    selected?.let { id ->
                        val message = items.firstOrNull { it.id == id }
                        if (message == null) selected = null
                        else
                            ResultMessageActions(scope, channelId, message, pins.pinned(id)) {
                                selected = null
                            }
                    }
                }
            }
    }
}
