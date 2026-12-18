// A card's first layout depends only on its metadata and the available text column.
// The existing card kind still owns its title, attribution, fields and Quick Preview.
package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCardAddress
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiLinkCardView
import com.papo.sdk.generated.FfiMediaBox
import com.papo.sdk.generated.FfiMediaFit
import io.github.chriexpe.papo.compose.design.TYPE_BODY_SP
import io.github.chriexpe.papo.compose.ui.common.ReservedMedia
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** Shared portrait limits for pictures, players and the settings example. */
internal val portraitBounds = FfiMediaBox(180f, 320f, FfiMediaFit.FILL)

internal class CardPlacement(
    val tile: FfiMediaBox? = null,
    val address: FfiCardAddress? = null,
    val poster: @Composable BoxScope.() -> Unit = {},
)

@Composable
internal fun ColumnScope.CardColumns(
    card: FfiLinkCardView,
    placement: CardPlacement,
    available: Dp,
    content: @Composable ColumnScope.(width: Dp, lines: Int) -> Unit,
) {
    val tile = placement.tile
    val usual = card.bodyLines.toInt()
    if (tile == null) {
        content(available, usual)
        return
    }
    val look = PapoTheme.look
    val scale =
        (LocalDensity.current.fontScale * look.scale.textSp / TYPE_BODY_SP).coerceAtLeast(1f)
    val gap = 10.dp
    val minimum = 120.dp * scale
    val width = minOf(available, tile.widthPt.dp, (available - minimum - gap).coerceAtLeast(135.dp))
    val height = width * (tile.heightPt / tile.widthPt)
    val remaining = available - width - gap
    // Moving a live player between the two arrangements must not dispose its WebView.
    val movePoster = remember(card.embedId) { movableContentOf<@Composable () -> Unit> { it() } }
    val poster: @Composable () -> Unit = {
        Box(
            Modifier.size(width, height)
                .clip(RoundedCornerShape(look.radiusCard))
                .background(PapoTheme.colors.surfaceCode)
                .testTag("embed-${card.embedId}"),
            content = placement.poster,
        )
    }
    // Leave room for attribution, an optional headline, the time and Read more. Let complex
    // bodies use the full column below the tile so a quote or a field is never clipped.
    val headline =
        card.title != null &&
            (card.kind != FfiCardKind.POST ||
                (card.authorName == null && card.details.authorHandle == null))
    val headlineStyle =
        when (card.kind) {
            FfiCardKind.ARTICLE,
            FfiCardKind.COMMUNITY_POST -> look.type.title
            FfiCardKind.GENERIC -> MaterialTheme.typography.bodyMedium
            else -> look.type.bodyStrong
        }
    val longHeadline =
        headline &&
            remaining >= minimum &&
            measureCut(
                    card.title,
                    headlineStyle.copy(fontWeight = FontWeight.SemiBold),
                    2,
                    remaining,
                )
                ?.clipped == true
    val reserved =
        30.dp +
            (if (headline) 56.dp else 0.dp) +
            (if (card.footer != null || card.details.publishedAt != null) 24.dp else 0.dp) +
            (if (card.description != null) 32.dp else 0.dp)
    val lines = ((height / scale - reserved) / 24.dp).toInt().coerceAtMost(8)
    if (
        remaining < minimum ||
            longHeadline ||
            lines < 1 ||
            card.fields.isNotEmpty() ||
            card.details.quote != null
    ) {
        movePoster(poster)
        content(available, usual)
    } else {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(gap)) {
            movePoster(poster)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                content(remaining, lines)
            }
        }
    }
}

/** A portrait already has its final bounds from CardColumns. */
@Composable
internal fun CardPlayerFrame(
    embedId: String,
    portrait: Boolean,
    width: Int,
    height: Int,
    fallback: Float = 16f / 9f,
    content: @Composable BoxScope.() -> Unit,
) {
    if (portrait) Box(Modifier.fillMaxSize(), content = content)
    else
        ReservedMedia(
            width,
            height,
            fallback = fallback,
            tag = "embed-$embedId",
            fixedFallback = true,
            content = content,
        )
}
