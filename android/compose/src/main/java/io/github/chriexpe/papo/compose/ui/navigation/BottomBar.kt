// The bottom bar (papo-compose-design §2.2): Chats alone in the first pill, since it belongs to the
// active server, and Direct · Activity · Servers, which cover every server, in the second
// (Christian, 2026-12-12). A thumb slides within the second pill. Holding Servers grows the server
// quick switch (§2.3). Owns the bar and its badges' look; which tab shows is the shell's.

package io.github.chriexpe.papo.compose.ui.navigation

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.HoldEdge
import io.github.chriexpe.papo.compose.ui.common.HoldStackButton
import io.github.chriexpe.papo.compose.ui.common.HoldTarget
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.ChatBubbleOutline
import io.github.chriexpe.papo.compose.ui.icons.Dns
import io.github.chriexpe.papo.compose.ui.icons.NotificationsNone
import io.github.chriexpe.papo.compose.ui.icons.Tag
import io.github.chriexpe.papo.compose.ui.server.labelId
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.labelId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The four top-level tabs (§2.2). */
internal enum class AppTab {
    Chats,
    Direct,
    Activity,
    Servers,
}

/** What a tab's badge shows. */
internal sealed interface TabBadge {
    data object None : TabBadge

    data object Dot : TabBadge

    data class Count(val label: String) : TabBadge
}

/** The bar's height (§2.2) at ordinary text sizes. */
internal val BAR_HEIGHT = 60.dp

/** The most Android's text scale enlarges a tab's label. */
private const val MAX_LABEL_SCALE = 1.5f

/** How far tabs sit inside their pill. */
private val INSET = 4.dp

/**
 * The bottom bar with [selected] lit. [servers] are the quick switch's targets when Servers is
 * held; [badges] says what each tab's badge shows.
 */
@Composable
internal fun BottomBar(
    selected: AppTab,
    onSelect: (AppTab) -> Unit,
    badges: Map<AppTab, TabBadge>,
    servers: List<HoldTarget>,
    modifier: Modifier = Modifier,
) {
    val look = PapoTheme.look
    Row(
        // Both pills share one height: 60, or taller when large text needs it.
        modifier
            .widthIn(max = 480.dp)
            .fillMaxWidth()
            .height(IntrinsicSize.Min)
            .heightIn(min = BAR_HEIGHT),
        horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
    ) {
        // As wide as its one tab: its content's width, never the row's.
        GlassPill(
            Modifier.fillMaxHeight().width(IntrinsicSize.Max).testTag("chats-navigation"),
            shape = look.pillShape,
        ) {
            Box(Modifier.padding(INSET)) {
                Tab(
                    AppTab.Chats,
                    selected == AppTab.Chats,
                    badges[AppTab.Chats] ?: TabBadge.None,
                    Modifier.widthIn(min = 76.dp).fillMaxHeight(),
                    lit = true,
                ) {
                    onSelect(AppTab.Chats)
                }
            }
        }
        AcrossServers(selected, onSelect, badges, servers, Modifier.weight(1f).fillMaxHeight())
    }
}

/** The second pill: Direct, Activity and Servers, with a thumb that slides between them. */
@Composable
private fun AcrossServers(
    selected: AppTab,
    onSelect: (AppTab) -> Unit,
    badges: Map<AppTab, TabBadge>,
    servers: List<HoldTarget>,
    modifier: Modifier,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val motion = PapoTheme.motion
    val tabs = listOf(AppTab.Direct, AppTab.Activity, AppTab.Servers)
    val index = tabs.indexOf(selected)
    // The thumb rests where it was while Chats is chosen, and fades out there.
    val position by
        animateFloatAsState(index.coerceAtLeast(0).toFloat(), motion.slide(), label = "bar thumb")
    val shown by
        animateFloatAsState(if (index >= 0) 1f else 0f, motion.fade(), label = "bar thumb fade")
    GlassPill(modifier.testTag("chat-navigation"), shape = look.pillShape) {
        Row(
            Modifier.fillMaxSize()
                .drawBehind {
                    val inset = INSET.toPx()
                    val width = (size.width - inset * 2) / tabs.size
                    val height = size.height - inset * 2
                    drawRoundRect(
                        colors.accentSoft,
                        topLeft = Offset(inset + width * position, inset),
                        size = Size(width, height),
                        cornerRadius = CornerRadius(look.pillCorner(size.height) - inset),
                        alpha = shown,
                    )
                }
                .padding(INSET)
        ) {
            tabs.forEach { tab ->
                val badge = badges[tab] ?: TabBadge.None
                val cell = Modifier.weight(1f).fillMaxHeight()
                if (tab == AppTab.Servers)
                    HoldStackButton(
                        servers,
                        onTap = { onSelect(tab) },
                        tapLabel = ui(R.string.nav_servers),
                        modifier = cell.semantics { this.selected = selected == tab },
                        edge = HoldEdge.End,
                    ) {
                        TabFace(tab, selected == tab, badge, Modifier.fillMaxHeight())
                    }
                else Tab(tab, selected == tab, badge, cell) { onSelect(tab) }
            }
        }
    }
}

@Composable
private fun Tab(
    tab: AppTab,
    chosen: Boolean,
    badge: TabBadge,
    modifier: Modifier,
    lit: Boolean = false,
    onClick: () -> Unit,
) {
    val colors = PapoTheme.colors
    val fill by
        animateColorAsState(
            if (lit && chosen) colors.accentSoft
            else androidx.compose.ui.graphics.Color.Transparent,
            PapoTheme.motion.fade(),
            label = "tab fill",
        )
    Box(
        modifier
            .clip(PapoTheme.look.insidePill(INSET))
            .background(fill)
            .selectable(selected = chosen, role = Role.Tab, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        TabFace(tab, chosen, badge)
    }
}

@Composable
private fun TabFace(tab: AppTab, chosen: Boolean, badge: TabBadge, modifier: Modifier = Modifier) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val tint by
        animateColorAsState(
            if (chosen) colors.link else colors.textSecondary,
            PapoTheme.motion.fade(),
            label = "tab tint",
        )
    Column(
        modifier.fillMaxWidth().padding(horizontal = look.spaceXs),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically),
    ) {
        // The badge hangs off the icon's corner without moving the tab's layout.
        Box(Modifier.size(20.dp)) {
            Icon(tab.icon, null, Modifier.size(20.dp), tint = tint)
            TabBadgeMark(
                badge,
                Modifier.align(Alignment.TopStart)
                    .wrapContentSize(Alignment.TopStart, unbounded = true)
                    .offset(x = 12.dp, y = (-6).dp),
            )
        }
        // Labels grow with Android's text scale up to 150 %: past that four of them cannot share
        // a phone's width, and the icon and the spoken name still say which tab it is.
        val fontScale = LocalDensity.current.fontScale
        val cap = minOf(1f, MAX_LABEL_SCALE / fontScale)
        val style = look.type.smallMedium
        Text(
            ui(tab.labelId),
            style =
                style.copy(fontSize = style.fontSize * cap, lineHeight = style.lineHeight * cap),
            color = tint,
            maxLines = 1,
        )
    }
}

@Composable
private fun TabBadgeMark(badge: TabBadge, modifier: Modifier) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    when (badge) {
        TabBadge.None -> {}
        TabBadge.Dot -> Box(modifier.size(8.dp).background(colors.mention, CircleShape))
        is TabBadge.Count ->
            Box(
                modifier.clip(look.pillShape).background(colors.mention).padding(horizontal = 4.dp),
                contentAlignment = Alignment.Center,
            ) {
                val cap = minOf(1f, MAX_LABEL_SCALE / LocalDensity.current.fontScale)
                val style = look.type.captionStrong
                Text(
                    badge.label,
                    style =
                        style.copy(
                            fontSize = style.fontSize * cap,
                            lineHeight = style.fontSize * cap,
                        ),
                    color = colors.mentionOn,
                )
            }
    }
}

private val AppTab.icon: ImageVector
    get() =
        when (this) {
            AppTab.Chats -> Icons.Outlined.Tag
            AppTab.Direct -> Icons.Outlined.ChatBubbleOutline
            AppTab.Activity -> Icons.Outlined.NotificationsNone
            AppTab.Servers -> Icons.Outlined.Dns
        }

private val AppTab.labelId: Int
    get() =
        when (this) {
            AppTab.Chats -> R.string.nav_chats
            AppTab.Direct -> R.string.nav_direct
            AppTab.Activity -> R.string.nav_activity
            AppTab.Servers -> R.string.nav_servers
        }
