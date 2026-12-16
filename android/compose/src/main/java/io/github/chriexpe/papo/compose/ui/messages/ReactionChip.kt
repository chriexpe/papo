// A reaction's chip, as the timeline draws it under a message: the emoji and its count, on the
// accent's soft tint when it is yours. Owns the look only; pressing it, holding it and what
// TalkBack says are the caller's (the timeline's reactions, the Appearance preview's sample).

package io.github.chriexpe.papo.compose.ui.messages

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** The chip's corners, which the caller's press area clips to as well. */
internal val ReactionChipShape = RoundedCornerShape(16.dp)

/** [reaction]'s chip; [customName] is a server emoji's name, for its glyph's fallback text. */
@Composable
internal fun ReactionChip(
    reaction: MessageReaction,
    customName: String,
    modifier: Modifier = Modifier,
) {
    val colors = MaterialTheme.colorScheme
    Surface(
        shape = ReactionChipShape,
        color =
            if (reaction.mine) colors.primaryContainer
            else if (colors.surface.luminance() < .5f) Color(0xFF2E2E32) else Color(0xFFECECEF),
        modifier = modifier,
    ) {
        Row(
            Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            val custom = reaction.emojiId
            if (custom != null) CustomEmojiGlyph(custom, ":$customName:", 22)
            else Text(reaction.unicode.orEmpty(), fontSize = 22.sp, maxLines = 1)
            Text(" ${reaction.count}")
        }
    }
}
