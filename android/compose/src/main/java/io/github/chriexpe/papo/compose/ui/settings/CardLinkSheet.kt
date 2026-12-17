// The conversation preference and a local, non-navigable example above its sheet.
package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.layout.layout
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCardAddress
import com.papo.sdk.generated.FfiCardDetails
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiLinkCardView
import com.papo.sdk.generated.FfiLinkDisplay
import com.papo.sdk.generated.FfiMediaBox
import com.papo.sdk.generated.FfiMediaFit
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.media.CardPlacement
import io.github.chriexpe.papo.compose.ui.media.LinkCardLayout
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlin.math.roundToInt

internal val FfiLinkDisplay.labelId: Int
    get() =
        when (this) {
            FfiLinkDisplay.WHOLE -> R.string.card_link_whole
            FfiLinkDisplay.ONE_LINE -> R.string.card_link_one_line
            FfiLinkDisplay.IN_CARD -> R.string.card_link_in_card
        }

@Composable
internal fun CardLinkSheet(stopAt: Dp?, close: () -> Unit) {
    val prefs = LocalClientPreferences.current
    PapoSheet(onDismiss = close, title = ui(R.string.card_links), onDone = close, stopAt = stopAt) {
        SegmentedControl(
            FfiLinkDisplay.entries,
            prefs.cardLinks,
            label = { ui(it.labelId) },
            onSelect = { prefs.cardLinks = it },
        )
    }
}

@Composable
internal fun CardLinkSample(mode: FfiLinkDisplay) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val host = "photos.example"
    val path = "/field-notes/before-sunrise?collection=mountain-photography"
    val card =
        FfiLinkCardView(
            kind = FfiCardKind.GENERIC,
            details =
                FfiCardDetails(
                    authorName = null,
                    authorHandle = null,
                    avatar = null,
                    siteIcon = null,
                    publishedAt = null,
                    truncated = false,
                    quote = null,
                    mediaFromQuote = false,
                    community = null,
                    durationSeconds = null,
                    readingMinutes = null,
                ),
            pictures = emptyList(),
            rowPictureCount = 0uL,
            bodyLines = 2u,
            quoteLines = 3u,
            embedId = "sample",
            page = null,
            colour = null,
            provider = ui(R.string.card_link_sample_provider),
            author = null,
            title = ui(R.string.card_link_sample_title),
            description = ui(R.string.card_link_sample_description),
            fields = emptyList(),
            picture = null,
            video = null,
            track = null,
            footer = ui(R.string.card_link_sample_footer),
        )
    Column(
        Modifier.fillMaxWidth()
            .fitAboveSheet()
            .background(colors.surfaceContent, RoundedCornerShape(look.blockOuter))
            .padding(look.spaceLg),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (mode != FfiLinkDisplay.IN_CARD)
            Text(
                "https://$host$path",
                color = colors.link,
                style = look.type.body,
                maxLines = if (mode == FfiLinkDisplay.ONE_LINE) 1 else Int.MAX_VALUE,
                overflow = TextOverflow.Ellipsis,
            )
        LinkCardLayout(
            card,
            placement =
                CardPlacement(
                    tile = FfiMediaBox(135f, 240f, FfiMediaFit.FILL),
                    address =
                        if (mode == FfiLinkDisplay.IN_CARD) FfiCardAddress(host, path) else null,
                ) {
                    Image(
                        painterResource(R.drawable.card_link_portrait),
                        null,
                        Modifier.fillMaxSize(),
                    )
                },
        ) {}
    }
}

// In short windows keep the controls at full size. Shrink only the finished example, so the
// card still wraps at the conversation width and the whole address remains in view.
private fun Modifier.fitAboveSheet() = layout { measurable, constraints ->
    val sample = measurable.measure(constraints.copy(maxHeight = Constraints.Infinity))
    val room = (constraints.maxHeight - 180.dp.roundToPx()).coerceAtLeast(0)
    val scale = (room.toFloat() / sample.height.coerceAtLeast(1)).coerceAtMost(1f)
    layout(sample.width, (sample.height * scale).roundToInt()) {
        sample.placeWithLayer(0, 0) {
            transformOrigin = TransformOrigin(.5f, 0f)
            scaleX = scale
            scaleY = scale
        }
    }
}
