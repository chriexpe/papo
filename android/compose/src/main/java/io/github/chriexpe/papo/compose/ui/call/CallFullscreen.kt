package io.github.chriexpe.papo.compose.ui.call

import android.content.res.Configuration
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.SpotlightNow
import io.github.chriexpe.papo.compose.session.SensorOrientation
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.media.activity
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.delay

/** How long the controls stay after the last touch (docs/design.md §17.7: 3 s). */
private const val CONTROLS_MS = 3_000L

/** The vertical control pill's width and its buttons' side. */
private val PILL_WIDTH = 64.dp
private val BUTTON = 48.dp

/** The corner row's pill and its buttons: the avatars' size (Christian, 2026-12-13). */
internal val CORNER_PILL = 52.dp
private val CORNER_BUTTON = 44.dp

/** Whether the phone is on its side now. */
@Composable
internal fun landscape(): Boolean =
    LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE

/**
 * Lets the phone's sensor turn the screen while [on], even with auto-rotate off, as the media
 * viewer does: turning the phone sideways is how a call goes fullscreen (papo-compose-design §7.6).
 */
@Composable
internal fun FollowSensor(on: Boolean) {
    val activity = LocalContext.current.activity() ?: return
    DisposableEffect(activity, on) {
        if (!on) return@DisposableEffect onDispose {}
        SensorOrientation.hold(activity)
        onDispose { SensorOrientation.release(activity) }
    }
}

/**
 * The call on a phone held sideways (papo-compose-design §7.6): system bars hidden, the pictures at
 * the call viewer's sizes with people beside the spotlight (docs/design.md §17.12) and the call's
 * buttons in the avatar band's corner. Full screen (the spotlit picture's button) shows that
 * picture alone, the buttons as a vertical pill at the right edge, and fades everything after 3 s
 * without a touch until the next (§17.7); a muted microphone never fades. Before anything is
 * spotlit the pill stands in, so the buttons are always there.
 */
@Composable
internal fun CallFullscreen(call: CallImage, now: SpotlightNow, actions: CallStageActions) {
    HiddenSystemBars()
    var touches by remember { mutableIntStateOf(0) }
    // Full screen: the spotlit picture alone, filling the screen.
    var alone by remember { mutableStateOf(false) }
    if (now.spotlit == null) alone = false
    val pill = alone || now.spotlit == null
    var shown by remember { mutableStateOf(true) }
    LaunchedEffect(touches, alone) {
        shown = true
        // Only Full screen fades; the people view keeps its buttons in the corner (§7.6).
        if (!alone) return@LaunchedEffect
        delay(CONTROLS_MS)
        shown = false
    }
    Box(
        Modifier.fillMaxSize().background(Color.Black).pointerInput(Unit) {
            // Any touch brings everything back; it still reaches what it hit.
            awaitPointerEventScope {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    if (event.type == PointerEventType.Press) touches++
                }
            }
        }
    ) {
        Box(Modifier.fillMaxSize().padding(horizontal = 8.dp)) {
            CallVideoLayout(
                call,
                now,
                actions.onPerson,
                actions.onPeople,
                wide = true,
                alone = alone,
                onAlone = { alone = !alone },
                chrome = shown,
                // Sideways the buttons take the band's corner, the avatars left of them.
                trailing = if (pill) null else ({ CornerControls(call, actions) }),
            )
        }
        // Faded, a touch only brings everything back: this layer takes it before the picture
        // under it, and the muted microphone over it still answers its own.
        if (!shown)
            Box(
                Modifier.fillMaxSize().pointerInput(Unit) {
                    awaitEachGesture { awaitFirstDown().consume() }
                }
            )
        if (pill) {
            AnimatedVisibility(
                shown,
                Modifier.align(Alignment.CenterEnd).padding(end = 8.dp),
                enter = fadeIn(PapoTheme.motion.fade()),
                exit = fadeOut(PapoTheme.motion.exit()),
            ) {
                GlassPill(
                    Modifier.width(PILL_WIDTH),
                    shape = RoundedCornerShape(PapoTheme.look.pillCorner(PILL_WIDTH)),
                ) {
                    Column(
                        Modifier.padding(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        CallButtonSet(call, actions, Modifier.size(BUTTON), Modifier.size(BUTTON))
                    }
                }
            }
            // The mic's state never fades: off, it stays where its button was.
            if (!shown && !call.microphoneOn)
                MicrophoneButton(
                    false,
                    actions.onMicrophone,
                    Modifier.align(Alignment.CenterEnd).padding(end = 16.dp).size(BUTTON),
                )
        }
    }
}

/** The call's buttons in the band's corner, as small as the avatars beside them (§7.6). */
@Composable
private fun CornerControls(call: CallImage, actions: CallStageActions) {
    GlassPill(shape = RoundedCornerShape(PapoTheme.look.pillCorner(CORNER_PILL))) {
        Row(
            Modifier.padding(4.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            CallButtonSet(
                call,
                actions,
                Modifier.size(CORNER_BUTTON),
                // Leave stands apart from the rest, so a slip from Sound doesn't end the call.
                Modifier.padding(start = 8.dp).width(56.dp).height(CORNER_BUTTON),
            )
        }
    }
}

/**
 * Microphone, Camera (and Switch camera while it is on), Sound and Leave, in the row or column the
 * caller lays them in: each at [button], Leave at [leave].
 */
@Composable
private fun CallButtonSet(
    call: CallImage,
    actions: CallStageActions,
    button: Modifier,
    leave: Modifier,
) {
    MicrophoneButton(call.microphoneOn, actions.onMicrophone, button)
    CameraButton(call.cameraOn, actions.onCamera, button)
    if (call.cameraOn) FlipCameraButton(actions.onFlipCamera, button)
    ShareButton(call.share != null, actions.onShare, button)
    SoundButton(call.soundOff, actions.onSound, button)
    LeaveButton(actions.onLeave, leave)
}

/** Hides the status and navigation bars while composed; a swipe shows them for a moment. */
@Composable
private fun HiddenSystemBars() {
    val activity = LocalContext.current.activity() ?: return
    DisposableEffect(activity) {
        val controller =
            WindowCompat.getInsetsController(activity.window, activity.window.decorView)
        val behavior = controller.systemBarsBehavior
        controller.systemBarsBehavior =
            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller.hide(WindowInsetsCompat.Type.systemBars())
        activity.window.decorView.keepScreenOn = true
        onDispose {
            controller.systemBarsBehavior = behavior
            controller.show(WindowInsetsCompat.Type.systemBars())
            activity.window.decorView.keepScreenOn = false
        }
    }
}
