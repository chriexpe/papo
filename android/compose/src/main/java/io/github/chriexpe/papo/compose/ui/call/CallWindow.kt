package io.github.chriexpe.papo.compose.ui.call

import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.util.Rational
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.core.app.PictureInPictureModeChangedInfo
import androidx.core.util.Consumer
import com.papo.sdk.generated.callTileAspect
import io.github.chriexpe.papo.compose.MainActivity
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallControl
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.VoiceCallService
import io.github.chriexpe.papo.compose.call.spotlightNow
import io.github.chriexpe.papo.compose.call.stagePictures
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.media.activity
import io.github.chriexpe.papo.compose.ui.settings.label

/**
 * Whether the app's own call pictures are hidden: the call's window shows the one picture instead,
 * so no tile under it holds a picture's surface.
 */
internal val LocalCallPicturesHidden = compositionLocalOf { false }

/**
 * The call's picture-in-picture window (Christian, 2026-12-13): leaving the app while someone's
 * camera or screen is on keeps the spotlit picture, with its name, in Android's floating window,
 * from anywhere in the app. A tap shows Mic, Camera and Leave; the window closes once no picture is
 * left, and the call goes on in its notification. A voice-only call opens none.
 *
 * Owns the activity's window parameters and what the window draws. [content] stays composed under
 * it, its pictures hidden, so opening the call again finds the app as it was. The spotlit picture
 * is the call screen's (`CallSpotlight`); its controls run through the call's service, as the
 * notification's do, and act only on the attempt they were made for.
 */
@Composable
internal fun CallWindowHost(content: @Composable () -> Unit) {
    val activity = LocalActivity.current as? ComponentActivity
    val calls = appCalls()
    if (activity == null || calls == null) {
        content()
        return
    }
    val inWindow = rememberPictureInPicture(activity)
    val image by calls.image.collectAsState()
    val call = image
    val pictures = call?.let(::stagePictures).orEmpty()
    val spotlit = call?.let { spotlightNow(it).spotlit }
    val shape = spotlit?.let(calls.videos::shapeOf)
    val cameraAllowed = calls.cameraAllowed()
    LaunchedEffect(
        call?.target,
        pictures.isNotEmpty(),
        shape,
        call?.microphoneOn,
        call?.cameraOn,
        cameraAllowed,
    ) {
        activity.setPictureInPictureParams(
            windowParams(activity, call?.takeIf { pictures.isNotEmpty() }, shape, cameraAllowed)
        )
    }
    // The last picture went (or the call did): the window closes; the call goes on.
    LaunchedEffect(inWindow, pictures.isEmpty()) {
        if (inWindow && pictures.isEmpty()) activity.moveTaskToBack(true)
    }
    Box(Modifier.fillMaxSize()) {
        CompositionLocalProvider(LocalCallPicturesHidden provides inWindow) { content() }
        if (!inWindow) TalkButton(call)
        if (inWindow && call != null && spotlit != null) {
            val person = call.people.firstOrNull { it.userId == spotlit.userId }
            if (person != null)
                CallTile(call, person, spotlit, onTap = {}, onHold = {}, Modifier.fillMaxSize())
        }
    }
}

/** Whether [activity] is in its picture-in-picture window now. */
@Composable
private fun rememberPictureInPicture(activity: ComponentActivity): Boolean {
    var inWindow by remember(activity) { mutableStateOf(activity.isInPictureInPictureMode) }
    DisposableEffect(activity) {
        val listener =
            Consumer<PictureInPictureModeChangedInfo> { inWindow = it.isInPictureInPictureMode }
        activity.addOnPictureInPictureModeChangedListener(listener)
        onDispose { activity.removeOnPictureInPictureModeChangedListener(listener) }
    }
    return inWindow
}

/**
 * The window's parameters for [call], which has a picture to show; none (null) leaves the app
 * without a window. Its shape is the spotlit picture's ([shape], width / height), within the shapes
 * Android allows.
 */
private fun windowParams(
    context: Context,
    call: CallImage?,
    shape: Float?,
    cameraAllowed: Boolean,
): PictureInPictureParams {
    val params = PictureInPictureParams.Builder().setAutoEnterEnabled(call != null)
    if (call != null) {
        val aspect = (shape ?: callTileAspect(null)).coerceIn(NARROWEST, WIDEST)
        params
            .setAspectRatio(Rational((aspect * ASPECT_SCALE).toInt(), ASPECT_SCALE))
            // A live picture is redrawn at the new size; a cross-fade would show it twice.
            .setSeamlessResizeEnabled(false)
            .setActions(windowActions(context, call, cameraAllowed))
    }
    return params.build()
}

/**
 * Mic, Camera and Leave, each showing its state and made for [call]'s attempt only. Without the
 * camera permission, which only the app can ask for, Camera opens the app.
 */
private fun windowActions(
    context: Context,
    call: CallImage,
    cameraAllowed: Boolean,
): List<RemoteAction> {
    fun action(icon: Int, label: String, intent: PendingIntent) =
        RemoteAction(Icon.createWithResource(context, icon), label, label, intent)
    fun control(control: CallControl) =
        VoiceCallService.controlIntent(context, call.target, control)
    val camera =
        if (call.cameraOn || cameraAllowed) control(CallControl.ToggleCamera)
        else
            PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE,
            )
    return listOf(
        if (call.microphoneOn)
            action(
                R.drawable.ic_mic_notification,
                ui(R.string.call_mic_off),
                control(CallControl.ToggleMute),
            )
        else
            action(
                R.drawable.ic_mic_off_notification,
                ui(R.string.call_mic_on),
                control(CallControl.ToggleMute),
            ),
        if (call.cameraOn)
            action(R.drawable.ic_camera_notification, ui(R.string.call_camera_off), camera)
        else action(R.drawable.ic_camera_off_notification, ui(R.string.call_camera_on), camera),
        action(
            R.drawable.ic_call_end_notification,
            ui(R.string.call_leave),
            control(CallControl.Leave),
        ),
    )
}

/**
 * The narrowest and widest windows asked for: Android opens 1 : 2.39 to 2.39 : 1, and the narrowest
 * end is rounded inward so a ratio in thousandths never falls past it.
 */
private const val NARROWEST = 0.42f
private const val WIDEST = 2.39f

/** The window's shape is given as a ratio of whole numbers, to a thousandth. */
private const val ASPECT_SCALE = 1000
