@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.ExperimentalFoundationApi::class,
)

package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.layout.LazyLayoutCacheWindow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.papo.sdk.generated.FfiHistoryClosedReason
import com.papo.sdk.generated.FfiReactionEmoji
import com.papo.sdk.generated.FfiReadingPosition
import com.papo.sdk.generated.FfiTimelineDirection
import com.papo.sdk.generated.FfiTimelineItem
import com.papo.sdk.generated.FfiTimelineOpen
import com.papo.sdk.generated.displayName
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.MessageEdit
import io.github.chriexpe.papo.compose.composer.sendGif
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.rememberAccountSwitches
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.call.CallVideoCard
import io.github.chriexpe.papo.compose.ui.call.LocalCallTuck
import io.github.chriexpe.papo.compose.ui.call.rememberCallTuck
import io.github.chriexpe.papo.compose.ui.common.LocalOpenProfile
import io.github.chriexpe.papo.compose.ui.common.conversationSwipeBack
import io.github.chriexpe.papo.compose.ui.composer.ConversationComposerBar
import io.github.chriexpe.papo.compose.ui.composer.EmojiDetails
import io.github.chriexpe.papo.compose.ui.composer.ExpressionPicker
import io.github.chriexpe.papo.compose.ui.composer.PickerTab
import io.github.chriexpe.papo.compose.ui.composer.ReactionEmojiSheet
import io.github.chriexpe.papo.compose.ui.composer.UnicodeEmojiCatalog
import io.github.chriexpe.papo.compose.ui.composer.closePickerOutside
import io.github.chriexpe.papo.compose.ui.composer.composerToken
import io.github.chriexpe.papo.compose.ui.composer.rememberConversationComposer
import io.github.chriexpe.papo.compose.ui.media.CardPreviews
import io.github.chriexpe.papo.compose.ui.media.LocalCardPreviews
import io.github.chriexpe.papo.compose.ui.media.LocalInlinePlayer
import io.github.chriexpe.papo.compose.ui.media.LocalMediaOverlayBlocking
import io.github.chriexpe.papo.compose.ui.media.LocalMediaViewer
import io.github.chriexpe.papo.compose.ui.media.LocalMediaVisibilityRegistry
import io.github.chriexpe.papo.compose.ui.media.LocalPlaybackBookmarks
import io.github.chriexpe.papo.compose.ui.media.LocalTimelineAnimationsVisible
import io.github.chriexpe.papo.compose.ui.media.LocalViewedMedia
import io.github.chriexpe.papo.compose.ui.media.MediaViewer
import io.github.chriexpe.papo.compose.ui.media.MediaVisibilityRegistry
import io.github.chriexpe.papo.compose.ui.media.PlaybackBookmarks
import io.github.chriexpe.papo.compose.ui.media.QuickPreviewSheet
import io.github.chriexpe.papo.compose.ui.media.ViewerMedia
import io.github.chriexpe.papo.compose.ui.media.activity
import io.github.chriexpe.papo.compose.ui.messages.ConversationRows
import io.github.chriexpe.papo.compose.ui.messages.EditMessageEmbeds
import io.github.chriexpe.papo.compose.ui.messages.MessageActionsSheet
import io.github.chriexpe.papo.compose.ui.messages.MessageItem
import io.github.chriexpe.papo.compose.ui.messages.MessageSheetResult
import io.github.chriexpe.papo.compose.ui.messages.PinnedMessages
import io.github.chriexpe.papo.compose.ui.messages.ReactionPeople
import io.github.chriexpe.papo.compose.ui.messages.TimelineInteraction
import io.github.chriexpe.papo.compose.ui.messages.TimelineInteractions
import io.github.chriexpe.papo.compose.ui.messages.emoji
import io.github.chriexpe.papo.compose.ui.messages.isMessageKey
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.messages.messageId
import io.github.chriexpe.papo.compose.ui.messages.newestFirst
import io.github.chriexpe.papo.compose.ui.messages.rowKey
import io.github.chriexpe.papo.compose.ui.messages.setReaction
import io.github.chriexpe.papo.compose.ui.messages.token
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

/**
 * One open conversation: its SDK timeline window, reading overlay and composer, with the
 * established layout (floating header, read markers, shortcut pills, composer). A jump, a return to
 * the latest messages or a catch-up opens a new window; the old one is released. A call channel's
 * Chat side passes its own [header], which reports its height.
 */
@Composable
internal fun ConversationScreen(
    scope: AccountScope,
    channelId: String,
    onBack: () -> Unit,
    onRevealingChannels: (Boolean) -> Unit = {},
    focusMessage: String? = null,
    header: (@Composable BoxScope.(onHeight: (Dp) -> Unit) -> Unit)? = null,
    onOpenMessage: (channelId: String, messageId: String) -> Unit = { _, _ -> },
) {
    val channelRow = scope.channels.rows.items.firstOrNull { it.id == channelId }
    // A new reply's @ starts at the account's Mention when replying (on until it is known).
    val mentionWhenReplying = rememberAccountSwitches(scope)?.notifyReply ?: true
    val directRow = scope.directs.rows.items.firstOrNull { it.channelId == channelId }
    val direct = directRow != null
    val channelName =
        channelRow?.name ?: directRow?.let { displayName(it.nickname, it.username) } ?: ""
    val channelTopic = channelRow?.topic.orEmpty()
    ReportVisibleConversation(scope, channelId)
    val draftKey = "${scope.account.serverId}/${scope.account.userId}/$channelId"
    val appearance = LocalClientPreferences.current
    val composer = rememberConversationComposer(scope, channelId)
    // Names in rows come from the member list; start it with the conversation, and warm the
    // expression library + Unicode emoji catalog off-main so the picker opens without a stall.
    scope.members
    LaunchedEffect(scope) {
        scope.warmExpressions()
        UnicodeEmojiCatalog.warmAsync()
    }
    val composerDraft = composer.draft
    val composerFocus = remember { androidx.compose.ui.focus.FocusRequester() }
    val openProfile = LocalOpenProfile.current
    val serverName = scope.metadata?.server?.name.orEmpty()
    // The composer's picker and its open tab, or none (papo-compose-design §5).
    var picker by remember(draftKey) { mutableStateOf<PickerTab?>(null) }
    var editing by remember(draftKey) { mutableStateOf<MessageItem?>(null) }
    // Editing happens in the composer, with its own draft (papo-compose-design §6).
    val edit = remember(editing) { editing?.let { MessageEdit(scope, channelId, it) } }
    var pickerDetail by remember(draftKey) { mutableStateOf<String?>(null) }
    var reactingTo by remember(draftKey) { mutableStateOf<String?>(null) }
    var showingMembers by remember(draftKey) { mutableStateOf(false) }

    // The window: what to open and how many times a new one was asked for.
    val savedPosition =
        remember(draftKey) {
            if (appearance.openNewest) null
            else runCatching { scope.session.readingPosition(channelId) }.getOrNull()
        }
    var opening by
        remember(draftKey) {
            mutableStateOf<FfiTimelineOpen>(
                focusMessage?.let { FfiTimelineOpen.FocusedAt(it) }
                    ?: savedPosition?.let { FfiTimelineOpen.LiveAt(it.messageId) }
                    ?: FfiTimelineOpen.Live
            )
        }
    var seek by
        remember(draftKey) {
            mutableStateOf<(suspend () -> com.papo.sdk.generated.FfiTimeline)?>(null)
        }
    var request by remember(draftKey) { mutableIntStateOf(0) }
    val windowOpening = rememberConversationWindow(scope, channelId, opening, request, seek)
    val window = (windowOpening as? WindowOpening.Open)?.window
    val shown = windowOpening as? WindowOpening.Open
    // A newer request is still opening while the previous window stays shown.
    val openingNewer = windowOpening.request != request && shown?.failedRequest != request
    val closedReason = window?.closed ?: (windowOpening as? WindowOpening.Refused)?.reason
    val refused = windowOpening is WindowOpening.Refused || window?.closed != null
    // A channel that was deleted or removed leaves the conversation, as before.
    LaunchedEffect(closedReason) {
        if (
            closedReason == FfiHistoryClosedReason.CHANNEL_DELETED ||
                closedReason == FfiHistoryClosedReason.CHANNEL_REMOVED ||
                closedReason == FfiHistoryClosedReason.NOT_FOUND
        )
            onBack()
    }
    val rows = window?.rows?.rows?.items.orEmpty()
    val live = shown?.live == true
    val reading = window?.reading
    val catchUp = reading?.catchUp
    val arrivals = reading?.arrivals?.count?.toInt() ?: 0
    val seeking = catchUp?.seeking == true

    val dimensions = LocalUiDimensions.current
    var descriptionExpanded by
        rememberSaveable(draftKey) {
            mutableStateOf(appearance.showDescription && channelTopic.isNotBlank())
        }
    var descriptionTouched by remember(draftKey) { mutableStateOf(false) }
    LaunchedEffect(draftKey) {
        if (descriptionExpanded) {
            delay(6000)
            if (!descriptionTouched) descriptionExpanded = false
        }
    }
    val listState =
        rememberLazyListState(
            cacheWindow =
                remember { LazyLayoutCacheWindow(aheadFraction = 2f, behindFraction = 2f) }
        )
    val playbackBookmarks = remember(draftKey) { PlaybackBookmarks() }
    var activeMedia by remember(draftKey) { mutableStateOf<String?>(null) }
    var viewedMedia by remember(draftKey) { mutableStateOf<ViewerMedia?>(null) }
    val mediaVisibility = remember(draftKey) { MediaVisibilityRegistry() }
    DisposableEffect(mediaVisibility) { onDispose { mediaVisibility.close() } }
    var listBounds by remember { mutableStateOf(Rect.Zero) }
    val coroutines = rememberCoroutineScope()

    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val lifecycleState by lifecycle.currentStateFlow.collectAsState()
    val overlayBlocking by rememberUpdatedState(LocalMediaOverlayBlocking.current)
    val mediaEnabled =
        viewedMedia == null && !overlayBlocking && lifecycleState.isAtLeast(Lifecycle.State.RESUMED)
    val currentRows by rememberUpdatedState(rows)
    LaunchedEffect(mediaVisibility, listState, mediaEnabled) {
        snapshotFlow {
            val layout = listState.layoutInfo
            val visible =
                layout.visibleItemsInfo
                    .filter {
                        it.offset < layout.viewportEndOffset &&
                            it.offset + it.size > layout.viewportStartOffset
                    }
                    .mapNotNull { it.key as? String }
                    .toSet()
            Triple(visible, currentRows, layout.viewportSize)
        }
            .distinctUntilChanged()
            .collect { (visible, snapshotRows, _) ->
                val order = List(snapshotRows.size) { rowKey(snapshotRows.newestFirst(it)) }
                mediaVisibility.sync(listState.layoutInfo, order, visible, mediaEnabled)
            }
    }
    val density = LocalDensity.current
    val focus = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    // Check the platform at dispatch time: Compose's IME insets can lag (or stay zero) after a
    // dialog on newer Android versions.
    val nativeView = androidx.compose.ui.platform.LocalView.current
    val imeInsets = WindowInsets.ime
    androidx.activity.compose.BackHandler(!overlayBlocking) {
        val keyboardVisible =
            androidx.core.view.ViewCompat.getRootWindowInsets(nativeView)
                ?.isVisible(androidx.core.view.WindowInsetsCompat.Type.ime()) == true
        if (keyboardVisible || imeInsets.getBottom(density) > 0) {
            keyboard?.hide()
            focus.clearFocus()
        } else if (picker != null) picker = null
        // Back leaves an edit, the chat draft as it was.
        else if (edit != null) {
            // A save in flight finishes first: its end clears the edit.
            if (!edit.busy) editing = null
        } else onBack()
    }
    var headerHeight by remember { mutableStateOf(90.dp) }
    // Where the conversation and the open picker's panel start, in the window, for a press outside.
    var conversationTop by remember { mutableFloatStateOf(0f) }
    var pickerTop by remember { mutableFloatStateOf(Float.MAX_VALUE) }
    var composerHeight by remember { mutableStateOf(90.dp) }
    var highlighted by remember(draftKey) { mutableStateOf<String?>(null) }
    var heldNewMessagesBefore by remember(draftKey) { mutableStateOf<String?>(null) }
    var newMessagesCaptured by remember(draftKey) { mutableStateOf(false) }
    var navigationSerial by remember(draftKey) { mutableLongStateOf(0L) }
    var jumpWindowRequest by remember(draftKey) { mutableStateOf<Pair<ULong, Int>?>(null) }
    var pendingSeekRequest by remember(draftKey) { mutableStateOf<Int?>(null) }
    var viewportPhase by
        remember(draftKey) { mutableStateOf<ViewportPhase>(ViewportPhase.Restoring) }
    fun dispatchViewport(event: ViewportEvent) {
        viewportPhase = reduceViewport(viewportPhase, event)
    }
    // Opened at a message (a search hit): bring it into view and highlight it, as a jump does.
    LaunchedEffect(draftKey) {
        focusMessage?.let {
            val serial = (++navigationSerial).toULong()
            jumpWindowRequest = serial to request
            dispatchViewport(ViewportEvent.JumpRequested(serial, it))
        }
    }
    val positionReady = viewportPhase !is ViewportPhase.Restoring
    val nearBottom by remember {
        derivedStateOf {
            listState.firstVisibleItemIndex == 0 && listState.firstVisibleItemScrollOffset == 0
        }
    }
    var latestPhase by remember(draftKey) { mutableStateOf(LatestPhase.FirstNew) }
    // Sheets and pickers that cover the list join this gate as their groups move.
    // The message sheet and what it opens.
    var selected by remember(draftKey) { mutableStateOf<String?>(null) }
    // The custom card whose long press opened the actions: Edit then edits that card.
    var selectedEmbed by remember(draftKey) { mutableStateOf<String?>(null) }
    var editingEmbeds by remember(draftKey) { mutableStateOf<Pair<MessageItem, Int>?>(null) }
    // Quick Preview: the cards whose rows offer it, and the one open (papo-link-cards-design §3).
    val cardPreviews = remember(draftKey) { CardPreviews() }
    var showingPins by remember(draftKey) { mutableStateOf(false) }
    var searching by rememberSaveable(draftKey) { mutableStateOf(false) }
    var reactionPeople by
        remember(draftKey) { mutableStateOf<Pair<String, FfiReactionEmoji?>?>(null) }
    val pins = rememberConversationPins(scope, channelId)
    // Another window in front means the list is not being looked at, whichever screen state opened
    // it: the composer's embed editor and file options are dialogs and take the focus.
    val windowFocused = androidx.compose.ui.platform.LocalWindowInfo.current.isWindowFocused
    val readingBlocked =
        overlayBlocking ||
            !windowFocused ||
            viewedMedia != null ||
            selected != null ||
            editingEmbeds != null ||
            cardPreviews.open != null ||
            reactionPeople != null ||
            showingPins ||
            searching ||
            picker != null ||
            showingMembers ||
            reactingTo != null
    val currentBlocked by rememberUpdatedState(readingBlocked)
    val liveUnreadStart =
        remember(rows) {
            rows.firstNotNullOfOrNull { (it as? FfiTimelineItem.Unread)?.beforeMessageId }
        }
    LaunchedEffect(draftKey, liveUnreadStart, nearBottom, readingBlocked, positionReady) {
        if (!newMessagesCaptured && rows.any { it.messageId() != null }) {
            heldNewMessagesBefore = liveUnreadStart
            newMessagesCaptured = true
        } else if (
            heldNewMessagesBefore == null &&
                liveUnreadStart != null &&
                (!nearBottom || readingBlocked || !positionReady)
        ) {
            heldNewMessagesBefore = liveUnreadStart
        }
    }
    val unreadHaloState =
        rememberUnreadHaloState(
            list = listState,
            rows = rows,
            catchUp = catchUp,
            catchUpEnabled = appearance.catchUpHourglass,
            olderExhausted = window?.olderExhausted == true,
        )

    fun rowAt(index: Int): FfiTimelineItem = rows.newestFirst(index)
    val target: String? =
        (viewportPhase as? ViewportPhase.Navigating)?.target
            ?: (opening as? FfiTimelineOpen.LiveAt)?.messageId?.takeIf { !positionReady }

    val clearsCatchUp =
        appearance.catchUpHourglass && nearBottom && live && arrivals == 0 && catchUp != null

    fun open(
        next: FfiTimelineOpen,
        from: (suspend () -> com.papo.sdk.generated.FfiTimeline)? = null,
    ) {
        opening = next
        seek = from
        request++
    }
    fun jumpToMessage(id: String) {
        if (id.isBlank()) return
        focus.clearFocus()
        keyboard?.hide()
        val serial = (++navigationSerial).toULong()
        // A message already in this window is scrolled to; any other opens a window around it.
        if (rows.none { it.messageId() == id }) {
            open(FfiTimelineOpen.FocusedAt(id))
            jumpWindowRequest = serial to request
        } else {
            jumpWindowRequest = null
        }
        dispatchViewport(ViewportEvent.JumpRequested(serial, id))
    }
    fun openOriginal(id: String) {
        latestPhase = LatestPhase.FirstNew
        jumpToMessage(id)
    }
    fun jumpToLatest() {
        highlighted = null
        jumpWindowRequest = null
        pendingSeekRequest = null
        latestPhase = LatestPhase.FirstNew
        dispatchViewport(ViewportEvent.LatestRequested)
        if (!live) open(FfiTimelineOpen.Live)
    }
    fun latestMessages() {
        if (clearsCatchUp) {
            coroutines.launch { window.clearCatchUp() }
            latestPhase = LatestPhase.FirstNew
        } else if (arrivals > 0 && latestPhase == LatestPhase.FirstNew) {
            val first = reading?.arrivals?.oldestUnseen?.id
            latestPhase = LatestPhase.Latest
            if (first != null) jumpToMessage(first) else jumpToLatest()
        } else jumpToLatest()
    }

    PositionRows(
        window,
        rows,
        listState,
        viewportPhase,
        restoreAnchor = target,
        restoreOffsetPx = savedPosition?.offsetUnits?.toInt() ?: 0,
        windowOpen = windowOpening is WindowOpening.Open,
        live = live,
        nearBottom = { nearBottom },
        dispatch = ::dispatchViewport,
        onLanded = { highlighted = it },
    )
    LaunchedEffect(shown, reading?.catchUp?.startTargetId) {
        val seekReq = pendingSeekRequest ?: return@LaunchedEffect
        val opened = shown ?: return@LaunchedEffect
        if (opened.failedRequest == seekReq) {
            pendingSeekRequest = null
        } else if (opened.request == seekReq) {
            val startTarget = reading?.catchUp?.startTargetId
            if (startTarget != null) {
                pendingSeekRequest = null
                val serial = (++navigationSerial).toULong()
                jumpWindowRequest = null
                dispatchViewport(ViewportEvent.JumpRequested(serial, startTarget))
            }
        }
    }
    LaunchedEffect(windowOpening) {
        val navigating = viewportPhase as? ViewportPhase.Navigating
        val waitingForRequest = jumpWindowRequest?.takeIf { it.first == navigating?.serial }?.second
        // A jump the SDK refused, or that opened somewhere else (the message is gone), ends; the
        // shown window stays.
        if (
            navigating != null &&
                shown != null &&
                waitingForRequest != null &&
                (shown.failedRequest == waitingForRequest ||
                    (shown.request == waitingForRequest &&
                        shown.anchor != navigating.target &&
                        rows.none { it.messageId() == navigating.target }))
        )
            dispatchViewport(
                ViewportEvent.Terminal(navigating.serial, NavigationResult.Unavailable)
            )
        if (windowOpening is WindowOpening.Refused) {
            (viewportPhase as? ViewportPhase.Navigating)?.let {
                dispatchViewport(ViewportEvent.Terminal(it.serial, NavigationResult.Failed))
            }
            if (viewportPhase is ViewportPhase.Restoring)
                dispatchViewport(ViewportEvent.Restored(following = false))
        }
    }
    LaunchedEffect(draftKey, highlighted) {
        val shown = highlighted ?: return@LaunchedEffect
        delay(1800)
        if (highlighted == shown) highlighted = null
    }
    // New messages at the live head follow the reader who is already there.
    LaunchedEffect(draftKey, rows.lastOrNull()?.let(::rowKey)) {
        val free = viewportPhase as? ViewportPhase.Free ?: return@LaunchedEffect
        if (free.following && live) {
            dispatchViewport(ViewportEvent.AutoScrollStarted)
            try {
                listState.animateScrollToItem(0)
            } finally {
                dispatchViewport(ViewportEvent.AutoScrollFinished)
            }
        }
    }
    LaunchedEffect(draftKey, nearBottom, listState.isScrollInProgress) {
        val free = viewportPhase as? ViewportPhase.Free
        if (free != null) {
            dispatchViewport(
                ViewportEvent.NearBottomChanged(nearBottom && !listState.isScrollInProgress)
            )
        }
    }
    // A focused window that paged down to the newest reopens live at what is shown, as desktop
    // does, so it follows new messages. The list keeps its place by row key across the swap.
    LaunchedEffect(window, live, window?.newerExhausted, openingNewer) {
        val current = window ?: return@LaunchedEffect
        if (live || openingNewer || !current.newerExhausted) return@LaunchedEffect
        val shownId =
            listState.layoutInfo.visibleItemsInfo
                .mapNotNull { it.key as? String }
                .firstOrNull(::isMessageKey) ?: return@LaunchedEffect
        open(FfiTimelineOpen.LiveAt(shownId))
    }
    HistoryPrefetch(
        listState,
        "$draftKey/$request",
        ready = window != null && positionReady && !seeking,
        canLoadOlder = window?.olderExhausted == false,
        canLoadNewer = window?.newerExhausted == false && !live,
        loading = window?.loadingOlder == true || window?.loadingNewer == true,
        loadOlder = {
            window?.let { coroutines.launch { it.paginate(FfiTimelineDirection.OLDER) } }
        },
        loadNewer = {
            window?.let { coroutines.launch { it.paginate(FfiTimelineDirection.NEWER) } }
        },
    )

    val currentSeeking by rememberUpdatedState(seeking)
    ReportReading(
        window,
        listState,
        canReport = {
            viewportCanReport(viewportPhase) && !currentBlocked && !currentSeeking
        },
        onReported = {
            if (nearBottom) {
                dispatchViewport(ViewportEvent.NearBottomChanged(true))
                if (latestPhase == LatestPhase.Latest) latestPhase = LatestPhase.FirstNew
            }
        },
        onSettled = { id, offsetPx ->
            runCatching {
                scope.session.saveReadingPosition(
                    channelId,
                    FfiReadingPosition(id, offsetPx.toLong()),
                )
            }
        },
    )

    val currentInteraction =
        rememberUpdatedState<(TimelineInteraction) -> Unit> { action ->
            when (action) {
                is TimelineInteraction.Reply -> {
                    composer.replyTo(action.id, mentionWhenReplying)
                    coroutines.launch {
                        withFrameNanos {}
                        composerFocus.requestFocus()
                        keyboard?.show()
                    }
                }
                is TimelineInteraction.Mention -> {
                    val name = scope.memberName(action.userId) ?: return@rememberUpdatedState
                    composer.update(composerDraft.mention(action.userId, name))
                    composerFocus.requestFocus()
                    keyboard?.show()
                }
                is TimelineInteraction.Jump -> openOriginal(action.id)
                is TimelineInteraction.Player -> activeMedia = action.id
                is TimelineInteraction.Select -> {
                    keyboard?.hide()
                    selected = action.id
                    selectedEmbed = action.embed
                }
                is TimelineInteraction.React ->
                    scope.work.launch {
                        scope.setReaction(
                            channelId,
                            action.id,
                            action.reaction.emoji(),
                            !action.reaction.mine,
                        )
                    }
                is TimelineInteraction.People ->
                    reactionPeople = action.id to action.reaction.emoji()
            }
        }
    val routed = remember(draftKey) { TimelineInteractions(currentInteraction) }

    val openViewer: (ViewerMedia) -> Unit = { media ->
        activeMedia = if (media.playback != null) media.id else null
        viewedMedia = media
    }
    CompositionLocalProvider(
        LocalMediaViewer provides openViewer,
        LocalViewedMedia provides viewedMedia,
        LocalInlinePlayer provides activeMedia,
        LocalPlaybackBookmarks provides playbackBookmarks,
        LocalMediaVisibilityRegistry provides mediaVisibility,
        LocalCardPreviews provides cardPreviews,
    ) {
        Box(
            Modifier.fillMaxSize()
                .conversationSwipeBack(
                    enabled = !overlayBlocking,
                    onBack = onBack,
                    onRevealing = onRevealingChannels,
                )
                .background(MaterialTheme.colorScheme.background)
                .imePadding()
                .onGloballyPositioned { conversationTop = it.positionInRoot().y }
                .closePickerOutside(
                    open = picker != null,
                    above = { pickerTop - conversationTop },
                    below = { with(density) { headerHeight.toPx() } },
                ) {
                    picker = null
                }
        ) {
            val navBarBottom =
                WindowInsets.navigationBars
                    .exclude(WindowInsets.ime)
                    .asPaddingValues()
                    .calculateBottomPadding()
            CompositionLocalProvider(LocalTimelineAnimationsVisible provides (picker == null)) {
                ConversationRows(
                    scope,
                    window,
                    rows,
                    listState,
                    refused = refused,
                    channelName = channelName,
                    contentPadding =
                        PaddingValues(
                            top = headerHeight + 8.dp,
                            bottom = composerHeight + navBarBottom + 8.dp,
                        ),
                    highlighted = highlighted,
                    // The pressed message stays lit above its sheet (§5); the message replied to or
                    // edited while its bar is open (`docs/design.md` §4, highlight.selected).
                    lit = selected ?: editing?.id ?: composer.reply,
                    newMessagesBefore = heldNewMessagesBefore,
                    interactive = !overlayBlocking && viewedMedia == null,
                    activePlayer = activeMedia,
                    interactions = routed,
                    onBounds = { listBounds = it },
                    viewport = listBounds,
                )
            }

            // Keep status symbols legible over scrolling messages while allowing the top unread
            // halo above this scrim to glow cleanly from the actual top screen edge behind the
            // floating header pill.
            if (header == null) {
                Box(
                    Modifier.align(Alignment.TopCenter)
                        .fillMaxWidth()
                        .height(
                            WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 20.dp
                        )
                        .background(
                            Brush.verticalGradient(
                                listOf(
                                    MaterialTheme.colorScheme.background,
                                    MaterialTheme.colorScheme.background,
                                    Color.Transparent,
                                )
                            )
                        )
                )
            }

            ConversationUnreadHalos(state = unreadHaloState)

            Box(Modifier.fillMaxSize().navigationBarsPadding()) {
                // The call row tucks into its capsule while reading older messages or typing
                // (§7.2).
                val typing = WindowInsets.ime.getBottom(density) > 0
                val tuck = rememberCallTuck(away = !nearBottom || typing)
                CompositionLocalProvider(LocalCallTuck provides tuck) {
                    if (header != null) header { headerHeight = it }
                    else
                        ConversationHeader(
                            scope,
                            channelName,
                            channelTopic,
                            direct,
                            descriptionExpanded,
                            onToggleDescription = {
                                descriptionTouched = true
                                descriptionExpanded = !descriptionExpanded
                            },
                            onBack = onBack,
                            onSearch = {
                                keyboard?.hide()
                                focus.clearFocus()
                                searching = true
                            },
                            onPins = {
                                keyboard?.hide()
                                focus.clearFocus()
                                showingPins = true
                            },
                            onMembers = {
                                keyboard?.hide()
                                showingMembers = true
                            },
                            onHeight = { headerHeight = it },
                        )
                }
                // The call's video, when it shows here, hangs under the header (§7.3).
                CallVideoCard(
                    // One gap under the header pill: its height less its own margins, plus the gap.
                    top = headerHeight - LocalUiDimensions.current.floatingPadding * 2 + 8.dp
                )
                ConversationShortcuts(
                    composerHeight = composerHeight,
                    hourglass = appearance.catchUpHourglass && catchUp != null,
                    haloState = unreadHaloState,
                    latest =
                        (!nearBottom || !live || appearance.catchUpHourglass && catchUp != null) &&
                            rows.isNotEmpty(),
                    clearsCatchUp = clearsCatchUp,
                    arrivals = arrivals,
                    latestLabel =
                        if (clearsCatchUp) ui(R.string.clear_catch_up_block)
                        else if (arrivals > 0 && latestPhase == LatestPhase.FirstNew)
                            ui(R.string.go_to_first_new_message)
                        else ui(R.string.latest_messages),
                    onHourglass = {
                        latestPhase = LatestPhase.FirstNew
                        focus.clearFocus()
                        keyboard?.hide()
                        val startTarget = catchUp?.startTargetId
                        if (
                            startTarget != null &&
                                catchUp.needsHistory == false &&
                                rows.any { it.messageId() == startTarget }
                        ) {
                            jumpToMessage(startTarget)
                        } else {
                            window?.let { from ->
                                open(FfiTimelineOpen.Live) { from.seekCatchUp() }
                                pendingSeekRequest = request
                            }
                        }
                    },
                    onLatest = ::latestMessages,
                )
                ConversationComposerBar(
                    scope,
                    channelId,
                    channelName,
                    direct,
                    composer,
                    rows,
                    opening = openingNewer,
                    seeking = seeking,
                    focusRequester = composerFocus,
                    edit = edit,
                    onEditDone = { editing = null },
                    onCancelOpening = { jumpToLatest() },
                    onOpenOriginal = ::openOriginal,
                    onSent = { jumpToLatest() },
                    pickerTab = picker,
                    // A tab's button opens the picker on it, and closes it when it is the open one.
                    // Opening lowers the keyboard (§5); the field taking focus closes the picker.
                    onPicker = { tab ->
                        if (picker == tab) picker = null
                        else {
                            keyboard?.hide()
                            focus.clearFocus()
                            picker = tab
                        }
                    },
                    onFieldFocus = { picker = null },
                    onHeight = { composerHeight = it },
                )
                picker?.let { tab ->
                    ExpressionPicker(
                        scope,
                        tab,
                        onPickEmoji = { emoji ->
                            val token = emoji.composerToken(scope)
                            val edited = edit
                            if (token.isEmpty()) Unit
                            else if (edited != null) edited.draft = edited.draft.insert(token)
                            else composer.update(composer.draft.insert(token))
                        },
                        onPickGif = { choice ->
                            picker = null
                            composer.sendGif(choice) { jumpToLatest() }
                        },
                        onDetail = { pickerDetail = it },
                        onPanelTop = { pickerTop = it },
                        modifier =
                            Modifier.align(Alignment.BottomCenter)
                                .fillMaxWidth()
                                .fillMaxHeight()
                                // As wide as the composer, and the same gap above it as at its
                                // sides:
                                // the composer's height already holds its own top padding.
                                .padding(
                                    top = headerHeight + 8.dp,
                                    bottom =
                                        composerHeight - LocalUiDimensions.current.composerPadding,
                                )
                                .padding(LocalUiDimensions.current.composerPadding)
                                .zIndex(5f),
                    )
                }
                // Over the header, the timeline and the composer while it is grown.
                Box(Modifier.fillMaxSize().zIndex(6f)) {
                    ConversationSearch(
                        searching,
                        scope,
                        channelId,
                        channelName,
                        direct,
                        onClose = { searching = false },
                        onOpenHere = ::openOriginal,
                        onOpenElsewhere = onOpenMessage,
                    )
                }
            }
        }
    }
    selected?.let { id ->
        val message = rows.firstNotNullOfOrNull { row ->
            row.takeIf { it.messageId() == id }?.let { window?.item(it) }
        }
        if (message == null) selected = null
        else
            MessageActionsSheet(
                scope,
                channelId,
                message,
                pins.pinned(message.id),
                embed = selectedEmbed,
                previews = cardPreviews.offeredBy(message.id, message.message),
                onDismiss = { selected = null },
            ) { result ->
                when (result) {
                    is MessageSheetResult.Reply ->
                        currentInteraction.value(TimelineInteraction.Reply(result.id))
                    is MessageSheetResult.Edit -> editing = result.message
                    is MessageSheetResult.EditEmbeds ->
                        editingEmbeds = result.message to result.index
                    is MessageSheetResult.MoreReactions -> reactingTo = result.id
                    is MessageSheetResult.Preview ->
                        cardPreviews.show(message.id, result.card.snapshot().embedId)
                }
            }
    }
    cardPreviews
        .currentCard { id ->
            rows.firstNotNullOfOrNull { row ->
                row.takeIf { it.messageId() == id }?.let { window?.item(it)?.message }
            }
        }
        ?.let { card ->
            // The sheet's pictures open the same viewer as the timeline's.
            CompositionLocalProvider(LocalMediaViewer provides openViewer) {
                QuickPreviewSheet(
                    scope,
                    card,
                    onPlayer = { activeMedia = it },
                    onDismiss = cardPreviews::close,
                )
            }
        }
    editingEmbeds?.let { (message, index) ->
        EditMessageEmbeds(scope, channelId, message, index) { editingEmbeds = null }
    }
    pickerDetail?.let { id -> EmojiDetails(scope, id) { pickerDetail = null } }
    if (showingMembers)
        MembersSheet(
            scope,
            serverName,
            onDismiss = { showingMembers = false },
            onProfile = { openProfile(it) },
        )
    reactingTo?.let { id ->
        ReactionEmojiSheet(scope, onDismiss = { reactingTo = null }) { emoji ->
            reactingTo = null
            scope.work.launch { scope.setReaction(channelId, id, emoji, add = true) }
        }
    }
    if (showingPins)
        PinnedMessages(
            scope,
            channelId,
            channelName,
            pins,
            onDismiss = { showingPins = false },
            onOpen = ::openOriginal,
        )
    reactionPeople?.let { (id, emoji) ->
        val message = rows.firstNotNullOfOrNull { row ->
            row.takeIf { it.messageId() == id }?.let { window?.item(it) }
        }
        if (message == null) reactionPeople = null
        else ReactionPeople(scope, channelId, message, emoji) { reactionPeople = null }
    }
    viewedMedia?.let { media ->
        CompositionLocalProvider(LocalPlaybackBookmarks provides playbackBookmarks) {
            MediaViewer(media) { viewedMedia = null }
        }
    }
}
