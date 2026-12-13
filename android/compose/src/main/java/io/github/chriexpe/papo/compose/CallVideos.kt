package io.github.chriexpe.papo.compose

import android.graphics.SurfaceTexture
import android.util.Log
import android.view.Surface
import com.papo.sdk.NativeVideo
import com.papo.sdk.generated.FfiCall
import com.papo.sdk.generated.FfiVideoDestination
import com.papo.sdk.generated.FfiVideoTarget
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The call's received pictures as the screens show them: which ones are on screen (the SDK receives
 * only those, as its video interest) and the surfaces they are drawn on. Each surface binds one
 * picture of one attempt, and gives its native window back before its texture goes. Pixels never
 * reach Kotlin. Main thread.
 */
internal class CallVideos(
    private val scope: CoroutineScope,
    private val running: (CallControlTarget) -> FfiCall?,
) {
    private val wanted = mutableMapOf<Any, Pair<CallControlTarget, Set<CallVideo>>>()
    private var interest: Pair<CallControlTarget, Set<CallVideo>>? = null
    private var withdrawal: Job? = null

    /** [owner] shows [videos] of [target]'s call; the SDK receives every picture someone shows. */
    fun want(owner: Any, target: CallControlTarget, videos: Set<CallVideo>) {
        wanted[owner] = target to videos
        // Once the frame is laid out: every tile of a new layout has said what it shows by then.
        scope.launch(Dispatchers.Main) { push(target) }
    }

    /**
     * [owner] no longer shows any picture. The SDK stops receiving it only after a moment: a layout
     * that changes (a turn of the phone, the call screen giving way to a card) shows the same
     * pictures again at once, and a dropped and renewed subscription would leave them dark.
     */
    fun unwant(owner: Any) {
        val target = wanted.remove(owner)?.first ?: return
        withdrawal?.cancel()
        withdrawal = scope.launch {
            delay(WITHDRAW_MS)
            push(target)
        }
    }

    /** The attempt ended: nothing is shown or received any more. */
    fun reset() {
        withdrawal?.cancel()
        wanted.clear()
        interest = null
    }

    private fun push(target: CallControlTarget) {
        val videos = wanted.values.filter { it.first == target }.flatMap { it.second }.toSet()
        if (interest == target to videos) return
        val call = running(target) ?: return
        interest = target to videos
        try {
            call.setVideoInterest(videos.map { FfiVideoTarget(it.userId, it.kind) })
        } catch (refused: Exception) {
            Log.w(TAG, "video interest refused: ${refused::class.simpleName}")
        }
    }

    /**
     * Draws [video] of [target]'s call on [texture] until [VideoAttachment.detach]. A picture whose
     * attempt is gone draws nothing.
     */
    fun attach(
        target: CallControlTarget,
        video: CallVideo,
        texture: SurfaceTexture,
    ): VideoAttachment {
        val surface = Surface(texture)
        val attachment = VideoAttachment(surface, texture)
        attachment.binding = scope.launch {
            val call = running(target) ?: return@launch
            try {
                attachment.destination = NativeVideo.bind(call, surface, video.userId, video.kind)
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (refused: Exception) {
                // The call ended or the SDK refused: the tile stays dark.
                Log.w(TAG, "video bind refused: ${refused::class.simpleName}")
            }
        }
        attachment.release = { destination ->
            scope.launch {
                destination?.let { NativeVideo.release(it) }
                surface.release()
                texture.release()
            }
        }
        return attachment
    }

    private companion object {
        const val TAG = "PapoCallVideo"

        /** How long a picture no surface shows is still received. */
        const val WITHDRAW_MS = 1_500L
    }
}

/** One picture drawn on one texture; [detach] gives the native window back, then the texture. */
internal class VideoAttachment(private val surface: Surface, private val texture: SurfaceTexture) {
    internal var binding: Job? = null
    internal var destination: FfiVideoDestination? = null
    internal var release: (FfiVideoDestination?) -> Unit = {}
    private var detached = false

    fun detach() {
        if (detached) return
        detached = true
        binding?.cancel()
        release(destination)
    }
}
