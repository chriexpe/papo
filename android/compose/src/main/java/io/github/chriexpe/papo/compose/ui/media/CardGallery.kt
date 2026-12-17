package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ReservedMedia

/** Each cell passes its own relay identity to the existing viewer. */
@Composable
internal fun CardGallery(
    scope: AccountScope,
    card: FfiLinkCardView,
    reader: Boolean,
    onPlayer: (String?) -> Unit,
    onActions: () -> Unit,
) {
    val total = card.pictures.size
    val visible = if (reader) total else card.rowPictureCount.toInt()
    val gap = Arrangement.spacedBy(2.dp)
    @Composable
    fun Cell(index: Int, modifier: Modifier) {
        val item = card.pictures[index]
        Box(modifier) {
            CardVisual(
                scope,
                listOfNotNull(item.altText, ui(R.string.card_picture, index + 1, total))
                    .joinToString(". "),
                item.picture,
                onPlayer,
                onActions,
            )
            if (index == visible - 1 && visible < total) {
                val single = visible == 1
                Text(
                    if (single) "1 / " + total else "+" + (total - visible),
                    modifier =
                        Modifier.align(if (single) Alignment.TopEnd else Alignment.Center)
                            .padding(6.dp)
                            .background(Color.Black.copy(alpha = .65f), RoundedCornerShape(12.dp))
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                    color = Color.White,
                    style = MaterialTheme.typography.labelLarge,
                )
            }
        }
    }
    (0 until visible step 4).forEach { first ->
        val count = minOf(4, visible - first)
        val (width, height) = if (count == 1) card.pictures[first].picture.size.pixels() else 4 to 3
        ReservedMedia(
            width,
            height,
            fallback = 4f / 3f,
            fixedFallback = true,
            tag = "gallery-" + card.embedId + "-" + first,
        ) {
            Row(
                Modifier.fillMaxSize().clip(RoundedCornerShape(12.dp)),
                horizontalArrangement = gap,
            ) {
                if (count <= 2)
                    repeat(count) { Cell(first + it, Modifier.weight(1f).fillMaxHeight()) }
                else if (count == 3) {
                    Cell(first, Modifier.weight(1f).fillMaxHeight())
                    Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = gap) {
                        repeat(2) { Cell(first + 1 + it, Modifier.weight(1f).fillMaxWidth()) }
                    }
                } else
                    repeat(2) { column ->
                        Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = gap) {
                            repeat(2) {
                                Cell(first + column + 2 * it, Modifier.weight(1f).fillMaxWidth())
                            }
                        }
                    }
            }
        }
    }
}
