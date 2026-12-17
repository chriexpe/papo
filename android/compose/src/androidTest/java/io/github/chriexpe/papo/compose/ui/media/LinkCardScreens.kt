// The screens `LinkCardRenders` draws: each fixture card as the timeline draws it, inset as a
// message's content column on the message list, and Quick Preview over them.
package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiCardState
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.ui.common.ReservedMedia
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

internal enum class RenderScreen {
    Posts,
    Code,
    Players,
    Preview,
    QuotedPictures,
    PreviewQuotedPictures,
    PreviewIssue,
}

/**
 * The SDK's rule, as `LinkCard::can_preview` states it. The FFI has no way to make an `FfiLinkCard`
 * from a fixture, so the renders restate it here; the app calls the SDK's.
 */
private fun FfiLinkCardView.canPreview(body: Boolean, quote: Boolean) =
    (body && description != null) ||
        (quote && details.quote?.text != null) ||
        (video == null && pictures.size.toULong() > rowPictureCount)

/** One card as the timeline draws it, its media standing in as reserved boxes. */
@Composable
internal fun FixtureCard(card: FfiLinkCardView) {
    val preview = CardPreview(rule = card::canPreview, open = {})
    val lead: @Composable (Color) -> Unit = { FixtureLead(card) }
    // A fixture cannot hold a provider's player, so the track fixture stands for a card with one.
    val shape = if (card.kind == FfiCardKind.TRACK) FfiCardKind.TRACK else card.shape()
    if (shape == FfiCardKind.GENERIC || shape == FfiCardKind.ARTICLE)
        LinkCardLayout(card, {}, preview, media = lead)
    else
        KindCard(
            card,
            shape,
            CardHost({ null }, preview, {}, lead, TrackPlay(playing = false, play = {}) {}),
        )
}

/** A card's picture or poster as it looks while it loads. */
@Composable
private fun FixtureLead(card: FfiLinkCardView) {
    val picture = card.picture ?: return
    val (width, height) = picture.size.pixels()
    ReservedMedia(
        width,
        height,
        fallback = 1.91f,
        fixedFallback = true,
        background = PapoTheme.colors.surfaceHover,
    ) {
        if (card.video != null) {
            PosterPlayDisc(card.title.orEmpty()) {}
            lengthLabel(card.details.durationSeconds)?.let {
                Badge(it, Modifier.align(Alignment.BottomEnd).padding(8.dp))
            }
        }
    }
}

/** One screen of cards on the message list, inset as a message's content column. */
@Composable
internal fun Render(screen: RenderScreen) {
    CompositionLocalProvider(LocalMediaViewer provides {}) { RenderCards(screen) }
}

@Composable
private fun RenderCards(screen: RenderScreen) {
    val cards =
        when (screen) {
            RenderScreen.Posts,
            RenderScreen.Preview ->
                listOf(post(LONG_TEXT, pictures = 3, quote = true), community, generic)
            RenderScreen.Code ->
                listOf(
                    repository,
                    issue(
                        FfiCardState.MERGED,
                        482u,
                        "Fix the reconnect loop after resume",
                        "The loop came back whenever the socket resumed before the session.",
                    ),
                    issue(FfiCardState.OPEN, 490u, "Rows jump when a card arrives late"),
                    issue(FfiCardState.CLOSED, 471u, "Crash on an empty embed"),
                    issue(FfiCardState.DRAFT, 495u, "Measure rows once"),
                )
            RenderScreen.Players -> listOf(video, track, article, genericLong)
            RenderScreen.QuotedPictures,
            RenderScreen.PreviewQuotedPictures -> listOf(quotedPictures, repository)
            RenderScreen.PreviewIssue ->
                listOf(
                    issue(
                        FfiCardState.MERGED,
                        482u,
                        "Fix the reconnect loop after resume",
                        "The loop came back whenever the socket resumed before the session.",
                    )
                )
        }
    Box(Modifier.fillMaxSize().background(PapoTheme.colors.surfaceSidebar)) {
        Column(
            Modifier.verticalScroll(rememberScrollState())
                .padding(start = 56.dp, end = 16.dp, top = 48.dp, bottom = 48.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            cards.forEach { FixtureCard(it) }
        }
    }
    if (
        screen == RenderScreen.Preview ||
            screen == RenderScreen.PreviewQuotedPictures ||
            screen == RenderScreen.PreviewIssue
    ) {
        val shown = cards.first()
        QuickPreview(
            shown,
            copyText = shown.description,
            media = { null },
            lead = { FixtureLead(shown) },
            onDismiss = {},
        )
    }
}
