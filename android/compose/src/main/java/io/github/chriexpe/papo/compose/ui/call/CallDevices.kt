package io.github.chriexpe.papo.compose.ui.call

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import androidx.activity.compose.ManagedActivityResultLauncher
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.ActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import com.papo.sdk.generated.FfiCameraFacing
import com.papo.sdk.generated.FfiSession
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.AppCalls
import io.github.chriexpe.papo.compose.call.CallControlTarget
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallNotice
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.settings.holds
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow

/** How long a notice stays (docs/design.md §17.6). */
private const val NOTICE_MS = 4_000L

/** A join waiting for Android's permission answer. */
private class PendingJoin(
    val session: FfiSession,
    val channelId: String,
    val microphone: Boolean,
    val camera: Boolean,
)

/**
 * The call's devices as every call surface works them (the call screen, the call row and its
 * actions): joining and the microphone and camera, each asking Android's permission first, the
 * Sound sheet, and the notices that say what went wrong (docs/design.md §17.6). One for the app,
 * from [LocalCallDevices]. Main thread.
 */
@Stable
internal class CallDevices(private val calls: AppCalls?, private val context: Context) {
    /** The notice showing now, if any; it goes by itself after a few seconds. */
    var notice by mutableStateOf<String?>(null)

    /** Surfaces that show [notice] themselves, so the app's own pill stays away. */
    internal var noticeHosts by mutableIntStateOf(0)

    internal var soundFor by mutableStateOf<CallControlTarget?>(null)
    internal lateinit var joinPermissions:
        ManagedActivityResultLauncher<Array<String>, Map<String, Boolean>>
    internal lateinit var microphonePermission: ManagedActivityResultLauncher<String, Boolean>
    internal lateinit var cameraPermission: ManagedActivityResultLauncher<String, Boolean>
    internal lateinit var screenConsent: ManagedActivityResultLauncher<Intent, ActivityResult>
    private var pending: PendingJoin? = null

    // The attempt a microphone or camera permission, or a screen, was asked for: the answer acts
    // on it only.
    private var askedFor: CallControlTarget? = null

    /**
     * Joins [channelId]'s call as [session]'s account, with the microphone and camera as asked:
     * what Android refuses stays off, and joining never waits for a device (§17.6).
     */
    fun join(session: FfiSession, channelId: String, microphone: Boolean, camera: Boolean) {
        val missing = buildList {
            if (microphone && !holds(Manifest.permission.RECORD_AUDIO))
                add(Manifest.permission.RECORD_AUDIO)
            if (camera && !holds(Manifest.permission.CAMERA)) add(Manifest.permission.CAMERA)
        }
        val asked = PendingJoin(session, channelId, microphone, camera)
        if (missing.isEmpty()) joinNow(asked)
        else {
            pending = asked
            joinPermissions.launch(missing.toTypedArray())
        }
    }

    internal fun permissionsAnswered() {
        val asked = pending ?: return
        pending = null
        if (asked.microphone && !holds(Manifest.permission.RECORD_AUDIO))
            notice = ui(R.string.microphone_permission_description)
        else if (asked.camera && !holds(Manifest.permission.CAMERA))
            notice = ui(R.string.call_camera_permission)
        joinNow(asked)
    }

    private fun joinNow(asked: PendingJoin) {
        val microphone = asked.microphone && holds(Manifest.permission.RECORD_AUDIO)
        val camera = asked.camera && holds(Manifest.permission.CAMERA)
        if (calls?.join(asked.session, asked.channelId, microphone, camera) == false)
            notice = ui(R.string.call_failed)
    }

    /** Turns [call]'s microphone the other way; on asks for the permission first if needed. */
    fun microphone(call: CallImage) {
        val on = !call.microphoneOn
        if (on && !holds(Manifest.permission.RECORD_AUDIO)) {
            askedFor = call.target
            microphonePermission.launch(Manifest.permission.RECORD_AUDIO)
        } else calls?.setMicrophone(call.target, on)
    }

    internal fun microphoneAnswered(allowed: Boolean) {
        val target = askedFor.also { askedFor = null } ?: return
        if (allowed) calls?.setMicrophone(target, true)
        else notice = ui(R.string.microphone_permission_description)
    }

    /** Turns [call]'s camera the other way; on asks for the permission the first time. */
    fun camera(call: CallImage) {
        val on = !call.cameraOn
        if (on && !holds(Manifest.permission.CAMERA)) {
            askedFor = call.target
            cameraPermission.launch(Manifest.permission.CAMERA)
        } else calls?.setCamera(call.target, on)
    }

    internal fun cameraAnswered(allowed: Boolean) {
        val target = askedFor.also { askedFor = null } ?: return
        if (allowed) calls?.setCamera(target, true)
        else notice = ui(R.string.call_camera_permission)
    }

    /** Switches [call]'s camera between the phone's front and back ones (§7.6). */
    fun flipCamera(call: CallImage) {
        val other =
            if (call.cameraFacing == FfiCameraFacing.FRONT) FfiCameraFacing.BACK
            else FfiCameraFacing.FRONT
        calls?.setCameraFacing(call.target, other)
    }

    /**
     * Shares the phone's screen in [call], or stops sharing it. Android's own prompt asks first
     * which screen and whether to share it; Papo draws nothing before it (docs/design.md §17.2).
     */
    fun share(call: CallImage) {
        if (call.share != null) {
            calls?.shares?.stop(call.target)
            return
        }
        // A share is starting already: one at a time.
        if (calls?.shares?.projecting?.value == true) return
        val projections = context.getSystemService(MediaProjectionManager::class.java) ?: return
        askedFor = call.target
        screenConsent.launch(projections.createScreenCaptureIntent())
    }

    internal fun screenAnswered(result: ActivityResult) {
        val target = askedFor.also { askedFor = null } ?: return
        val consent = result.data
        // Cancelled: nothing to say, as when a picker is closed.
        if (result.resultCode != Activity.RESULT_OK || consent == null) return
        calls?.shares?.start(target, result.resultCode, consent)
    }

    /** Opens [call]'s Sound sheet (papo-compose-design §7.6). */
    fun sound(call: CallImage) {
        soundFor = call.target
    }

    /** Leaves [call]; never asks (docs/design.md §17.3). */
    fun leave(call: CallImage) {
        calls?.leave(call.target)
    }

    private fun holds(permission: String): Boolean =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
}

/** The app's [CallDevices]; null where no app is (a preview). */
internal val LocalCallDevices = compositionLocalOf<CallDevices?> { null }

/**
 * Makes the app's [CallDevices] and draws what it opens: the Sound sheet, the device notices the
 * call reports (each once), and the notice itself where no call surface shows it.
 */
@Composable
internal fun rememberCallDevices(): CallDevices {
    val calls = appCalls()
    val context = LocalContext.current
    val devices = remember(calls) { CallDevices(calls, context.applicationContext) }
    devices.joinPermissions =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
            devices.permissionsAnswered()
        }
    devices.microphonePermission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
            devices.microphoneAnswered(it)
        }
    devices.cameraPermission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
            devices.cameraAnswered(it)
        }
    devices.screenConsent =
        rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) {
            devices.screenAnswered(it)
        }
    // A share Android refused before the call had it.
    LaunchedEffect(calls) {
        calls?.shares?.refusals?.collect { devices.notice = ui(R.string.call_share_failed) }
    }
    val image by callImageState()
    // A device problem the call reports comes up once, as a notice.
    val notices = image?.notices.orEmpty()
    var told by remember { mutableStateOf(emptySet<CallNotice>()) }
    LaunchedEffect(notices) {
        (notices - told).firstOrNull()?.let { devices.notice = ui(it.text) }
        told = notices
    }
    LaunchedEffect(devices.notice) {
        if (devices.notice != null) {
            delay(NOTICE_MS)
            devices.notice = null
        }
    }
    return devices
}

/** The Sound sheet [devices] opened, while its call runs. */
@Composable
internal fun CallSoundSheetHost(devices: CallDevices) {
    val calls = appCalls()
    val image by callImageState()
    val target = devices.soundFor ?: return
    val call = image?.takeIf { it.target == target }
    if (call == null) {
        devices.soundFor = null
        return
    }
    val outputs by (calls?.outputs ?: remember { MutableStateFlow(emptyList()) }).collectAsState()
    val output by (calls?.output ?: remember { MutableStateFlow(null) }).collectAsState()
    CallSoundSheet(
        soundOff = call.soundOff,
        outputs = outputs,
        current = output,
        onSoundOff = { off -> calls?.setSoundOff(call.target, off) },
        onOutput = { calls?.route(it) },
        onDismiss = { devices.soundFor = null },
    )
}

/** Marks a surface that shows [CallDevices.notice] itself while it is composed. */
@Composable
internal fun HostsCallNotice(devices: CallDevices?) {
    if (devices == null) return
    DisposableEffect(devices) {
        devices.noticeHosts++
        onDispose { devices.noticeHosts-- }
    }
}

private val CallNotice.text: Int
    get() =
        when (this) {
            CallNotice.NoMicrophone -> R.string.call_no_mic
            CallNotice.CameraBusy -> R.string.call_camera_busy
            CallNotice.CameraFailed -> R.string.call_camera_failed
            CallNotice.ShareFailed -> R.string.call_share_failed
        }
