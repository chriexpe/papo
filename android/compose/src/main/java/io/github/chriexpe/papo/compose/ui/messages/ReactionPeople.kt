// Who reacted to a message: the list (the emoji as chips, then the people, paged) and the sheet
// that holds it on its own. Reading the pages is the SDK's.

package io.github.chriexpe.papo.compose.ui.messages

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiHistoryOrder
import com.papo.sdk.generated.FfiMessagePresentation
import com.papo.sdk.generated.FfiOperationValue
import com.papo.sdk.generated.FfiReactionEmoji
import com.papo.sdk.generated.FfiReactorCursor
import com.papo.sdk.generated.FfiReactors
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ChipRow
import io.github.chriexpe.papo.compose.ui.common.LocalOpenProfile
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.userNameColor
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/**
 * Who reacted to a message, in a sheet of its own (a reaction chip's long press). The message sheet
 * shows the same list as one of its steps ([ReactionPeopleList]).
 */
@Composable
internal fun ReactionPeople(
    scope: AccountScope,
    channelId: String,
    message: MessageItem,
    initial: FfiReactionEmoji?,
    onDismiss: () -> Unit,
) {
    PapoSheet(onDismiss = onDismiss, title = ui(R.string.reactions)) {
        ReactionPeopleList(scope, channelId, message, initial, onDismiss)
    }
}

/**
 * Who reacted, one emoji at a time: the emoji as a scrolling chip row (papo-compose-design §5),
 * then the people. The SDK folds the pages it reads (oldest reaction first, you first) and says
 * when more are wanted; this only asks for the next page and shows the rows. Opening a person
 * closes the sheet ([onClose]).
 */
@Composable
internal fun ColumnScope.ReactionPeopleList(
    scope: AccountScope,
    channelId: String,
    message: MessageItem,
    initial: FfiReactionEmoji?,
    onClose: () -> Unit,
) {
    val source = message.message ?: return
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    val coroutines = rememberCoroutineScope()
    val openProfile = LocalOpenProfile.current
    val presentation by
        produceState<FfiMessagePresentation?>(null, source) {
            value = runCatching { scope.session.messagePresentation(source, null) }.getOrNull()
        }
    val chips = presentation?.reactions.orEmpty()
    var selected by remember(message.id) { mutableStateOf(initial) }
    val shown = selected ?: chips.firstOrNull()?.emoji
    val reactors =
        remember(presentation) {
            presentation?.let {
                runCatching { scope.session.openReactors(source, it.reactions) }.getOrNull()
            }
        }
    DisposableEffect(reactors) { onDispose { reactors?.release() } }
    var cursor by remember(reactors) { mutableStateOf<FfiReactorCursor?>(null) }
    var pages by remember(reactors) { mutableIntStateOf(0) }
    var loading by remember(reactors) { mutableStateOf(false) }
    var failed by remember(reactors) { mutableStateOf(false) }
    suspend fun load(into: FfiReactors) {
        loading = true
        failed = false
        try {
            val result =
                scope.session
                    .operations()
                    .reactionUsers(channelId, message.id, FfiHistoryOrder.ASCENDING, cursor)
            val page = (result.value as? FfiOperationValue.Reactors)?.value ?: error("no page")
            into.push(page)
            cursor = page.snapshot().next
            pages++
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            failed = true
        } finally {
            loading = false
        }
    }
    LaunchedEffect(reactors) { reactors?.let { load(it) } }
    val view = remember(reactors, pages, shown) { reactors?.snapshot(shown) }
    ChipRow(Modifier.testTag("reaction-people"), contentPadding = PaddingValues(0.dp)) {
        chips.forEach { chip ->
            chip(
                chip.emoji.key(),
                label = { chip.count.toString() },
                selected = shown == chip.emoji,
                onClick = { selected = chip.emoji },
                leading = { ReactionEmojiGlyph(chip.emoji, 22) },
            )
        }
    }
    val chip = chips.firstOrNull { it.emoji == shown }
    if (chip != null && chip.canToggle)
        TextButton(
            onClick = {
                scope.work.launch {
                    scope.setReaction(channelId, message.id, chip.emoji, !chip.mine)
                }
            }
        ) {
            Text(
                if (chip.mine) ui(R.string.remove_my_reaction) else ui(R.string.add_my_reaction),
                color = colors.link,
            )
        }
    LazyColumn(Modifier.weight(1f, fill = false)) {
        items(view?.rows.orEmpty(), key = { it.userId }) { person ->
            val name = scope.memberName(person.userId) ?: ui(R.string.someone)
            Row(
                Modifier.fillMaxWidth()
                    .heightIn(min = 52.dp)
                    .clip(RoundedCornerShape(look.radiusPill))
                    .clickable {
                        onClose()
                        openProfile(person.userId)
                    }
                    .padding(horizontal = look.spaceXs, vertical = look.spaceSm),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
            ) {
                UserAvatar(person.userId, name, Modifier.size(36.dp))
                Text(name, style = look.type.bodyMedium, color = userNameColor(person.userId))
                if (person.you)
                    Text(ui(R.string.you), style = look.type.caption, color = colors.textMuted)
            }
        }
    }
    when {
        loading ->
            CircularProgressIndicator(Modifier.padding(16.dp).size(24.dp), strokeWidth = 2.dp)
        failed ->
            TextButton(onClick = { reactors?.let { coroutines.launch { load(it) } } }) {
                Text(ui(R.string.retry_loading_reactions), color = colors.link)
            }
        view != null && !view.exhausted && cursor != null ->
            TextButton(onClick = { reactors?.let { coroutines.launch { load(it) } } }) {
                Text(ui(R.string.load_more_people), color = colors.link)
            }
    }
}

internal fun FfiReactionEmoji.key(): String =
    when (this) {
        is FfiReactionEmoji.Custom -> "custom/$emojiId"
        is FfiReactionEmoji.Unicode -> "unicode/$glyph"
    }
