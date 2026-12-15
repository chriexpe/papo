package io.github.chriexpe.papo.compose.call

import android.graphics.SurfaceTexture
import android.util.Log
import android.view.Surface
import androidx.compose.runtime.mutableStateMapOf
import com.papo.sdk.NativeVideo
import com.papo.sdk.generated.FfiCall
import com.papo.sdk.generated.FfiVideoDestination
import com.papo.sdk.generated.FfiVideoTarget
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch

/**
 * The call's pictures as the screens show them: which received ones are on screen (the SDK receives
 * only those, as its video interest), your own camera's preview, and the surfaces they are drawn
 * on. Each surface binds one picture of one attempt, reports its shown size, and gives its native
 * window back before its texture goes. Pixels never reach Kotlin. Main thread.
 */
internal class CallVideos(
    private val scope: CoroutineScope,
    private val running: (CallControlTarget) -> FfiCall?,
) {
    private val wanted = mutableMapOf<Any, Pair<CallControlTarget, Set<CallVideo>>>()
    private var interest: Pair<CallControlTarget, Set<CallVideo>>? = null
    private var withdrawal: Job? = null
    private val attached = mutableSetOf<VideoAttachment>()
    // Each picture's shape (width / height) once its frames have said it, kept across rebinds so a
    // tile doesn't jump back to square while its picture binds again.
    private val shapes = mutableStateMapOf<CallVideo, Float>()

    /** [video]'s shape, width / height, once a frame of it has been shown; none until then. */
    fun shapeOf(video: CallVideo): Float? = shapes[video]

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
        shapes.clear()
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
     * Draws [video] of [target]'s call on [texture] until [VideoAttachment.detach]. Before the
     * attempt's handle is there (the SDK may publish the call a moment before it), the picture
     * waits and binds once [callArrived]; a picture whose attempt is gone draws nothing.
     */
    fun attach(
        target: CallControlTarget,
        video: CallVideo,
        texture: SurfaceTexture,
        local: Boolean,
    ): VideoAttachment {
        val attachment = VideoAttachment(target, video, Surface(texture), texture, local)
        attached += attachment
        bind(attachment)
        return attachment
    }

    /** [target]'s handle came: its interest is pushed and its waiting pictures bound. */
    fun callArrived(target: CallControlTarget) {
        push(target)
        attached.filter { it.target == target && it.waiting }.forEach(::bind)
    }

    private fun bind(attachment: VideoAttachment) {
        val call = running(attachment.target)
        attachment.waiting = call == null
        if (call == null) return
        attachment.binding = scope.launch {
            try {
                val destination =
                    if (attachment.local)
                        NativeVideo.bindLocalPreview(
                            call,
                            attachment.surface,
                            attachment.video.userId,
                        )
                    else
                        NativeVideo.bind(
                            call,
                            attachment.surface,
                            attachment.video.userId,
                            attachment.video.kind,
                        )
                attachment.destination = destination
                // The picture's real shape, once its first frame is drawn and on each change; until
                // then the tile keeps the shape it had, so a rebind doesn't make the layout jump.
                NativeVideo.shownSize(destination).filterNotNull().collect { size ->
                    if (size.width > 0 && size.height > 0)
                        shapes[attachment.video] = size.width.toFloat() / size.height
                }
            } catch (cancellation: CancellationException) {
                // Detached: a bind cut short released what it had made; a picture already bound
                // (its destination set) is released by detach.
                throw cancellation
            } catch (refused: Exception) {
                // The call ended or the SDK refused: the tile stays dark.
                Log.w(TAG, "video bind refused: ${refused::class.simpleName}")
            }
        }
    }

    /**
     * Ends [attachment]: a bind still running is cancelled and awaited, then the native window is
     * given back, and only then the surface and its texture.
     */
    fun detach(attachment: VideoAttachment) {
        if (!attached.remove(attachment)) return
        scope.launch {
            attachment.binding?.cancelAndJoin()
            attachment.destination?.let { NativeVideo.release(it) }
            attachment.surface.release()
            attachment.texture.release()
        }
    }

    private companion object {
        const val TAG = "PapoCallVideo"

        /** How long a picture no surface shows is still received. */
        const val WITHDRAW_MS = 1_500L
    }
}

/**
 * One picture of one attempt drawn on one texture, from [CallVideos.attach] to its detach: a
 * received one, or your own camera's preview when [local].
 */
internal class VideoAttachment(
    val target: CallControlTarget,
    val video: CallVideo,
    val surface: Surface,
    val texture: SurfaceTexture,
    val local: Boolean,
) {
    internal var binding: Job? = null
    internal var destination: FfiVideoDestination? = null

    /** Attached before the attempt's handle: bound once it comes. */
    internal var waiting = false
}
