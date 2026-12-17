// The message sheet's parts (papo-compose-design §5): a sent message's actions (seven reaction
// cells, up to four tiles, the link, preview and copy rows, Delete apart) and an unsent message's
// (Retry, Copy text, Discard). The sheet and its steps are `MessageActionsSheet`'s.

package io.github.chriexpe.papo.compose.ui.messages

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiDeleteAs
import com.papo.sdk.generated.FfiLinkCard
import com.papo.sdk.generated.FfiMessagePresentation
import com.papo.sdk.generated.FfiPinChange
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.labelLines
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.AddReaction
import io.github.chriexpe.papo.compose.ui.icons.Code
import io.github.chriexpe.papo.compose.ui.icons.ContentCopy
import io.github.chriexpe.papo.compose.ui.icons.Description
import io.github.chriexpe.papo.compose.ui.icons.Link
import io.github.chriexpe.papo.compose.ui.icons.PushPin
import io.github.chriexpe.papo.compose.ui.icons.SentimentSatisfiedAlt
import io.github.chriexpe.papo.compose.ui.icons.Tag
import io.github.chriexpe.papo.compose.ui.icons.automirrored.OpenInNew
import io.github.chriexpe.papo.compose.ui.icons.automirrored.Reply
import io.github.chriexpe.papo.compose.ui.media.isPublicLink
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.launch

/** A sent message's actions, each only when the SDK allows it. */
@Composable
internal fun SentActions(
    scope: AccountScope,
    channelId: String,
    message: MessageItem,
    presentation: FfiMessagePresentation?,
    standalone: Boolean,
    cardIndex: Int?,
    /** The cards that offer Quick Preview, in link order. */
    previews: List<FfiLinkCard>,
    onResult: (MessageSheetResult) -> Unit,
    onReactions: () -> Unit,
    onDelete: () -> Unit,
    onPin: (FfiPinChange) -> Unit,
    /** A pin is in flight: the tiles wait and Pin shows progress. */
    pinning: Boolean,
    onDone: () -> Unit,
) {
    val clipboard = LocalClipboardManager.current
    val uriHandler = LocalUriHandler.current
    val actions = presentation?.actions
    if (!standalone && actions?.react == true)
        QuickReactions(scope, channelId, message, presentation.reactions, onDone) {
            onResult(MessageSheetResult.MoreReactions(message.id))
        }
    val text = remember(message.blocks) { plainText(message.blocks) { scope.memberName(it) } }
    val tiles = buildList {
        if (!standalone && actions?.reply == true)
            add(
                Tile(ui(R.string.reply), Icons.AutoMirrored.Outlined.Reply) {
                    onResult(MessageSheetResult.Reply(message.id))
                }
            )
        if (!standalone && actions?.edit == true)
            add(
                Tile(ui(R.string.tile_edit), Icons.Outlined.Edit) {
                    onResult(
                        if (cardIndex == null) MessageSheetResult.Edit(message)
                        else MessageSheetResult.EditEmbeds(message, cardIndex)
                    )
                }
            )
        when (actions?.pin) {
            FfiPinChange.PIN ->
                add(
                    Tile(ui(R.string.tile_pin), Icons.Outlined.PushPin, busy = pinning) {
                        onPin(FfiPinChange.PIN)
                    }
                )
            FfiPinChange.UNPIN ->
                add(
                    Tile(ui(R.string.tile_unpin), Icons.Outlined.PushPin, busy = pinning) {
                        onPin(FfiPinChange.UNPIN)
                    }
                )
            else -> {}
        }
        if (text.isNotBlank())
            add(
                Tile(ui(R.string.copy_text), Icons.Outlined.ContentCopy) {
                    clipboard.setText(AnnotatedString(text))
                    onDone()
                }
            )
    }
    if (tiles.isNotEmpty()) Tiles(tiles, enabled = !pinning)
    val links =
        remember(message.blocks) { message.blocks.links().filter(::isPublicLink).distinct() }
    RowGroup {
        links.forEach { url ->
            row {
                SettingRow(
                    ui(R.string.open_link),
                    summary = linkHost(url),
                    icon = Icons.AutoMirrored.Outlined.OpenInNew,
                    onClick = {
                        onDone()
                        uriHandler.openUri(url)
                    },
                    trailing = {
                        IconButton(
                            onClick = {
                                clipboard.setText(AnnotatedString(url))
                                onDone()
                            }
                        ) {
                            Icon(
                                Icons.Outlined.Link,
                                ui(R.string.copy_link),
                                tint = PapoTheme.colors.textSecondary,
                            )
                        }
                    },
                )
            }
        }
        // One Preview per card that has more than its row shows, after the Open link items.
        previews.forEach { card ->
            row {
                val view = remember(card) { card.snapshot() }
                SettingRow(
                    ui(R.string.card_preview),
                    summary = view.provider ?: view.page?.host,
                    icon = Icons.Outlined.Description,
                    onClick = { onResult(MessageSheetResult.Preview(card)) },
                )
            }
        }
        if (message.source.isNotBlank())
            row {
                SettingRow(
                    ui(R.string.copy_as_markdown),
                    icon = Icons.Outlined.Code,
                    onClick = {
                        clipboard.setText(AnnotatedString(message.source))
                        onDone()
                    },
                )
            }
        // A message still on its way has only a local ID.
        if (!message.pending)
            row {
                SettingRow(
                    ui(R.string.copy_id),
                    icon = Icons.Outlined.Tag,
                    onClick = {
                        clipboard.setText(AnnotatedString(message.id))
                        onDone()
                    },
                )
            }
        if (actions?.viewReactions == true && message.reactions.isNotEmpty())
            row {
                SettingRow(
                    ui(R.string.view_reactions),
                    icon = Icons.Outlined.SentimentSatisfiedAlt,
                    end = RowEnd.Opens(),
                    onClick = onReactions,
                )
            }
    }
    if (actions?.delete != null && actions.delete != FfiDeleteAs.UNSUPPORTED)
        RowGroup {
            row { SettingRow(ui(R.string.delete_message), danger = true, onClick = onDelete) }
        }
}

/** An unsent message's short sheet: Retry, Copy text, then Discard apart. */
@Composable
internal fun UnsentActions(
    scope: AccountScope,
    message: MessageItem,
    onRetry: () -> Unit,
    onDiscard: () -> Unit,
    onDone: () -> Unit,
) {
    val clipboard = LocalClipboardManager.current
    // Plain text, as a sent message's Copy text (`docs/design.md` §10).
    val text = remember(message.blocks) { plainText(message.blocks) { scope.memberName(it) } }
    RowGroup {
        row { SettingRow(ui(R.string.retry), icon = Icons.Outlined.Refresh, onClick = onRetry) }
        if (text.isNotBlank())
            row {
                SettingRow(
                    ui(R.string.copy_text),
                    icon = Icons.Outlined.ContentCopy,
                    onClick = {
                        clipboard.setText(AnnotatedString(text))
                        onDone()
                    },
                )
            }
    }
    RowGroup { row { SettingRow(ui(R.string.discard), danger = true, onClick = onDiscard) } }
}

/** Seven equal cells: your six most used reactions, then More emoji (§5). */
@Composable
private fun QuickReactions(
    scope: AccountScope,
    channelId: String,
    message: MessageItem,
    chips: List<com.papo.sdk.generated.FfiReactionChip>,
    onDone: () -> Unit,
    onMore: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    // Derived, so the row fills in when the catalog arrives after the sheet opens.
    val quick by remember(scope) { derivedStateOf { scope.quickReactions(QUICK_REACTIONS) } }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(look.spaceSm)) {
        quick.forEach { emoji ->
            val mine = chips.any { it.emoji == emoji && it.mine }
            ReactionCell(
                mine,
                ui(R.string.react_with_1_s, emoji.token(scope)),
                Modifier.weight(1f),
                onClick = {
                    scope.work.launch { scope.setReaction(channelId, message.id, emoji, !mine) }
                    onDone()
                },
            ) {
                ReactionEmojiGlyph(emoji, 26)
            }
        }
        ReactionCell(false, ui(R.string.more_emoji), Modifier.weight(1f), onClick = onMore) {
            Icon(Icons.Outlined.AddReaction, null, tint = colors.textSecondary)
        }
    }
}

@Composable
private fun ReactionCell(
    mine: Boolean,
    label: String,
    modifier: Modifier,
    onClick: () -> Unit,
    content: @Composable () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Box(
        modifier
            .aspectRatio(1f)
            .heightIn(min = 44.dp)
            .clip(RoundedCornerShape(look.radiusPill))
            .background(if (mine) colors.accentSoft else colors.surfaceTile)
            .clickable(onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        content()
    }
}

/** One of the sheet's equal tiles. */
private class Tile(
    val label: String,
    val icon: ImageVector,
    val busy: Boolean = false,
    val onClick: () -> Unit,
)

/** Up to four equal tiles (§5): icon over label. */
@Composable
private fun Tiles(tiles: List<Tile>, enabled: Boolean) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    // Equal tiles: one that wraps its label makes the row taller, not itself alone.
    Row(
        Modifier.fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Min),
        horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
    ) {
        tiles.forEach { tile ->
            Column(
                Modifier.weight(1f)
                    .fillMaxHeight()
                    .heightIn(min = 64.dp)
                    .clip(RoundedCornerShape(look.radiusPill))
                    .background(colors.surfaceTile)
                    .clickable(enabled = enabled, onClick = tile.onClick)
                    .padding(vertical = look.spaceMd, horizontal = look.spaceXs),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement =
                    Arrangement.spacedBy(look.spaceXs, Alignment.CenterVertically),
            ) {
                if (tile.busy)
                    androidx.compose.material3.CircularProgressIndicator(
                        Modifier.size(20.dp),
                        strokeWidth = 2.dp,
                    )
                else Icon(tile.icon, null, Modifier.size(20.dp), tint = colors.textSecondary)
                androidx.compose.foundation.text.BasicText(
                    tile.label,
                    style =
                        look.type.smallMedium.copy(
                            color = colors.textPrimary,
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                        ),
                    maxLines = labelLines(tile.label),
                    autoSize =
                        androidx.compose.foundation.text.TextAutoSize.StepBased(
                            minFontSize = look.type.smallMedium.fontSize * 0.75f,
                            maxFontSize = look.type.smallMedium.fontSize,
                        ),
                )
            }
        }
    }
}

/** A link's host, shown under Open link. */
private fun linkHost(url: String): String =
    runCatching { java.net.URI(url).host?.removePrefix("www.") }.getOrNull() ?: url

/** Your six most used reactions, then More emoji: seven cells (§5). */
private const val QUICK_REACTIONS = 6
