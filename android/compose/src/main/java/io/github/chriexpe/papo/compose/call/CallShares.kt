package io.github.chriexpe.papo.compose.call

import android.app.Application
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.util.Log
import com.papo.sdk.CallScreenCapture
import com.papo.sdk.generated.FfiCall
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The phone's screen shared in the running call (docs/design.md §17.2): from the consent Android's
 * prompt gave, the call's service takes Android's screen-capture type, then the capture starts
 * ([CallScreenCapture]) and the call takes it as its share. One share at a time, from the consent
 * until its capture ends; the SDK owns the share itself and says when one it had failed. Main
 * thread.
 */
internal class CallShares(
    private val application: Application,
    private val scope: CoroutineScope,
    private val running: (CallControlTarget) -> FfiCall?,
) {
    private val mutableProjecting = MutableStateFlow(false)
    private val mutableRefusals =
        MutableSharedFlow<Unit>(
            extraBufferCapacity = 1,
            onBufferOverflow = BufferOverflow.DROP_OLDEST,
        )

    /**
     * The phone's screen is captured, or about to be, for a share: from the consent until the
     * capture ends. The call's service holds Android's screen-capture type meanwhile, and no second
     * share starts.
     */
    val projecting: StateFlow<Boolean> = mutableProjecting.asStateFlow()

    /** A share Android refused before the call had it. */
    val refusals: SharedFlow<Unit> = mutableRefusals.asSharedFlow()

    /**
     * Shares the phone's screen in [target]'s call, with the consent Android's prompt gave
     * ([resultCode], [consent]). Nothing while a share is already starting or running.
     */
    fun start(target: CallControlTarget, resultCode: Int, consent: Intent) {
        if (mutableProjecting.value || running(target) == null) return
        mutableProjecting.value = true
        scope.launch {
            // Android hands the projection out only to a service already in the foreground for it.
            val promised =
                withTimeoutOrNull(PROJECTION_WAIT_MS) {
                    VoiceCallService.projectionPromised.first { it }
                }
            val call = running(target)
            val projection =
                if (promised == null || call == null) null else project(resultCode, consent)
            if (call == null || projection == null) {
                mutableProjecting.value = false
                if (call != null) mutableRefusals.tryEmit(Unit)
                return@launch
            }
            val source =
                try {
                    CallScreenCapture.share(application, projection) { bySystem ->
                        scope.launch { ended(target, bySystem) }
                    }
                } catch (refused: Exception) {
                    // The capture ended itself and says so; the person hears it here.
                    Log.w(TAG, "screen capture failed: ${refused::class.simpleName}")
                    mutableRefusals.tryEmit(Unit)
                    return@launch
                }
            try {
                call.startScreenShare(source)
            } catch (refused: Exception) {
                // Not taken: letting it go ends the capture.
                Log.w(TAG, "call screen share refused: ${refused::class.simpleName}")
                source.release()
                mutableRefusals.tryEmit(Unit)
            } finally {
                source.close()
            }
        }
    }

    /** Stops sharing in [target]'s call; the capture ends once the call lets it go. */
    fun stop(target: CallControlTarget) {
        val call = running(target) ?: return
        try {
            call.stopScreenShare()
        } catch (refused: Exception) {
            Log.w(TAG, "call stop share refused: ${refused::class.simpleName}")
        }
    }

    private fun project(resultCode: Int, consent: Intent) =
        try {
            application
                .getSystemService(MediaProjectionManager::class.java)
                ?.getMediaProjection(resultCode, consent)
        } catch (refused: Exception) {
            Log.w(TAG, "screen capture refused: ${refused::class.simpleName}")
            null
        }

    /**
     * The capture of [target]'s screen ended. Ended by the system (its stop chip, the screen
     * locked), the call stops sharing too; otherwise the call had already let it go.
     */
    private fun ended(target: CallControlTarget, bySystem: Boolean) {
        mutableProjecting.value = false
        if (bySystem) stop(target)
    }

    private companion object {
        const val TAG = "PapoCall"

        /** How long a share waits for the call's service to take the screen-capture type. */
        const val PROJECTION_WAIT_MS = 3_000L
    }
}
