// The Appearance page's pinned preview (papo-compose-design §8.2): a short conversation drawn with
// this device's text size, spacing, grouping, avatars and times, by the same rules as the timeline,
// so a change in a sheet shows as it happens. Two things in it answer the rows without a message
// rule of their own, as the desktop's preview does: Ana mentions Bia and carries a reaction of
// yours, the two things the accent colours in a conversation; and the channel's title pill floats
// over Bia's earlier message, so Glass panels shows on it.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.Typography
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.traversalIndex
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.HazeState
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.LocalLook
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.Avatar
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.messages.CompactMessageTime
import io.github.chriexpe.papo.compose.ui.messages.MessageReaction
import io.github.chriexpe.papo.compose.ui.messages.ReactionChip
import io.github.chriexpe.papo.compose.ui.theme.MessageAppearance
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
import io.github.chriexpe.papo.compose.ui.theme.messageTypography

/** One sample message: its [key] (for test tags), who wrote it, its text, and its reaction. */
private class SampleMessage(
    val key: String,
    val author: String,
    val body: AnnotatedString,
    val reaction: MessageReaction? = null,
)

private const val ANA = "Ana"

/** The earlier author, whom Ana mentions. */
private const val BIA = "Bia"

private const val SAMPLE_TIME = "14:02"

/** A reaction you added: drawn on the accent's soft tint, as in the timeline. */
private val YOUR_REACTION = MessageReaction(emojiId = null, unicode = "👍", count = 2, mine = true)

/** The title pill's height, and its inset from the preview's edges. */
private val PILL_HEIGHT = 40.dp
private val PILL_INSET = 8.dp

/** The preview's padding at the sides and the bottom; the top belongs to the pill. */
private val FRAME_PADDING = 16.dp

/**
 * The sample conversation under the channel's title pill, without a composer. Uses the same text
 * sizing, spacing and continuation-author rules as ConversationMessage.
 */
@Composable
internal fun AccountMessagePreview(
    appearance: MessageAppearance,
    showAvatars: Boolean,
    showTimestamps: Boolean,
    modifier: Modifier = Modifier,
) {
    val family = LocalLook.current.type.family
    val typography =
        remember(appearance.textScale, family) { messageTypography(appearance.textScale, family) }
    val earlier =
        SampleMessage("earlier", BIA, AnnotatedString(ui(R.string.appearance_preview_earlier)))
    val latest =
        listOf(
            SampleMessage("first", ANA, AnnotatedString(ui(R.string.a_little_more_like_you))),
            SampleMessage("second", ANA, AnnotatedString(ui(R.string.appearance_preview_second))),
            SampleMessage(
                "mention",
                ANA,
                mentionLine(MaterialTheme.colorScheme.primary),
                reaction = YOUR_REACTION,
            ),
        )
    // The pill samples this preview's own messages, not the page behind it.
    val haze = remember { HazeState() }
    Box(modifier.fillMaxWidth()) {
        Column(
            Modifier.fillMaxWidth()
                .glassBackdrop(haze)
                .padding(start = FRAME_PADDING, end = FRAME_PADDING, bottom = FRAME_PADDING),
            // A run starts after the author gap, as a new author's row does in the timeline.
            verticalArrangement = Arrangement.spacedBy(appearance.authorGap),
        ) {
            val sample = SampleRows(appearance, typography, showAvatars, showTimestamps)
            // Bia's message has scrolled up under the pill: it ends where the pill does.
            // Hidden from TalkBack too: it is there for the glass, not to be read.
            Box(
                Modifier.scrolledUnder(PILL_INSET + PILL_HEIGHT, shownFrom = PILL_INSET)
                    .clearAndSetSemantics {}
            ) {
                sample.Run(listOf(earlier))
            }
            runs(latest, appearance.grouped).forEach { run -> sample.Run(run) }
        }
        CompositionLocalProvider(LocalHaze provides haze) {
            ChannelPill(
                // Drawn last, over the messages, but read first, as the conversation's header is.
                Modifier.semantics { traversalIndex = -1f }
                    .align(Alignment.TopCenter)
                    .fillMaxWidth()
                    .padding(PILL_INSET)
                    .height(PILL_HEIGHT)
            )
        }
    }
}

/** The channel's title pill, as the conversation's header shows it, at the Glass setting. */
@Composable
private fun ChannelPill(modifier: Modifier) {
    val look = PapoTheme.look
    GlassPill(modifier, shape = RoundedCornerShape(look.pillCorner(PILL_HEIGHT))) {
        Box(
            Modifier.fillMaxSize().padding(horizontal = look.spaceLg),
            contentAlignment = Alignment.CenterStart,
        ) {
            Text("# design-ui", style = look.type.bodyStrong, color = PapoTheme.colors.textPrimary)
        }
    }
}

/**
 * Takes [height] of its column whatever its content's, and draws the content's bottom there, as a
 * list scrolled under the pill would. Only what lies below [shownFrom] is drawn: in a frame this
 * small, a sliver of a name above the pill reads as a fault, not as scrolling.
 */
private fun Modifier.scrolledUnder(height: Dp, shownFrom: Dp): Modifier =
// The clip comes first, so it is in the slot's coordinates, not the taller content's.
drawWithContent {
    clipRect(top = shownFrom.toPx()) { this@drawWithContent.drawContent() }
}
    .layout { measurable, constraints ->
        val content =
            measurable.measure(constraints.copy(minHeight = 0, maxHeight = Constraints.Infinity))
        val taken = height.roundToPx()
        layout(content.width, taken) { content.place(0, taken - content.height) }
    }

/** The mention line, its `@Bia` drawn as `MessageText` draws a mention: bold, in the accent. */
private fun mentionLine(accent: Color): AnnotatedString {
    val handle = "@$BIA"
    val text = ui(R.string.appearance_preview_mention, handle)
    val start = text.indexOf(handle)
    return buildAnnotatedString {
        append(text)
        if (start >= 0)
            addStyle(
                SpanStyle(color = accent, fontWeight = FontWeight.Bold),
                start,
                start + handle.length,
            )
    }
}

/**
 * The messages as the timeline lays them out: with [grouped], consecutive messages by one author
 * make one run under one name; without it, every message is its own run.
 */
private fun runs(messages: List<SampleMessage>, grouped: Boolean): List<List<SampleMessage>> {
    if (!grouped) return messages.map { listOf(it) }
    val runs = mutableListOf<MutableList<SampleMessage>>()
    for (message in messages) {
        val current = runs.lastOrNull()
        if (current != null && current.last().author == message.author) current.add(message)
        else runs.add(mutableListOf(message))
    }
    return runs
}

/** How one run of messages is drawn at the device's message appearance. */
private class SampleRows(
    val appearance: MessageAppearance,
    val typography: Typography,
    val showAvatars: Boolean,
    val showTimestamps: Boolean,
) {
    @Composable
    fun Run(messages: List<SampleMessage>) {
        if (appearance.extraCompact) ExtraCompactRun(messages) else StandardRun(messages)
    }

    /** Extra compact: a line each, the author (and time) on a run's first line only. */
    @Composable
    private fun ExtraCompactRun(messages: List<SampleMessage>) {
        Column(verticalArrangement = Arrangement.spacedBy(appearance.continuationGap)) {
            messages.forEachIndexed { index, message ->
                val first = index == 0
                Row(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    if (showTimestamps)
                        CompactMessageTime(SAMPLE_TIME, first, false, "appearance-${message.key}")
                    Column {
                        if (appearance.inlineAuthor)
                            Row {
                                if (first) Author("${message.author}  ")
                                Body(message.body)
                            }
                        else
                            Column(
                                verticalArrangement = Arrangement.spacedBy(appearance.headingGap)
                            ) {
                                if (first) Author(message.author)
                                Body(message.body)
                            }
                        message.reaction?.let { Reaction(it) }
                    }
                }
            }
        }
    }

    /** The other densities: the avatar and the name with its time, then the run's lines. */
    @Composable
    private fun StandardRun(messages: List<SampleMessage>) {
        val author = messages.first().author
        Row(
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.Top,
        ) {
            if (showAvatars) Avatar(author)
            Column(verticalArrangement = Arrangement.spacedBy(appearance.headingGap)) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Author(author)
                    if (showTimestamps)
                        Text(
                            SAMPLE_TIME,
                            style = typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                }
                Column(verticalArrangement = Arrangement.spacedBy(appearance.continuationGap)) {
                    messages.forEach { message ->
                        Body(message.body)
                        message.reaction?.let { Reaction(it) }
                    }
                }
            }
        }
    }

    /** A reaction under its message, spaced as the timeline spaces it. */
    @Composable
    private fun Reaction(reaction: MessageReaction) {
        ReactionChip(reaction, customName = "", Modifier.padding(vertical = 4.dp))
    }

    @Composable
    private fun Author(name: String) {
        Text(name, style = typography.bodyLarge, fontWeight = FontWeight.SemiBold)
    }

    @Composable
    private fun Body(text: AnnotatedString) {
        Text(text, style = typography.bodyLarge, lineHeight = appearance.lineHeight)
    }
}
