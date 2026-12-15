package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiVideoKind
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallControlTarget
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallVideo
import io.github.chriexpe.papo.compose.call.spotlightNow
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.LocalOpenProfile
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ExpandLess
import io.github.chriexpe.papo.compose.ui.icons.Fullscreen
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The camera card's width and both cards' foot (papo-compose-design §7.3). */
private val CAMERA_CARD = 176.dp
private val FOOT = 52.dp

/** How far a flick upward goes before it folds a card. */
private val FOLD_FLICK = 40.dp

/** A picture's shape in a card until the SDK says each one's size. */
private const val CARD_ASPECT = 16f / 9f

/**
 * Whether the running call's video shows as a card over conversations (papo-compose-design §7.3): a
 * share comes up by itself, a camera only once you chose Show video; folding puts either back into
 * the header until Show video again. Kept per attempt. Main thread.
 */
@Stable
internal class CallVideoChoice {
    private var shownFor by mutableStateOf<CallControlTarget?>(null)

    /** Conversations showing a card now: only there does turning the phone open it fullscreen. */
    internal var cardHosts by mutableIntStateOf(0)
    private var foldedFor by mutableStateOf<CallControlTarget?>(null)

    /**
     * The picture [call]'s card shows now ([spotlit] is the call's), or null when no card shows.
     */
    fun card(call: CallImage, spotlit: CallVideo?): CallVideo? {
        val picture = spotlit ?: return null
        if (foldedFor == call.target) return null
        val asked = shownFor == call.target
        return picture.takeIf { asked || it.kind == FfiVideoKind.SCREEN }
    }

    /** Whether Show video has something to bring back for [call]. */
    fun canShow(call: CallImage, spotlit: CallVideo?): Boolean =
        card(call, spotlit) == null && spotlit != null

    fun show(call: CallImage) {
        shownFor = call.target
        if (foldedFor == call.target) foldedFor = null
    }

    fun fold(call: CallImage) {
        foldedFor = call.target
        if (shownFor == call.target) shownFor = null
    }
}

/** The app's [CallVideoChoice]; null where no app is (a preview). */
internal val LocalCallVideoChoice = compositionLocalOf<CallVideoChoice?> { null }

/**
 * The running call's video card in a conversation, [top] under its header (papo-compose-design
 * §7.3): a share as wide as the header, a camera as a small card at the right. The call's row moves
 * into the card's foot; the chat scrolls under it and never changes height.
 */
@Composable
internal fun BoxScope.CallVideoCard(top: Dp) {
    val calls = appCalls() ?: return
    val choice = LocalCallVideoChoice.current ?: return
    val image by calls.image.collectAsState()
    val call = image
    val picture = call?.let { choice.card(it, spotlightNow(it).spotlit) }
    // Turning the phone sideways while the card shows opens the call fullscreen (§7.6), drawn
    // over the conversation by CallCardFullscreen; the card then gives its picture up, as one
    // picture is drawn on one surface at a time.
    FollowSensor(on = picture != null)
    DisposableEffect(choice, picture != null) {
        if (picture != null) choice.cardHosts++
        onDispose { if (picture != null) choice.cardHosts-- }
    }
    if (landscape()) return
    AnimatedVisibility(
        picture != null,
        Modifier.align(Alignment.TopEnd)
            .statusBarsPadding()
            .padding(top = top)
            .padding(horizontal = LocalUiDimensions.current.floatingPadding),
        enter =
            slideInVertically(PapoTheme.motion.grow()) { -it / 3 } +
                fadeIn(PapoTheme.motion.fade()),
        exit =
            slideOutVertically(PapoTheme.motion.exit()) { -it / 3 } +
                fadeOut(PapoTheme.motion.exit()),
    ) {
        if (call == null || picture == null) return@AnimatedVisibility
        val density = LocalDensity.current
        val flick = with(density) { FOLD_FLICK.toPx() }
        val fold = { choice.fold(call) }
        val shape = RoundedCornerShape(PapoTheme.look.pillCorner(FOOT))
        GlassPill(
            Modifier.then(
                    if (picture.kind == FfiVideoKind.SCREEN) Modifier.fillMaxWidth()
                    else Modifier.width(CAMERA_CARD)
                )
                .pointerInput(call.target) {
                    var dragged = 0f
                    detectVerticalDragGestures(
                        onDragStart = { dragged = 0f },
                        onDragEnd = { if (dragged < -flick) fold() },
                    ) { _, amount ->
                        dragged += amount
                    }
                },
            shape = shape,
        ) {
            if (picture.kind == FfiVideoKind.SCREEN) ShareCard(call, picture, fold)
            else CameraCard(call, picture, fold)
        }
    }
}

/** A share as wide as the header, letterboxed, with the call's row as its foot (§7.3). */
@Composable
private fun ShareCard(call: CallImage, share: CallVideo, onFold: () -> Unit) {
    val devices = LocalCallDevices.current
    val navigation = LocalCallNavigation.current
    val owner = call.people.firstOrNull { it.userId == share.userId }
    val talker = call.talkers.firstOrNull { it.userId != share.userId }
    Column {
        Box(
            Modifier.fillMaxWidth()
                .aspectRatio(CARD_ASPECT)
                .padding(6.dp)
                .clip(RoundedCornerShape(PapoTheme.look.radiusCard))
        ) {
            CallPicture(call, share, Modifier.fillMaxSize())
            owner?.let {
                Chip(
                    ui(R.string.call_screen_of, it.name),
                    Modifier.align(Alignment.BottomStart).padding(8.dp),
                )
            }
            if (navigation != null)
                IconButton(
                    onClick = {
                        navigation.openCall(
                            call.target.serverId,
                            call.target.userId,
                            call.channelId,
                        )
                    },
                    Modifier.align(Alignment.TopEnd),
                ) {
                    Icon(Icons.Outlined.Fullscreen, ui(R.string.call_open), tint = Color.White)
                }
            // The person talking, in the share's corner (docs/design.md §17.12).
            talker?.let { CallAvatar(it, 40.dp, Modifier.align(Alignment.BottomEnd).padding(8.dp)) }
        }
        CardFoot(call, onFold, named = true, devices)
    }
}

/** A camera as a small card at the right; a tap on the picture opens the call screen (§7.3). */
@Composable
private fun CameraCard(call: CallImage, camera: CallVideo, onFold: () -> Unit) {
    val devices = LocalCallDevices.current
    val navigation = LocalCallNavigation.current
    val owner = call.people.firstOrNull { it.userId == camera.userId }
    val shape = RoundedCornerShape(PapoTheme.look.radiusCard)
    Column {
        Box(
            Modifier.fillMaxWidth().aspectRatio(CARD_ASPECT).padding(6.dp).clip(shape).clickable(
                enabled = navigation != null
            ) {
                navigation?.openCall(call.target.serverId, call.target.userId, call.channelId)
            }
        ) {
            CallPicture(call, camera, Modifier.fillMaxSize())
            // The talking ring inside the picture's edge (docs/design.md §17.2).
            if (owner?.talking == true)
                Box(Modifier.fillMaxSize().border(CALL_RING, PapoTheme.colors.callSpeaking, shape))
            owner?.let { Chip(it.name, Modifier.align(Alignment.BottomStart).padding(6.dp)) }
            // The card is too narrow for ⌃ in its foot: it sits on the picture's corner.
            FoldButton(onFold, Modifier.align(Alignment.TopStart), onPicture = true)
        }
        CardFoot(call, onFold = null, named = false, devices)
    }
}

/**
 * A card's foot (§7.3): ⌃ to fold it back into the header, the call's name and line on the share
 * card, then Mic, Camera and Leave.
 */
@Composable
private fun CardFoot(
    call: CallImage,
    onFold: (() -> Unit)?,
    named: Boolean,
    devices: CallDevices?,
) {
    val calls = appCalls()
    val place by (calls?.place ?: return).collectAsState()
    Row(
        // The picture's own 6 above, so the buttons sit 6 from it and 6 from the card's edge.
        Modifier.fillMaxWidth().padding(start = 6.dp, end = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (onFold != null) FoldButton(onFold, Modifier, onPicture = false)
        if (named) {
            val talker = call.talkers.firstOrNull()
            Column(Modifier.weight(1f)) {
                Text(
                    place.channel.orEmpty(),
                    style = PapoTheme.look.type.bodyStrong,
                    color = PapoTheme.colors.textPrimary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    if (talker != null) ui(R.string.call_talking, talker.name, call.people.size)
                    else ui(R.string.call_here, call.people.size),
                    style = PapoTheme.look.type.caption,
                    color = PapoTheme.colors.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        // On the share card the name takes the room; on the camera card the buttons share it.
        val button = if (named) Modifier.width(44.dp) else Modifier.weight(1f)
        MicrophoneButton(call.microphoneOn, { devices?.microphone(call) }, button.height(40.dp))
        CameraButton(call.cameraOn, { devices?.camera(call) }, button.height(40.dp))
        LeaveButton(
            { devices?.leave(call) },
            (if (named) Modifier.width(52.dp) else Modifier.weight(1f)).height(40.dp),
        )
    }
}

/** ⌃: folds the card back into the header (§7.3). On a picture it sits on dark glass. */
@Composable
private fun FoldButton(onFold: () -> Unit, modifier: Modifier, onPicture: Boolean) {
    IconButton(onClick = onFold, modifier) {
        Icon(
            Icons.Outlined.ExpandLess,
            ui(R.string.call_fold),
            Modifier.then(
                if (onPicture)
                    Modifier.clip(RoundedCornerShape(8.dp))
                        .background(Color.Black.copy(alpha = 0.55f))
                        .padding(2.dp)
                else Modifier
            ),
            tint = if (onPicture) Color.White else PapoTheme.colors.textSecondary,
        )
    }
}

/** A name on dark glass, over a picture. */
@Composable
private fun Chip(text: String, modifier: Modifier) {
    Text(
        text,
        modifier
            .clip(RoundedCornerShape(8.dp))
            .background(Color.Black.copy(alpha = 0.55f))
            .padding(horizontal = 8.dp, vertical = 3.dp),
        style = PapoTheme.look.type.smallMedium,
        color = Color.White,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
    )
}

/**
 * The call fullscreen over an open conversation (papo-compose-design §7.6): while its video card
 * shows and the phone is on its side. Drawn above the whole conversation.
 */
@Composable
internal fun CallCardFullscreen() {
    val calls = appCalls() ?: return
    val choice = LocalCallVideoChoice.current ?: return
    val devices = LocalCallDevices.current
    val navigation = LocalCallNavigation.current
    val openProfile = LocalOpenProfile.current
    val image by calls.image.collectAsState()
    val call = image ?: return
    val now = spotlightNow(call)
    if (choice.cardHosts == 0 || choice.card(call, now.spotlit) == null || !landscape()) return
    CallFullscreen(
        call,
        now,
        CallStageActions(
            onMicrophone = { devices?.microphone(call) },
            onCamera = { devices?.camera(call) },
            onFlipCamera = { devices?.flipCamera(call) },
            onShare = { devices?.share(call) },
            onSound = { devices?.sound(call) },
            onLeave = { devices?.leave(call) },
            onPerson = openProfile,
            onPeople = {
                navigation?.openCall(call.target.serverId, call.target.userId, call.channelId)
            },
        ),
    )
}
