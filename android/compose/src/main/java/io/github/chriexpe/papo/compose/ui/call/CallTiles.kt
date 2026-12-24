package io.github.chriexpe.papo.compose.ui.call

import android.graphics.SurfaceTexture
import android.view.TextureView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.papo.sdk.generated.FfiCameraFacing
import com.papo.sdk.generated.FfiVideoKind
import com.papo.sdk.generated.callTileAspect
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallControlTarget
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.call.CallStatus
import io.github.chriexpe.papo.compose.call.CallVideo
import io.github.chriexpe.papo.compose.call.CallVideos
import io.github.chriexpe.papo.compose.call.VideoAttachment
import io.github.chriexpe.papo.compose.composer.attach
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.MicOff
import io.github.chriexpe.papo.compose.ui.icons.PushPin
import io.github.chriexpe.papo.compose.ui.icons.ScreenShare
import io.github.chriexpe.papo.compose.ui.icons.filled.PushPin
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/**
 * A tile's dark letterbox and its name chip's glass (docs/design.md §17.2: dark in every theme).
 */
private val LETTERBOX = Color.Black
private val CHIP = Color.Black.copy(alpha = 0.55f)
/** Over a paused picture's last frame: it dims as the desktop's does. */
private val PAUSED_VEIL = Color.Black.copy(alpha = 0.55f)

/**
 * [video] of [call] drawn natively on a texture while this is composed, letterboxed on black and
 * never cropped (a share is read, not looked at). The SDK receives it only while it shows. While
 * the server pauses it for your connection, its last frame dims and says so.
 */
@Composable
internal fun CallPicture(call: CallImage, video: CallVideo, modifier: Modifier = Modifier) {
    // Your own camera is its local preview, never asked of the server; the front camera's is
    // mirrored for you as a mirror would show it (docs/design.md §17.2), the back one's is not.
    val local =
        video.kind == FfiVideoKind.CAMERA && call.people.any { it.you && it.userId == video.userId }
    val mirrored = local && call.cameraFacing == FfiCameraFacing.FRONT
    // While the call's window shows a picture, the app's own stay dark under it.
    val hidden = LocalCallPicturesHidden.current
    BoxWithConstraints(modifier.background(LETTERBOX), contentAlignment = Alignment.Center) {
        val videos = appCalls()?.videos ?: return@BoxWithConstraints
        if (hidden) return@BoxWithConstraints
        // The tile takes this shape too (callTileAspect), so the picture fills it; a picture past
        // 9 : 16 or 21 : 9 is fitted inside it, with bars.
        val shape = videos.shapeOf(video)
        val aspect = shape ?: callTileAspect(null)
        val wide = maxHeight.value > 0f && maxWidth / maxHeight > aspect
        val owner = remember { Any() }
        DisposableEffect(videos, call.target, video, local) {
            if (!local) videos.want(owner, call.target, setOf(video))
            onDispose { videos.unwant(owner) }
        }
        key(call.target, video, local) {
            AndroidView(
                factory = { context ->
                    TextureView(context).apply {
                        surfaceTextureListener = PictureSurface(videos, call.target, video, local)
                    }
                },
                modifier =
                    Modifier.aspectRatio(aspect, matchHeightConstraintsFirst = wide)
                        .then(if (mirrored) Modifier.graphicsLayer { scaleX = -1f } else Modifier),
            )
        }
        pausedWords(call, video)?.let { PausedNotice(ui(it)) }
    }
}

/** What [video] says while it is paused: that, or that the whole call is reconnecting. */
internal fun pausedWords(call: CallImage, video: CallVideo?): Int? =
    when {
        video !in call.paused -> null
        call.status == CallStatus.Reconnecting -> R.string.call_reconnecting
        else -> R.string.call_share_paused
    }

/** [words] over the whole of a paused picture. */
@Composable
private fun PausedNotice(words: String) {
    Box(Modifier.fillMaxSize().background(PAUSED_VEIL), contentAlignment = Alignment.Center) {
        Text(
            words,
            Modifier.padding(horizontal = 12.dp),
            style = PapoTheme.look.type.smallMedium,
            color = Color.White,
            textAlign = TextAlign.Center,
        )
    }
}

/** Binds the picture when its texture comes, gives it back when the texture goes. */
private class PictureSurface(
    private val videos: CallVideos,
    private val target: CallControlTarget,
    private val video: CallVideo,
    private val local: Boolean,
) : TextureView.SurfaceTextureListener {
    private var attachment: VideoAttachment? = null

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) {
        attachment = videos.attach(target, video, texture, local)
    }

    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) =
        Unit

    // False: the texture is released once the native window is given back (VideoAttachment).
    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        attachment?.let(videos::detach)
        attachment = null
        return false
    }

    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) = Unit
}

/**
 * One person's tile (docs/design.md §17.2): their picture when [video] is given, else their avatar
 * on the tile surface; the name chip at the bottom left, the talking ring inside the edge (never on
 * a share), and a mic-off badge when no chip says it.
 */
@Composable
internal fun CallTile(
    call: CallImage,
    person: CallPerson,
    video: CallVideo?,
    onTap: () -> Unit,
    onHold: () -> Unit,
    modifier: Modifier = Modifier,
    corner: (@Composable () -> Unit)? = null,
    chrome: Boolean = true,
) {
    val colors = PapoTheme.colors
    val shape = RoundedCornerShape(PapoTheme.look.radiusCard)
    val share = video?.kind == FfiVideoKind.SCREEN
    val yours = isYourShare(call, video)
    val name = if (person.you) ui(R.string.call_you) else person.name
    val spoken = if (share) ui(R.string.call_screen_of, name) else spokenPerson(person)
    val paused = pausedWords(call, video)?.let { ui(it) }
    BoxWithConstraints(
        modifier
            .clip(shape)
            .background(colors.surfaceTile)
            .combinedClickable(
                onClickLabel = ui(R.string.call_spotlight),
                onLongClickLabel = ui(R.string.call_person_options),
                onLongClick = onHold,
                onClick = onTap,
            )
            .semantics {
                contentDescription = spoken
                // The tile's description hides the words on its picture.
                paused?.let { stateDescription = it }
            }
    ) {
        if (yours) YourShareCard(call, Modifier.fillMaxSize())
        else if (video != null) CallPicture(call, video, Modifier.fillMaxSize())
        else
            CallAvatar(
                person.copy(talking = false),
                (maxHeight * 0.38f).coerceAtMost(96.dp),
                Modifier.align(Alignment.Center),
            )
        if (person.talking && !share)
            Box(Modifier.fillMaxSize().border(CALL_RING, colors.callSpeaking, shape))
        // Full screen fades the name with its controls; the talking ring stays. Your share's
        // card says whose it is.
        if (chrome && !yours)
            NameChip(
                if (share) ui(R.string.call_screen_of, name) else name,
                micOff = person.micOff && !share,
                share = share,
                Modifier.align(Alignment.BottomStart).padding(8.dp),
            )
        if (corner != null) Row(Modifier.align(Alignment.TopEnd)) { corner() }
    }
}

/** A picture's pin (papo-compose-design §7.6): whether it is pinned, and what a tap on it does. */
internal class TilePin(val pinned: Boolean, val onToggle: () -> Unit)

/** The pin on the spotlit picture: the accent while it holds the spotlight (§7.6). */
@Composable
internal fun PinButton(pin: TilePin) {
    TileButton(
        if (pin.pinned) Icons.Filled.PushPin else Icons.Outlined.PushPin,
        ui(if (pin.pinned) R.string.call_unpin else R.string.call_pin),
        on = pin.pinned,
        onClick = pin.onToggle,
    )
}

/** A button in a tile's corner: on dark glass, the accent while [on]. A 44 target. */
@Composable
internal fun TileButton(icon: ImageVector, label: String, on: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.size(44.dp)
            .clickable(role = androidx.compose.ui.semantics.Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier.size(28.dp)
                .clip(RoundedCornerShape(8.dp))
                .background(if (on) PapoTheme.colors.accent else CHIP),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                icon,
                null,
                Modifier.size(16.dp),
                tint = if (on) PapoTheme.colors.accentOn else Color.White,
            )
        }
    }
}

/** A tile's name, on dark glass: the marks lead it (docs/design.md §17.2). */
@Composable
private fun NameChip(name: String, micOff: Boolean, share: Boolean, modifier: Modifier) {
    Row(
        modifier
            .height(24.dp)
            .widthIn(max = 220.dp)
            .clip(RoundedCornerShape(8.dp))
            .background(CHIP)
            .padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (micOff)
            Icon(Icons.Outlined.MicOff, null, Modifier.size(14.dp), tint = PapoTheme.colors.danger)
        if (share) Icon(Icons.Outlined.ScreenShare, null, Modifier.size(14.dp), tint = Color.White)
        Text(
            name,
            style = PapoTheme.look.type.smallMedium,
            color = Color.White,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
