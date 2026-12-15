package io.github.chriexpe.papo.compose.call

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.Service
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.IBinder
import android.os.PowerManager
import com.papo.sdk.generated.FfiAccountId
import io.github.chriexpe.papo.compose.MainActivity
import io.github.chriexpe.papo.compose.PapoApplication
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.notifications.NotifiedMessage
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiQuantity
import io.github.chriexpe.papo.compose.ui.messages.messageId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch

/**
 * Keeps a running call alive while the app is in the background, as the SDK's client call lease
 * says: it starts when [AppCalls] binds an attempt and stops once the SDK reports the call over.
 * Its notification opens the app, mutes and hangs up; each action names its exact attempt, and one
 * made for an earlier attempt does nothing. It never restarts a call after the process died.
 */
class VoiceCallService : Service() {
    companion object {
        private const val CHANNEL = "calls"
        private const val ID = 125

        /** Whether the service is up; [AppCalls] starts it again when it is not. Main thread. */
        internal var running = false
            private set

        private val promisedProjection = MutableStateFlow(false)

        /**
         * Whether the running service holds Android's screen-capture type, which a projection needs
         * before it is handed out ([AppCalls.projecting] asks for it).
         */
        internal val projectionPromised: StateFlow<Boolean> = promisedProjection.asStateFlow()

        /** [control] of [target]'s call, as a notification or the call's window runs it. */
        internal fun controlIntent(
            context: android.content.Context,
            target: CallControlTarget,
            control: CallControl,
        ): PendingIntent =
            PendingIntent.getService(
                context,
                0,
                Intent(context, VoiceCallService::class.java)
                    .setAction(control.action)
                    .setData(target.uri(control)),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var wakeLock: PowerManager.WakeLock? = null

    /** The foreground types promised so far; 0 before the first promise. */
    private var promisedTypes = 0
        set(value) {
            field = value
            promisedProjection.value =
                value and ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION != 0
        }

    /** The attempt this instance last showed, the only one its destruction may end. */
    private var shownTarget: CallControlTarget? = null

    /** Android refused the microphone type to this instance; it is not asked again. */
    private var microphoneRefused = false
    private var cameraRefused = false
    private var projectionRefused = false

    /** Set when the service stopped itself because the call ended: nothing to tell the SDK. */
    private var stopRequested = false

    private val calls
        get() = (application as PapoApplication).calls

    override fun onBind(intent: Intent?): IBinder? = null

    // Bounded by the call: released in onDestroy, which the end of the call brings.
    @SuppressLint("WakelockTimeout")
    override fun onCreate() {
        super.onCreate()
        running = true
        getSystemService(NotificationManager::class.java)
            .createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    ui(R.string.call_notification_channel),
                    NotificationManager.IMPORTANCE_LOW,
                )
            )
        // Android requires the foreground promise to be kept before anything else, even when the
        // call has already ended by the time the service runs.
        publish(calls.lease.value, calls.place.value)
        wakeLock =
            getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:call")
                .apply { acquire() }
        scope.launch {
            combine(calls.lease, calls.place, calls.shares.projecting, ::Triple).collect {
                (lease, place, projecting) ->
                // Refused for one share; the next one asks again.
                if (!projecting) projectionRefused = false
                if (lease == null) stopForCallEnd() else publish(lease, place)
            }
        }
    }

    private fun stopForCallEnd() {
        if (stopRequested) return
        stopRequested = true
        // A call starting from here on needs a new service: this one is going away.
        running = false
        stopSelf()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val control = CallControl.of(intent?.action)
        val target = CallControlTarget.from(intent?.data)
        if (control != null && target != null) calls.control(target, control)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (!stopRequested) running = false
        promisedProjection.value = false
        scope.cancel()
        if (wakeLock?.isHeld == true) wakeLock?.release()
        wakeLock = null
        // Destroyed by Android while its own call still runs: the SDK hears that the host ended it.
        // Never for a later attempt another instance is starting to carry.
        val ended = shownTarget
        if (!stopRequested && ended != null && calls.lease.value?.target == ended) {
            calls.hostTerminated(ended)
        }
        super.onDestroy()
    }

    private fun publish(lease: CallLease?, place: CallPlace) {
        if (stopRequested) return
        shownTarget = lease?.target ?: shownTarget
        val title =
            listOfNotNull(place.channel, place.server).joinToString(" · ").ifEmpty {
                ui(R.string.app_name)
            }
        val detail =
            when {
                lease == null || !lease.connected -> ui(R.string.call_connecting)
                lease.speaking != null -> ui(R.string.call_person_speaking, lease.speaking)
                else -> uiQuantity(R.plurals.call_people_in_room, lease.people)
            }
        // A tap opens the call's own screen (papo-compose-design §7.4), as a message notification
        // opens its conversation; without a call yet, the app.
        val opens =
            lease?.let { call ->
                NotifiedMessage(
                        FfiAccountId(call.target.serverId, call.target.userId),
                        call.channelId,
                        messageId = "",
                    )
                    .intent(this)
            }
                ?: Intent(this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val open =
            PendingIntent.getActivity(
                this,
                ID,
                opens,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        val notification =
            Notification.Builder(this, CHANNEL)
                .setSmallIcon(R.drawable.ic_call_notification)
                .setContentTitle(title)
                .setContentText(detail)
                .setContentIntent(open)
                .setCategory(Notification.CATEGORY_CALL)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
        if (lease != null) {
            notification.setStyle(
                Notification.CallStyle.forOngoingCall(
                    Person.Builder().setName(title).build(),
                    action(lease.target, CallControl.Leave),
                )
            )
            notification.addAction(
                Notification.Action.Builder(
                        Icon.createWithResource(
                            this,
                            if (lease.microphoneOn) R.drawable.ic_mic_notification
                            else R.drawable.ic_mic_off_notification,
                        ),
                        ui(if (lease.microphoneOn) R.string.call_mute else R.string.call_unmute),
                        action(lease.target, CallControl.ToggleMute),
                    )
                    .build()
            )
        }
        show(
            notification.build(),
            camera = lease?.cameraOn == true,
            projecting = calls.shares.projecting.value,
        )
    }

    /**
     * Keeps the foreground promise once, and again only when the types change (the microphone
     * permission was granted or taken back, the camera or a share came or went); later updates only
     * replace the notification. Android refuses a while-in-use type while the app may not use it
     * (from the background): the type just asked for is then left out, the call staying foreground
     * for the rest, and a refused start ends this service.
     */
    private fun show(notification: Notification, camera: Boolean, projecting: Boolean) {
        val types = foregroundTypes(camera, projecting)
        if (types == promisedTypes) {
            getSystemService(NotificationManager::class.java).notify(ID, notification)
            return
        }
        try {
            startForeground(ID, notification, types)
            promisedTypes = types
        } catch (refused: SecurityException) {
            android.util.Log.w(
                "PapoCall",
                "call service type refused: ${refused::class.simpleName}",
            )
            // Only a type this promise adds can be the one refused: a share's first, then the
            // camera's, as they come and go mid-call; then the microphone's. A promise that only
            // drops types keeps the one before.
            val added = types and promisedTypes.inv()
            when {
                added and ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION != 0 ->
                    projectionRefused = true
                added and ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA != 0 -> cameraRefused = true
                added and ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE != 0 ->
                    microphoneRefused = true
                else -> return
            }
            promise(notification, foregroundTypes(camera, projecting))
        } catch (refused: IllegalStateException) {
            // ForegroundServiceStartNotAllowedException: Android will not let this run now.
            android.util.Log.w("PapoCall", "call service refused: ${refused::class.simpleName}")
            stopForCallEnd()
        }
    }

    private fun promise(notification: Notification, types: Int) {
        try {
            startForeground(ID, notification, types)
            promisedTypes = types
        } catch (refused: SecurityException) {
            // Refused again: keep the call alive on its sound alone rather than crash.
            android.util.Log.w(
                "PapoCall",
                "call service types refused: ${refused::class.simpleName}",
            )
            microphoneRefused = true
            cameraRefused = true
            projectionRefused = true
            val sound = foregroundTypes(camera = false, projecting = false)
            try {
                startForeground(ID, notification, sound)
                promisedTypes = sound
            } catch (stopped: RuntimeException) {
                android.util.Log.w("PapoCall", "call service refused: ${stopped::class.simpleName}")
                stopForCallEnd()
            }
        } catch (refused: IllegalStateException) {
            android.util.Log.w("PapoCall", "call service refused: ${refused::class.simpleName}")
            stopForCallEnd()
        }
    }

    /**
     * Only the types whose permission is held now: Android refuses the start otherwise. The camera
     * type comes while the call's camera is on, so it keeps sending from the background; the
     * screen-capture type while [projecting], as Android hands out a projection only then.
     */
    private fun foregroundTypes(camera: Boolean, projecting: Boolean): Int {
        var types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        if (
            !microphoneRefused &&
                checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                    PackageManager.PERMISSION_GRANTED
        )
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        if (
            camera &&
                !cameraRefused &&
                checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        )
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
        if (projecting && !projectionRefused)
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
        return types
    }

    private fun action(target: CallControlTarget, control: CallControl): PendingIntent =
        controlIntent(this, target, control)
}
