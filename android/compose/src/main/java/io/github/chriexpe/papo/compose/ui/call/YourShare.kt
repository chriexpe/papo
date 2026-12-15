package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiScreenTransmission
import com.papo.sdk.generated.FfiVideoKind
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallVideo
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.icons.ScreenShare
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/** Whether [video] is your own screen share in [call]. */
internal fun isYourShare(call: CallImage, video: CallVideo?): Boolean =
    video?.kind == FfiVideoKind.SCREEN && call.people.any { it.you && it.userId == video.userId }

/**
 * Your share on its tile (docs/design.md §17.2 "Your share"): never your live screen, which would
 * mirror itself, but a card saying how it is sent (starting, sent, or paused for the connection),
 * the share mark in the accent, and Stop sharing.
 */
@Composable
internal fun YourShareCard(call: CallImage, modifier: Modifier = Modifier) {
    val colors = PapoTheme.colors
    val type = PapoTheme.look.type
    val devices = LocalCallDevices.current
    Box(modifier, contentAlignment = Alignment.Center) {
        Column(
            Modifier.padding(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(Icons.Outlined.ScreenShare, null, Modifier.size(20.dp), tint = colors.accent)
            Text(
                ui(said(call.share)),
                style = type.small,
                color = colors.textPrimary,
                textAlign = TextAlign.Center,
            )
            Text(
                ui(R.string.call_stop_share),
                Modifier.clip(PapoTheme.look.pillShape)
                    .background(colors.surfacePill)
                    .clickable { devices?.share(call) }
                    .heightIn(min = 32.dp)
                    .padding(horizontal = 12.dp, vertical = 6.dp),
                style = type.smallMedium,
                color = colors.textPrimary,
            )
        }
    }
}

/** What the card says of your share, sent as [share]. */
private fun said(share: FfiScreenTransmission?): Int =
    when (share) {
        FfiScreenTransmission.SENDING -> R.string.call_sharing
        FfiScreenTransmission.SUSPENDED_FOR_BANDWIDTH -> R.string.call_share_paused
        else -> R.string.call_share_starting
    }
