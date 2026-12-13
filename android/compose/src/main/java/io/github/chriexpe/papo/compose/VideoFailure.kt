// A video that failed to play, and what its panel offers: Retry when asking again can help, nothing
// when it cannot, and for a link card's relayed clip the site's refusal with Open in browser
// (docs/design.md §15.3, as the desktop's player shows it). Playing is `MessageMedia`'s.

package io.github.chriexpe.papo.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiMediaException
import com.papo.sdk.generated.FfiRequestFailure

/** What a failed video can still do: be asked for again, or nothing, because it is gone. */
internal enum class VideoFailure {
    /** The network, the session or the player failed; asking again may work. */
    Retry,

    /** The server refuses the video or no longer has it, or it is past the stream limit. */
    Gone,
}

/**
 * Where a link card's relayed clip comes from, for its refusal: the site's name (none when the card
 * has none) and the page to open instead.
 */
internal data class VideoSource(val provider: String?, val page: String?)

/** The HTTP statuses that mean the server refuses a video for good or no longer has it. */
private val GONE_STATUSES = setOf<UShort>(403u, 404u, 410u)

/**
 * Whether asking again cannot help, as the SDK's `MediaError::is_permanent` decides: the stream is
 * past its size limit, or the server answered 403, 404 or 410. The SDK's error is somewhere in the
 * failure's chain of causes (the player's error wraps the data source's, which wraps the SDK's).
 */
internal fun Throwable.videoFailure(): VideoFailure {
    val media = generateSequence(this) { it.cause }.filterIsInstance<FfiMediaException>()
    return if (media.any { it.isPermanent() }) VideoFailure.Gone else VideoFailure.Retry
}

private fun FfiMediaException.isPermanent(): Boolean =
    when (this) {
        is FfiMediaException.TooLarge -> true
        is FfiMediaException.Request ->
            when (val failure = reason) {
                is FfiRequestFailure.Http -> failure.status in GONE_STATUSES
                is FfiRequestFailure.Problem -> failure.status in GONE_STATUSES
                else -> false
            }
        else -> false
    }

/**
 * The panel over a video that failed: what happened, then Retry ([onRetry]) when it may still play.
 * A gone clip from a link card ([source]) says the site refuses it and offers its page.
 */
@Composable
internal fun VideoFailurePanel(
    failure: VideoFailure,
    source: VideoSource?,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val uriHandler = LocalUriHandler.current
    val message =
        when {
            failure == VideoFailure.Retry -> ui(R.string.playback_failed_tap_to_retry)
            source == null -> ui(R.string.couldn_t_play_this_video)
            source.provider.isNullOrBlank() -> ui(R.string.this_video_can_t_play_here)
            else -> ui(R.string.provider_doesn_t_allow_this_video_here, source.provider)
        }
    Column(
        modifier
            .padding(look.spaceMd)
            .clip(RoundedCornerShape(look.blockOuter))
            .background(colors.surfacePill)
            .padding(look.spaceMd)
            .testTag(if (failure == VideoFailure.Gone) "video-gone" else "video-failed"),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(look.spaceXs),
    ) {
        Text(
            message,
            style = look.type.small,
            color = colors.textSecondary,
            textAlign = TextAlign.Center,
        )
        val page = source?.page
        when {
            failure == VideoFailure.Retry ->
                TextButton(onClick = onRetry, modifier = Modifier.heightIn(min = 44.dp)) {
                    Text(ui(R.string.retry), color = colors.link)
                }
            page != null ->
                TextButton(
                    onClick = { runCatching { uriHandler.openUri(page) } },
                    modifier = Modifier.heightIn(min = 44.dp),
                ) {
                    Text(ui(R.string.open_in_browser), color = colors.link)
                }
        }
    }
}
