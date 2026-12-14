package com.papo.sdk

import android.content.Context
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.view.WindowManager
import com.papo.sdk.generated.FfiConverterTypeFfiScreenSource
import com.papo.sdk.generated.FfiScreenSource
import java.nio.ByteBuffer
import java.util.concurrent.FutureTask
import java.util.concurrent.atomic.AtomicLong

/**
 * The phone's screen for calls, captured through a [MediaProjection] the app was given: a virtual
 * display mirrors the screen (or the one app the person chose) into an [ImageReader], and frames go
 * to native code as `RGBA_8888`, at most 30 a second, where papo-call sends them as the call's
 * screen share. The display takes the screen's shape, at most 1920 × 1080 either way up (papo-call's
 * own limit, so nothing larger is copied), and on Android 14 and later a new size when what it
 * captures changes (a turn, another app).
 *
 * Owns the projection from [share] on, its virtual display, its reader and its thread, which every
 * one of them is touched on; consent and the foreground service the projection needs are the app's.
 * It ends when nobody holds its screen any more (the share stopped, the call ended), or when the
 * system ends the projection (its stop chip, the screen locked, another app's projection);
 * [onEnded] hears either, once.
 */
class CallScreenCapture
private constructor(
    context: Context,
    private val projection: MediaProjection,
    private val onEnded: (bySystem: Boolean) -> Unit,
) {
    private val token = NEXT_TOKEN.getAndIncrement()
    private val windows = context.getSystemService(WindowManager::class.java)
    private val density = context.resources.configuration.densityDpi
    private val thread = HandlerThread("papo-call-screen").apply { start() }
    private val handler = Handler(thread.looper)
    // Touched on the capture thread only.
    private var reader: ImageReader? = null
    private var display: VirtualDisplay? = null
    private var ended = false
    private var lastPushedMs = 0L
    private var pullPending = false

    private val stops =
        object : MediaProjection.Callback() {
            override fun onStop() {
                end(bySystem = true)
            }

            override fun onCapturedContentResize(width: Int, height: Int) {
                if (!ended) resize(width, height)
            }
        }

    companion object {
        private val NEXT_TOKEN = AtomicLong(1)

        /** The longer and shorter sides captured at most: papo-call's largest screen. */
        private const val LONG_SIDE_PX = 1920
        private const val SHORT_SIDE_PX = 1080

        /** The least time between two frames pushed: the call sends 30 a second at most. */
        private const val FRAME_GAP_MS = 1_000L / 30

        /**
         * Starts capturing what [projection] shows and returns it as a screen for one call
         * (`FfiCall.startScreenShare`), which the caller owns until then. [onEnded] runs once on
         * the capture's thread when the capture ends: `bySystem` when the system ended the
         * projection, so the call should stop sharing too; otherwise nobody held the screen any
         * more, or it couldn't start. The app must already hold a `mediaProjection` foreground
         * service; the projection is this capture's from here on, and stopped with it.
         */
        fun share(
            context: Context,
            projection: MediaProjection,
            onEnded: (bySystem: Boolean) -> Unit,
        ): FfiScreenSource {
            val capture = CallScreenCapture(context, projection, onEnded)
            val handle = FutureTask { capture.start() }
            capture.handler.post(handle)
            return FfiConverterTypeFfiScreenSource.lift(handle.get())
        }
    }

    /**
     * Opens the capture and returns its screen's native handle. Capture thread: the projection's
     * callbacks land there from the moment they are registered.
     */
    private fun start(): Long {
        var handle: Long? = null
        try {
            // Native code takes frames under the token before the display sends the first one.
            handle = nativeCreate(token)
            // Android asks for the callback before the projection's display is made.
            projection.registerCallback(stops, handler)
            val bounds = windows.maximumWindowMetrics.bounds
            val (width, height) = fitted(bounds.width(), bounds.height())
            val made = newReader(width, height)
            reader = made
            display =
                checkNotNull(
                    projection.createVirtualDisplay(
                        "papo-call-screen",
                        width,
                        height,
                        density,
                        DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                        made.surface,
                        null,
                        handler,
                    )
                ) {
                    "no virtual display"
                }
            return handle
        } catch (failure: Exception) {
            // The screen made already is let go of, so native code forgets it.
            handle?.let { made ->
                FfiConverterTypeFfiScreenSource.lift(made).use { it.release() }
            }
            end(bySystem = false)
            throw failure
        }
    }

    /** Called by native code, on any thread, once nobody holds the screen; never waits. */
    @Suppress("unused")
    private fun released() {
        handler.post { end(bySystem = false) }
    }

    /** Ends the capture, once, and says so, whatever the teardown throws. Capture thread. */
    private fun end(bySystem: Boolean) {
        if (ended) return
        ended = true
        try {
            projection.unregisterCallback(stops)
            display?.release()
            display = null
            reader?.close()
            reader = null
            projection.stop()
        } finally {
            thread.quitSafely()
            onEnded(bySystem)
        }
    }

    /** What is captured changed size: the display and its reader follow. Capture thread. */
    private fun resize(contentWidth: Int, contentHeight: Int) {
        val shown = display ?: return
        val (width, height) = fitted(contentWidth, contentHeight)
        val old = reader
        if (old != null && old.width == width && old.height == height) return
        val made = newReader(width, height)
        shown.resize(width, height, density)
        shown.surface = made.surface
        reader = made
        old?.close()
    }

    private fun newReader(width: Int, height: Int): ImageReader =
        ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2).apply {
            setOnImageAvailableListener({ framed() }, handler)
        }

    /**
     * A frame is ready. Taken now when the last push was long enough ago; otherwise taken once it
     * is, as the newest then, so a fast screen costs no more than the call sends and the last
     * change of a screen that goes still is never lost. Capture thread.
     */
    private fun framed() {
        if (pullPending) return
        val wait = lastPushedMs + FRAME_GAP_MS - SystemClock.uptimeMillis()
        if (wait <= 0) {
            pull()
            return
        }
        pullPending = true
        handler.postDelayed(
            {
                pullPending = false
                pull()
            },
            wait,
        )
    }

    /** Hands the reader's newest frame to native code. Capture thread. */
    private fun pull() {
        val from = reader ?: return
        val image = runCatching { from.acquireLatestImage() }.getOrNull() ?: return
        try {
            if (ended) return
            val plane = image.planes[0]
            nativeFrame(token, plane.buffer, plane.rowStride, image.width, image.height)
            lastPushedMs = SystemClock.uptimeMillis()
        } finally {
            image.close()
        }
    }

    /** [width] × [height] scaled down to fit the capture's largest, its shape kept, even sides. */
    private fun fitted(width: Int, height: Int): Pair<Int, Int> {
        val (long, short) = if (height > width) height to width else width to height
        val scale = minOf(1.0, LONG_SIDE_PX.toDouble() / long, SHORT_SIDE_PX.toDouble() / short)
        fun even(side: Int) = ((side * scale).toInt() / 2 * 2).coerceAtLeast(2)
        return even(width) to even(height)
    }

    private external fun nativeCreate(token: Long): Long

    private external fun nativeFrame(
        token: Long,
        pixels: ByteBuffer,
        rowStride: Int,
        width: Int,
        height: Int,
    )
}
