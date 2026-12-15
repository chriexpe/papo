package io.github.chriexpe.papo.compose.ui.messages

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.ui.geometry.Rect
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.ui.media.LocalMediaRowId
import io.github.chriexpe.papo.compose.ui.media.LocalMediaViewport
import io.github.chriexpe.papo.compose.ui.media.LocalTimelineMediaVisible
import io.github.chriexpe.papo.compose.ui.media.MessageMedia

internal sealed interface TimelineInteraction {
    data class Reply(val id: String) : TimelineInteraction

    data class Mention(val userId: String) : TimelineInteraction

    data class Jump(val id: String) : TimelineInteraction

    data class Select(val id: String, val embed: String? = null) : TimelineInteraction

    data class React(val id: String, val reaction: MessageReaction) : TimelineInteraction

    data class People(val id: String, val reaction: MessageReaction) : TimelineInteraction

    data class Player(val id: String?) : TimelineInteraction
}

/** Stable callbacks, with live routing/drafts looked up only when an action is performed. */
@Stable
internal class TimelineInteractions(private val current: State<(TimelineInteraction) -> Unit>) {
    fun send(action: TimelineInteraction) = current.value(action)
}

/** Reading/navigation changes never enter the message-content composition boundary. */
@Composable
internal fun TimelineMessage(
    message: MessageItem,
    grouped: Boolean,
    afterMedia: Boolean = false,
    canReply: Boolean,
    highlighted: Boolean,
    lit: Boolean = false,
    joinPrevious: Boolean = false,
    joinNext: Boolean = false,
    viewport: Rect,
    mediaVisible: Boolean,
    activePlayer: String?,
    interactions: TimelineInteractions,
    showCompactTime: Boolean = true,
) {
    CompositionLocalProvider(
        LocalMediaViewport provides viewport,
        LocalTimelineMediaVisible provides mediaVisible,
        LocalMediaRowId provides message.id,
    ) {
        MessageRow(
            message,
            grouped = grouped,
            afterMedia = afterMedia,
            canReply = canReply,
            onReply = { interactions.send(TimelineInteraction.Reply(message.id)) },
            highlight = highlighted,
            lit = lit,
            joinPrevious = joinPrevious,
            joinNext = joinNext,
            onMention = { interactions.send(TimelineInteraction.Mention(it)) },
            onJump = { interactions.send(TimelineInteraction.Jump(it)) },
            onActions = { interactions.send(TimelineInteraction.Select(message.id)) },
            onReaction = { interactions.send(TimelineInteraction.React(message.id, it)) },
            onReactionPeople = { interactions.send(TimelineInteraction.People(message.id, it)) },
            media = {
                MessageMedia(
                    message,
                    activePlayer,
                    onPlayer = { interactions.send(TimelineInteraction.Player(it)) },
                    onActions = { interactions.send(TimelineInteraction.Select(message.id)) },
                    onCardActions = {
                        interactions.send(TimelineInteraction.Select(message.id, embed = it))
                    },
                )
            },
            showCompactTime = showCompactTime,
        )
    }
}
