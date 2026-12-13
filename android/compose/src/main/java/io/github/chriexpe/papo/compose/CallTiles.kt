package io.github.chriexpe.papo.compose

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
import androidx.compose.material.icons.filled.PushPin
import androidx.compose.material.icons.outlined.MicOff
import androidx.compose.material.icons.outlined.PushPin
import androidx.compose.material.icons.outlined.ScreenShare
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.papo.sdk.VideoSize
import com.papo.sdk.generated.FfiCameraFacing
import com.papo.sdk.generated.FfiVideoKind

/** A picture's shape until its first frame says (most cameras' 16 : 9), and the bounds. */
private const val PICTURE_ASPECT = 16f / 9f
private const val TALLEST = 9f / 16f
private const val WIDEST = 21f / 9f

/**
 * A tile's dark letterbox and its name chip's glass (docs/design.md §17.2: dark in every theme).
 */
private val LETTERBOX = Color.Black
private val CHIP = Color.Black.copy(alpha = 0.55f)

/**
 * [video] of [call] drawn natively on a texture while this is composed, letterboxed on black and
 * never cropped (a share is read, not looked at). The SDK receives it only while it shows.
 */
@Composable
internal fun CallPicture(call: CallImage, video: CallVideo, modifier: Modifier = Modifier) {
    // Your own camera is its local preview, never asked of the server; the front camera's is
    // mirrored for you as a mirror would show it (docs/design.md §17.2), the back one's is not.
    val local =
        video.kind == FfiVideoKind.CAMERA && call.people.any { it.you && it.userId == video.userId }
    val mirrored = local && call.cameraFacing == FfiCameraFacing.FRONT
    var size by remember(call.target, video) { mutableStateOf<VideoSize?>(null) }
    BoxWithConstraints(modifier.background(LETTERBOX), contentAlignment = Alignment.Center) {
        val aspect = pictureAspect(size)
        val wide = maxHeight.value > 0f && maxWidth / maxHeight > aspect
        val videos = appCalls()?.videos ?: return@BoxWithConstraints
        val owner = remember { Any() }
        DisposableEffect(videos, call.target, video, local) {
            if (!local) videos.want(owner, call.target, setOf(video))
            onDispose { videos.unwant(owner) }
        }
        key(call.target, video, local) {
            AndroidView(
                factory = { context ->
                    TextureView(context).apply {
                        surfaceTextureListener =
                            PictureSurface(videos, call.target, video, local) { size = it }
                    }
                },
                modifier =
                    Modifier.aspectRatio(aspect, matchHeightConstraintsFirst = wide)
                        .then(if (mirrored) Modifier.graphicsLayer { scaleX = -1f } else Modifier),
            )
        }
    }
}

/**
 * A picture's shape from its shown [size] (docs/design.md §17.2: kept between 9 : 16 and 21 : 9, a
 * picture past them fitted with bars); 16 : 9 until its first frame says.
 */
internal fun pictureAspect(size: VideoSize?): Float {
    if (size == null || size.width <= 0 || size.height <= 0) return PICTURE_ASPECT
    return (size.width.toFloat() / size.height).coerceIn(TALLEST, WIDEST)
}

/** Binds the picture when its texture comes, gives it back when the texture goes. */
private class PictureSurface(
    private val videos: CallVideos,
    private val target: CallControlTarget,
    private val video: CallVideo,
    private val local: Boolean,
    private val onSize: (VideoSize?) -> Unit,
) : TextureView.SurfaceTextureListener {
    private var attachment: VideoAttachment? = null

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) {
        attachment = videos.attach(target, video, texture, local, onSize)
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
    val name = if (person.you) ui(R.string.call_you) else person.name
    val spoken = if (share) ui(R.string.call_screen_of, name) else spokenPerson(person)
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
            .semantics { contentDescription = spoken }
    ) {
        if (video != null) CallPicture(call, video, Modifier.fillMaxSize())
        else
            CallAvatar(
                person.copy(talking = false),
                (maxHeight * 0.38f).coerceAtMost(96.dp),
                Modifier.align(Alignment.Center),
            )
        if (person.talking && !share)
            Box(Modifier.fillMaxSize().border(CALL_RING, colors.callSpeaking, shape))
        // Full screen fades the name with its controls; the talking ring stays.
        if (chrome)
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
