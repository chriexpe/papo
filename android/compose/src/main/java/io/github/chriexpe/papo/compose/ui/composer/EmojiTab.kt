// The picker's Emoji tab (papo-compose-design §5, Christian 2026-12-12; `docs/design.md` §16.2):
// search on top, the sections as one scrolling row of icons, then the grid: Frequently used, your
// favourite server emoji, this server's emoji under its name, and the Unicode categories. The
// ranking, the table and its search are the SDK's; what a pick does is the caller's.

@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

package io.github.chriexpe.papo.compose.ui.composer

import android.content.Context
import android.graphics.drawable.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.layout.LazyLayoutCacheWindow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import coil3.ImageLoader
import coil3.asDrawable
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import com.papo.sdk.generated.FfiCustomEmoji
import com.papo.sdk.generated.FfiEmojiCategory
import com.papo.sdk.generated.FfiEmojiSuggestion
import com.papo.sdk.generated.FfiReactionEmoji
import com.papo.sdk.generated.searchUnicodeEmoji
import com.papo.sdk.generated.unicodeEmojis
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.MediaImages
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PickerSearch
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.DirectionsCar
import io.github.chriexpe.papo.compose.ui.icons.EmojiEmotions
import io.github.chriexpe.papo.compose.ui.icons.Flag
import io.github.chriexpe.papo.compose.ui.icons.Lightbulb
import io.github.chriexpe.papo.compose.ui.icons.LocalCafe
import io.github.chriexpe.papo.compose.ui.icons.Pets
import io.github.chriexpe.papo.compose.ui.icons.Schedule
import io.github.chriexpe.papo.compose.ui.icons.SportsSoccer
import io.github.chriexpe.papo.compose.ui.icons.StarBorder
import io.github.chriexpe.papo.compose.ui.messages.emoji
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.server.LocalServerIdentities
import io.github.chriexpe.papo.compose.ui.server.ServerIcon
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The grid's columns at every width (Christian, 2026-12-12). On a 360 dp phone a cell is 41 dp,
 * under the 44 dp target: he chose eight there over seven.
 */
private const val COLUMNS = 8

/** The Unicode table and its alias search are the SDK's; a large search stays bounded. */
private const val UNICODE_SEARCH_LIMIT = 400u

/** Brief settle delay before resuming animated emoji playback after scrolling stops. */
private const val SCROLL_RESUME_DELAY_MS = 120L

/**
 * Shared Unicode table, prewarmed off the main thread once per process so the first emoji picker
 * open does not block composition on a 1,898-entry UniFFI call and grouping pass.
 */
internal object UnicodeEmojiCatalog {
    @Volatile private var cached: Map<FfiEmojiCategory, List<FfiReactionEmoji.Unicode>>? = null
    private val warming = AtomicBoolean(false)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    fun current(): Map<FfiEmojiCategory, List<FfiReactionEmoji.Unicode>>? = cached

    fun warmAsync() {
        if (cached != null || !warming.compareAndSet(false, true)) return
        scope.launch { build() }
    }

    suspend fun load(): Map<FfiEmojiCategory, List<FfiReactionEmoji.Unicode>> =
        cached ?: withContext(Dispatchers.Default) { build() }

    private fun build(): Map<FfiEmojiCategory, List<FfiReactionEmoji.Unicode>> =
        cached
            ?: unicodeEmojis()
                .groupBy({ it.category }, { FfiReactionEmoji.Unicode(it.glyph) })
                .also { cached = it }
}

/** One section of the grid, and its place in the icon row. */
private class EmojiSection(
    val key: String,
    val title: String,
    val icon: @Composable () -> Unit,
    val emoji: List<FfiReactionEmoji>,
)

/**
 * The Emoji tab. [showFavorites] adds the favourite server emoji (the composer's picker; a
 * reaction's has none). [onSearchFocus] runs when the search takes the keyboard, so the picker can
 * grow to hold it. A server emoji's long press opens its details ([onDetail]).
 */
@Composable
internal fun EmojiTab(
    scope: AccountScope,
    showFavorites: Boolean,
    onPick: (FfiReactionEmoji) -> Unit,
    onDetail: (String) -> Unit,
    modifier: Modifier = Modifier,
    onSearchFocus: () -> Unit = {},
) {
    val look = PapoTheme.look
    val context = LocalContext.current
    val density = LocalDensity.current
    val imageLoader = remember(context) { MediaImages.loader(context) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val lifecycleState by lifecycle.currentStateFlow.collectAsState()
    val animationsAllowed =
        lifecycleState.isAtLeast(Lifecycle.State.RESUMED) &&
            LocalClientPreferences.current.animations
    val unicodeByCategory by
        produceState(UnicodeEmojiCatalog.current()) {
            if (value == null) value = UnicodeEmojiCatalog.load()
        }
    var query by rememberSaveable { mutableStateOf("") }
    // A leading or trailing `:` is dropped, as a shortcode is typed (§16.1).
    val trimmed = query.trim().trim(':')
    val sections = rememberSections(scope, trimmed, showFavorites, unicodeByCategory)
    val emojisById = scope.emojis
    val cellCorner = remember(look.blockInner) { RoundedCornerShape(look.blockInner) }
    Column(modifier.testTag("emoji-picker")) {
        PickerSearch(
            query,
            { query = it },
            ui(R.string.picker_search_emoji),
            onFocus = onSearchFocus,
        )
        Box(Modifier.weight(1f).fillMaxWidth()) {
            val grid =
                rememberLazyGridState(
                    cacheWindow =
                        remember { LazyLayoutCacheWindow(aheadFraction = 1f, behindFraction = 1f) }
                )
            // Pause animated custom emoji playback during active scroll and resume after settle.
            var scrolling by remember(grid) { mutableStateOf(false) }
            LaunchedEffect(grid) {
                snapshotFlow { grid.isScrollInProgress }
                    .collectLatest { moving ->
                        if (moving) scrolling = true
                        else {
                            delay(SCROLL_RESUME_DELAY_MS)
                            scrolling = false
                        }
                    }
            }
            val animateEmoji = animationsAllowed && !scrolling
            // Each section's heading index, for the icon row's jumps and its current icon.
            val starts =
                remember(sections) {
                    var index = 0
                    sections.map { section ->
                        val start = index
                        index += 1 + section.emoji.size
                        start
                    }
                }
            // A section that arrives above the top one (Frequently used, once the usage loads)
            // shows at the top instead of pushing the view down, unless you have scrolled.
            var topKey by remember { mutableStateOf<String?>(null) }
            LaunchedEffect(sections) {
                val oldTop = sections.indexOfFirst { it.key == topKey }
                topKey = sections.firstOrNull()?.key
                val atOldTop =
                    grid.firstVisibleItemScrollOffset == 0 &&
                        (grid.firstVisibleItemIndex == 0 ||
                            grid.firstVisibleItemIndex == starts.getOrNull(oldTop))
                if (oldTop > 0 && atOldTop) grid.scrollToItem(0)
            }
            Column {
                if (trimmed.isEmpty()) EmojiSectionBar(sections, starts, grid)
                BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                    // Compute shared cell dimensions once for the entire 8-column grid instead of
                    // running a SubcomposeLayout (BoxWithConstraints) per cell.
                    val cellWidth = ((maxWidth - look.spaceMd * 2) / COLUMNS).coerceAtLeast(1.dp)
                    val cellSide = min(cellWidth, 40.dp)
                    val glyphDp = cellSide * 0.75f
                    val glyphPx = with(density) { glyphDp.roundToPx().coerceAtLeast(1) }
                    val unicodeSp = with(density) { (cellSide * 0.62f).toSp() }
                    LazyVerticalGrid(
                        GridCells.Fixed(COLUMNS),
                        state = grid,
                        // The search well's inset: icons, headings and cells start at its edge.
                        modifier = Modifier.fillMaxSize().padding(horizontal = look.spaceMd),
                        contentPadding = PaddingValues(bottom = look.spaceLg),
                    ) {
                        sections.forEach { section ->
                            item(
                                key = "h/${section.key}",
                                contentType = "heading",
                                span = { GridItemSpan(maxLineSpan) },
                            ) {
                                SectionHeading(section)
                            }
                            items(
                                section.emoji.size,
                                key = { "${section.key}/${section.emoji[it].key()}" },
                                contentType = {
                                    if (section.emoji[it] is FfiReactionEmoji.Custom) "custom"
                                    else "unicode"
                                },
                            ) { index ->
                                val item = section.emoji[index]
                                EmojiCell(
                                    scope = scope,
                                    emoji = item,
                                    custom =
                                        if (item is FfiReactionEmoji.Custom)
                                            emojisById[item.emojiId]
                                        else null,
                                    glyphDp = glyphDp,
                                    glyphPx = glyphPx,
                                    unicodeSp = unicodeSp,
                                    cornerShape = cellCorner,
                                    context = context,
                                    imageLoader = imageLoader,
                                    animateEmoji = animateEmoji,
                                    onPick = onPick,
                                    onDetail = onDetail,
                                )
                            }
                        }
                        if (sections.all { it.emoji.isEmpty() })
                            item(contentType = "empty", span = { GridItemSpan(maxLineSpan) }) {
                                Text(
                                    if (trimmed.isEmpty())
                                        ui(R.string.this_server_hasn_t_added_emoji_yet)
                                    else ui(R.string.picker_no_emoji, trimmed),
                                    Modifier.padding(look.spaceLg),
                                    style = look.type.small,
                                    color = PapoTheme.colors.textMuted,
                                )
                            }
                    }
                }
            }
        }
    }
}

/**
 * Isolates scroll-driven active-section tracking so crossing sections never recomposes the grid.
 */
@Composable
private fun EmojiSectionBar(
    sections: List<EmojiSection>,
    starts: List<Int>,
    grid: LazyGridState,
) {
    val coroutines = rememberCoroutineScope()
    val current by
        remember(starts, grid) {
            derivedStateOf {
                starts.indexOfLast { it <= grid.firstVisibleItemIndex }.coerceAtLeast(0)
            }
        }
    SectionIcons(sections, current) { index ->
        coroutines.launch { grid.scrollToItem(starts[index]) }
    }
}

/**
 * The sections in the order Christian settled (2026-12-12): Frequently used, the favourite server
 * emoji, this server's emoji under its name, then the Unicode categories. A search keeps the
 * server's matches before Unicode's (§16.2), without the categories.
 */
@Composable
private fun rememberSections(
    scope: AccountScope,
    trimmed: String,
    showFavorites: Boolean,
    unicodeByCategory: Map<FfiEmojiCategory, List<FfiReactionEmoji.Unicode>>?,
): List<EmojiSection> {
    val identity = LocalServerIdentities.current[scope.account.serverId]
    val serverName = identity?.name ?: scope.metadata?.server?.name.orEmpty()
    val serverIcon: @Composable () -> Unit =
        remember(serverName, identity?.icon) {
            { ServerIcon(serverName, identity?.icon, Modifier.size(20.dp)) }
        }
    val frequentTitle = ui(R.string.picker_frequent)
    val unicodeTitle = ui(R.string.picker_unicode)
    val favoritesTitle = ui(R.string.favorites)
    val categoryTitles = EMOJI_CATEGORIES.map { ui(it.titleId) }
    val emojis = scope.emojis
    val favorites =
        remember(showFavorites, scope.favoriteStickers, emojis) {
            if (showFavorites)
                scope.favoriteStickers.filter { it in emojis }.map { FfiReactionEmoji.Custom(it) }
            else emptyList()
        }
    // Derived, so the section appears when the catalog or the usage arrives after the picker opens.
    val frequent by remember(scope) { derivedStateOf { scope.frequentEmoji(COLUMNS * 2) } }
    // The titles are keys too: a language change redraws the headings.
    return remember(
        scope,
        emojis,
        trimmed,
        frequent,
        favorites,
        serverName,
        identity,
        frequentTitle,
        categoryTitles,
        unicodeByCategory,
    ) {
        val custom =
            emojis.values
                .filter { trimmed.isEmpty() || it.name.contains(trimmed, ignoreCase = true) }
                .sortedWith(
                    compareBy<FfiCustomEmoji> {
                            trimmed.isNotEmpty() && !it.name.startsWith(trimmed, ignoreCase = true)
                        }
                        .thenBy(String.CASE_INSENSITIVE_ORDER) { it.name }
                )
                .map { FfiReactionEmoji.Custom(it.id) }
        val server = EmojiSection("server", serverName, serverIcon, custom)
        if (trimmed.isNotEmpty()) {
            val unicode =
                searchUnicodeEmoji(trimmed, UNICODE_SEARCH_LIMIT).mapNotNull {
                    (it as? FfiEmojiSuggestion.Unicode)
                        ?.emoji
                        ?.glyph
                        ?.let(FfiReactionEmoji::Unicode)
                }
            return@remember listOf(server, EmojiSection("unicode", unicodeTitle, {}, unicode))
                .filter {
                    it.emoji.isNotEmpty()
                }
        }
        buildList {
            if (frequent.isNotEmpty())
                add(
                    EmojiSection("frequent", frequentTitle, icon(Icons.Outlined.Schedule), frequent)
                )
            if (favorites.isNotEmpty())
                add(
                    EmojiSection(
                        "favorites",
                        favoritesTitle,
                        icon(Icons.Outlined.StarBorder),
                        favorites,
                    )
                )
            if (custom.isNotEmpty()) add(server)
            val unicodeTable = unicodeByCategory.orEmpty()
            EMOJI_CATEGORIES.forEachIndexed { index, category ->
                val glyphs = unicodeTable[category.category].orEmpty()
                if (glyphs.isNotEmpty())
                    add(
                        EmojiSection(
                            category.category.name,
                            categoryTitles[index],
                            icon(category.icon),
                            glyphs,
                        )
                    )
            }
        }
    }
}

private fun icon(image: ImageVector): @Composable () -> Unit = {
    Icon(image, null, Modifier.size(20.dp))
}

/** A Unicode category, its heading and its icon (`docs/design.md` §16.2, icons in §13). */
private class EmojiCategory(val category: FfiEmojiCategory, val titleId: Int, val icon: ImageVector)

private val EMOJI_CATEGORIES =
    listOf(
        EmojiCategory(
            FfiEmojiCategory.SMILEYS_AND_PEOPLE,
            R.string.emoji_cat_smileys,
            Icons.Outlined.EmojiEmotions,
        ),
        EmojiCategory(
            FfiEmojiCategory.ANIMALS_AND_NATURE,
            R.string.emoji_cat_nature,
            Icons.Outlined.Pets,
        ),
        EmojiCategory(
            FfiEmojiCategory.FOOD_AND_DRINK,
            R.string.emoji_cat_food,
            Icons.Outlined.LocalCafe,
        ),
        EmojiCategory(
            FfiEmojiCategory.ACTIVITIES,
            R.string.emoji_cat_activities,
            Icons.Outlined.SportsSoccer,
        ),
        EmojiCategory(
            FfiEmojiCategory.TRAVEL_AND_PLACES,
            R.string.emoji_cat_travel,
            Icons.Outlined.DirectionsCar,
        ),
        EmojiCategory(
            FfiEmojiCategory.OBJECTS,
            R.string.emoji_cat_objects,
            Icons.Outlined.Lightbulb,
        ),
        EmojiCategory(
            FfiEmojiCategory.SYMBOLS,
            R.string.emoji_cat_symbols,
            Icons.Outlined.FavoriteBorder,
        ),
        EmojiCategory(FfiEmojiCategory.FLAGS, R.string.emoji_cat_flags, Icons.Outlined.Flag),
    )

/** The sections as one scrolling row of icons; the one in view is lit. */
@Composable
private fun SectionIcons(sections: List<EmojiSection>, current: Int, onJump: (Int) -> Unit) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val row = rememberLazyListState()
    // The current section's icon stays whole in view, as the grid scrolls or a section arrives.
    LaunchedEffect(current, sections) {
        val info = row.layoutInfo
        val item = info.visibleItemsInfo.firstOrNull { it.index == current }
        val whole =
            item != null && item.offset >= 0 && item.offset + item.size <= info.viewportEndOffset
        if (!whole) row.scrollToItem(current)
    }
    LazyRow(
        Modifier.fillMaxWidth().padding(vertical = look.spaceXs).testTag("emoji-sections"),
        state = row,
        contentPadding = PaddingValues(horizontal = look.spaceMd),
    ) {
        items(sections.size, key = { sections[it].key }) { index ->
            val section = sections[index]
            val on = index == current
            Box(
                Modifier.size(44.dp)
                    .clip(RoundedCornerShape(look.pillCorner(44.dp)))
                    .background(
                        if (on) colors.accentSoft
                        else androidx.compose.ui.graphics.Color.Transparent
                    )
                    .clickable(role = Role.Tab) { onJump(index) }
                    .semantics {
                        contentDescription = section.title
                        selected = on
                    },
                contentAlignment = Alignment.Center,
            ) {
                androidx.compose.runtime.CompositionLocalProvider(
                    androidx.compose.material3.LocalContentColor provides
                        if (on) colors.link else colors.textSecondary
                ) {
                    section.icon()
                }
            }
        }
    }
}

/** A section's heading: caption-sized, 600, muted; the server's carries its tile. */
@Composable
private fun SectionHeading(section: EmojiSection) {
    val look = PapoTheme.look
    Row(
        Modifier.fillMaxWidth().padding(top = look.spaceMd, bottom = look.spaceXs).semantics {
            heading()
        },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
    ) {
        if (section.key == "server") section.icon()
        Text(section.title, style = look.type.captionStrong, color = PapoTheme.colors.textMuted)
    }
}

/** One square cell; a server emoji's long press opens its details. */
@Composable
private fun EmojiCell(
    scope: AccountScope,
    emoji: FfiReactionEmoji,
    custom: FfiCustomEmoji?,
    glyphDp: Dp,
    glyphPx: Int,
    unicodeSp: TextUnit,
    cornerShape: RoundedCornerShape,
    context: Context,
    imageLoader: ImageLoader,
    animateEmoji: Boolean,
    onPick: (FfiReactionEmoji) -> Unit,
    onDetail: (String) -> Unit,
) {
    val label =
        when (emoji) {
            is FfiReactionEmoji.Custom ->
                ui(R.string.custom_emoji_name_accessibility, custom?.name.orEmpty())
            is FfiReactionEmoji.Unicode -> ui(R.string.emoji_value, emoji.glyph)
        }
    Box(
        Modifier.fillMaxWidth()
            .aspectRatio(1f)
            .clip(cornerShape)
            .combinedClickable(
                onClick = { onPick(emoji) },
                onLongClick = (emoji as? FfiReactionEmoji.Custom)?.let { { onDetail(it.emojiId) } },
            )
            .semantics {
                role = Role.Button
                contentDescription = label
            },
        contentAlignment = Alignment.Center,
    ) {
        when (emoji) {
            is FfiReactionEmoji.Custom ->
                EmojiPickerCustomGlyph(
                    scope = scope,
                    custom = custom,
                    glyphDp = glyphDp,
                    glyphPx = glyphPx,
                    context = context,
                    imageLoader = imageLoader,
                    animate = animateEmoji,
                )
            is FfiReactionEmoji.Unicode -> Text(emoji.glyph, fontSize = unicodeSp)
        }
    }
}

/**
 * Lightweight custom emoji tile for the 8-column picker grid: acquires and downsamples directly
 * during lazy-grid prefetch without per-cell lifecycle collectors or `onGloballyPositioned` state
 * writes, while keeping animated playback governed by the parent's lifecycle, animation preference,
 * and scroll state.
 */
@Composable
private fun EmojiPickerCustomGlyph(
    scope: AccountScope,
    custom: FfiCustomEmoji?,
    glyphDp: Dp,
    glyphPx: Int,
    context: Context,
    imageLoader: ImageLoader,
    animate: Boolean,
) {
    val media =
        remember(scope, custom?.id, custom?.createdAt) { custom?.let { scope.emojiImage(it) } }
    val request =
        remember(media, glyphPx) {
            media?.let { ImageRequest.Builder(context).data(it).size(glyphPx).build() }
        }
    var loaded by remember(media) { mutableStateOf(false) }
    var animation by remember(media) { mutableStateOf<Animatable?>(null) }
    DisposableEffect(animation) {
        val current = animation
        onDispose { current?.stop() }
    }
    SideEffect {
        animation?.let {
            if (animate) {
                if (!it.isRunning) it.start()
            } else if (it.isRunning) {
                it.stop()
            }
        }
    }
    Box(Modifier.size(glyphDp), contentAlignment = Alignment.Center) {
        if (!loaded)
            Text(
                custom?.let { ":${it.name}:" } ?: ":?:",
                style = MaterialTheme.typography.labelSmall,
                maxLines = 1,
            )
        if (request != null && custom != null)
            AsyncImage(
                model = request,
                contentDescription = null,
                imageLoader = imageLoader,
                modifier = Modifier.fillMaxSize(),
                contentScale = ContentScale.Fit,
                onSuccess = { result ->
                    loaded = true
                    val anim = result.result.image.asDrawable(context.resources) as? Animatable
                    animation = anim
                    if (anim != null) {
                        if (animate) {
                            if (!anim.isRunning) anim.start()
                        } else if (anim.isRunning) {
                            anim.stop()
                        }
                    }
                },
                onError = {
                    loaded = false
                    animation = null
                },
            )
    }
}
