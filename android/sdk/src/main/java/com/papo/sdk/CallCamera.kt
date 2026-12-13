package com.papo.sdk

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.params.OutputConfiguration
import android.hardware.camera2.params.SessionConfiguration
import android.hardware.display.DisplayManager
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.util.Range
import android.util.Size
import android.view.Display
import java.nio.ByteBuffer
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executor
import java.util.concurrent.TimeUnit

/**
 * The phone's camera for calls, on Camera2 (Christian, 2026-12-13): the host the native call
 * engine's camera source (`papocamerasrc`) asks to open, start, stop and close the front or back
 * camera, each open under a token of its own. Frames go back to native code as `YUV_420_888`
 * planes, which it turns upright by the rotation [open] gives; a lost camera goes back as a
 * failure, busy when another app took it. A turn of the screen goes to native code (the camera
 * selection changes) and to [onTurned], so the call reopens its camera upright.
 *
 * Owns the Camera2 devices, their sessions and readers, and its thread; the permission is the app's
 * to ask for (without it the camera is unavailable). One per process, made by [NativeVideo]. Its
 * methods are called from native threads and wait on its own thread, never on the caller's.
 */
class CallCamera internal constructor(context: Context, private val onTurned: () -> Unit) {
    private val context = context.applicationContext
    private val manager = this.context.getSystemService(CameraManager::class.java)
    private val displays = this.context.getSystemService(DisplayManager::class.java)
    private val thread = HandlerThread("papo-call-camera").apply { start() }
    private val handler = Handler(thread.looper)
    private val executor = Executor { handler.post(it) }
    private val opened = ConcurrentHashMap<Long, Opened>()
    @Volatile private var rotation = displayRotation()

    /**
     * One open camera: its device and reader, the session while it captures, and [closed], let go
     * once the device reports it closed.
     */
    private class Opened(
        val device: CameraDevice,
        val reader: ImageReader,
        val rate: Range<Int>?,
        val closed: CountDownLatch,
    ) {
        @Volatile var session: CameraCaptureSession? = null
        @Volatile var running = false
    }

    init {
        displays.registerDisplayListener(
            object : DisplayManager.DisplayListener {
                override fun onDisplayAdded(displayId: Int) = Unit

                override fun onDisplayRemoved(displayId: Int) = Unit

                override fun onDisplayChanged(displayId: Int) {
                    if (displayId != Display.DEFAULT_DISPLAY) return
                    val now = displayRotation()
                    if (now == rotation) return
                    rotation = now
                    nativeTurned()
                    onTurned()
                }
            },
            handler,
        )
    }

    /**
     * Opens the front or back camera for [token] and waits for it, [OPEN_WAIT_MS] at most. Returns
     * `[OPENED, width, height, rotation]` (the size it delivers and the clockwise turn that stands
     * its frames upright), or `[BUSY]` or `[UNAVAILABLE]` first.
     */
    fun open(token: Long, front: Boolean): IntArray {
        if (
            context.checkSelfPermission(Manifest.permission.CAMERA) !=
                PackageManager.PERMISSION_GRANTED
        )
            return answer(UNAVAILABLE)
        val id = cameraFacing(front) ?: return answer(UNAVAILABLE)
        val characteristics = manager.getCameraCharacteristics(id)
        val size = captureSize(characteristics) ?: return answer(UNAVAILABLE)
        val reader = ImageReader.newInstance(size.width, size.height, ImageFormat.YUV_420_888, 3)
        val waiting = Opening()
        try {
            manager.openCamera(id, executor, waiting.callback(token))
        } catch (failure: CameraAccessException) {
            reader.close()
            return answer(if (failure.reason in BUSY_REASONS) BUSY else UNAVAILABLE)
        } catch (_: SecurityException) {
            reader.close()
            return answer(UNAVAILABLE)
        }
        val status =
            waiting.await(token) { device ->
                opened[token] = Opened(device, reader, frameRate(characteristics), waiting.closed)
            }
        if (status != OPENED) {
            reader.close()
            return answer(status)
        }
        reader.setOnImageAvailableListener({ frame(token, it) }, handler)
        return intArrayOf(OPENED, size.width, size.height, turn(characteristics, front))
    }

    /** Starts [token]'s frames; false when its session can't be made. */
    fun start(token: Long): Boolean {
        val open = opened[token] ?: return false
        val configured = CountDownLatch(1)
        var made: CameraCaptureSession? = null
        val state =
            object : CameraCaptureSession.StateCallback() {
                override fun onConfigured(session: CameraCaptureSession) {
                    made = session
                    configured.countDown()
                }

                override fun onConfigureFailed(session: CameraCaptureSession) {
                    configured.countDown()
                }
            }
        try {
            open.device.createCaptureSession(
                SessionConfiguration(
                    SessionConfiguration.SESSION_REGULAR,
                    listOf(OutputConfiguration(open.reader.surface)),
                    executor,
                    state,
                )
            )
            if (!configured.await(OPEN_WAIT_MS, TimeUnit.MILLISECONDS)) return false
            val session = made ?: return false
            val request =
                open.device.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
                    addTarget(open.reader.surface)
                    open.rate?.let { set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, it) }
                }
            open.session = session
            open.running = true
            session.setRepeatingRequest(request.build(), null, handler)
            return true
        } catch (_: CameraAccessException) {
            return false
        } catch (_: IllegalStateException) {
            // The device closed meanwhile.
            return false
        }
    }

    /** Stops [token]'s frames; the device stays open. */
    fun stop(token: Long) {
        val open = opened[token] ?: return
        open.running = false
        open.session?.let { session -> runCatching { session.close() } }
        open.session = null
    }

    /**
     * Closes [token]'s camera; when [wait], until it is let go ([CLOSE_WAIT_MS] at most). Not
     * waiting is for a close from this camera's own thread, which reports it.
     */
    fun close(token: Long, wait: Boolean) {
        val open = opened.remove(token) ?: return
        open.running = false
        runCatching { open.session?.close() }
        open.device.close()
        if (wait) open.closed.await(CLOSE_WAIT_MS, TimeUnit.MILLISECONDS)
        // The reader goes once no frame of it can be handed over any more.
        handler.post { open.reader.close() }
    }

    /** Hands [reader]'s newest frame to native code while [token]'s camera captures. */
    private fun frame(token: Long, reader: ImageReader) {
        val image = runCatching { reader.acquireLatestImage() }.getOrNull() ?: return
        try {
            if (opened[token]?.running != true) return
            val planes = image.planes
            nativeFrame(
                token,
                planes[0].buffer,
                planes[1].buffer,
                planes[2].buffer,
                planes[0].rowStride,
                planes[1].rowStride,
                planes[1].pixelStride,
                image.width,
                image.height,
            )
        } finally {
            image.close()
        }
    }

    /**
     * One open in progress: what the device's callback reports before and after it opened. Its
     * state moves under its own lock: opened, given up on (too long), lost, or handed over to
     * [opened] — so a device that opens late is closed, and a loss before the hand-over refuses the
     * open instead of handing over a closed device.
     */
    private inner class Opening {
        private val done = CountDownLatch(1)
        /** Let go once the device reports it closed, however it came to close. */
        val closed = CountDownLatch(1)
        private var device: CameraDevice? = null
        private var abandoned = false
        private var handedOver = false
        /** Why the open is refused, once it is. */
        private var refusal: Int? = null

        fun callback(token: Long) =
            object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    val kept =
                        synchronized(this@Opening) {
                            if (!abandoned) device = camera
                            !abandoned
                        }
                    // Given up on already: nobody will hand this device over.
                    if (!kept) camera.close()
                    done.countDown()
                }

                override fun onDisconnected(camera: CameraDevice) {
                    // Another app took the camera, before or after it opened.
                    lost(token, camera, busy = true)
                }

                override fun onError(camera: CameraDevice, error: Int) {
                    lost(token, camera, busy = error in BUSY_ERRORS)
                }

                override fun onClosed(camera: CameraDevice) {
                    closed.countDown()
                }
            }

        /**
         * The camera was lost: before the hand-over it refuses the open, after it the call hears.
         */
        private fun lost(token: Long, camera: CameraDevice, busy: Boolean) {
            val after =
                synchronized(this) {
                    if (!handedOver) refusal = refusal ?: if (busy) BUSY else UNAVAILABLE
                    handedOver
                }
            if (after) {
                opened[token]?.running = false
                nativeFailed(token, busy)
            }
            camera.close()
            done.countDown()
        }

        /**
         * The opened device, handed over to [opened] as [token]'s by [handOver]; or the refusal
         * when it was lost, refused, or took too long (then given up on and closed).
         */
        fun await(token: Long, handOver: (CameraDevice) -> Unit): Int {
            val arrived = done.await(OPEN_WAIT_MS, TimeUnit.MILLISECONDS)
            synchronized(this) {
                val opened = device
                if (!arrived || opened == null || refusal != null) {
                    abandoned = true
                    opened?.close()
                    return refusal ?: UNAVAILABLE
                }
                handOver(opened)
                handedOver = true
                return OPENED
            }
        }
    }

    /** The first front or back camera; external ones are left out. */
    private fun cameraFacing(front: Boolean): String? {
        val wanted =
            if (front) CameraCharacteristics.LENS_FACING_FRONT
            else CameraCharacteristics.LENS_FACING_BACK
        return runCatching {
            manager.cameraIdList.firstOrNull {
                manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) ==
                    wanted
            }
        }
            .getOrNull()
    }

    /**
     * The size frames are taken at: the largest the camera delivers at 30 a second within the
     * call's largest send size (1280 × 720 in area), the smallest it has otherwise.
     */
    private fun captureSize(characteristics: CameraCharacteristics): Size? {
        val map =
            characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
                ?: return null
        val sizes =
            map.getOutputSizes(ImageFormat.YUV_420_888)
                ?.filter { it.width % 2 == 0 && it.height % 2 == 0 }
                .orEmpty()
        val fast = sizes.filter {
            map.getOutputMinFrameDuration(ImageFormat.YUV_420_888, it) <= FRAME_NS
        }
        return fast
            .filter { it.width.toLong() * it.height <= LARGEST_AREA }
            .maxByOrNull { it.width.toLong() * it.height }
            ?: sizes.minByOrNull { it.width.toLong() * it.height }
    }

    /** The steadiest range up to 30 a second the camera offers: [30, 30] when it has it. */
    private fun frameRate(characteristics: CameraCharacteristics): Range<Int>? =
        characteristics
            .get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            ?.filter { it.upper == FRAMES_PER_SECOND }
            ?.maxByOrNull { it.lower }

    /**
     * The clockwise turn that stands the camera's frames upright on the screen as it is turned now:
     * the sensor's orientation less the screen's for a back camera, plus it for a front one (whose
     * frames are not mirrored, so others see the person as they are).
     */
    private fun turn(characteristics: CameraCharacteristics, front: Boolean): Int {
        val sensor = characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
        val screen = rotation * 90
        return if (front) (sensor + screen) % 360 else (sensor - screen + 360) % 360
    }

    /** The default display's rotation, in quarter turns. */
    private fun displayRotation(): Int = displays.getDisplay(Display.DEFAULT_DISPLAY)?.rotation ?: 0

    private fun answer(status: Int) = intArrayOf(status, 0, 0, 0)

    private external fun nativeFrame(
        token: Long,
        y: ByteBuffer,
        u: ByteBuffer,
        v: ByteBuffer,
        yRowStride: Int,
        uvRowStride: Int,
        uvPixelStride: Int,
        width: Int,
        height: Int,
    )

    private external fun nativeFailed(token: Long, busy: Boolean)

    private external fun nativeTurned()

    private companion object {
        /** [open]'s answers, as native code reads them. */
        const val OPENED = 0
        const val BUSY = 1
        const val UNAVAILABLE = 2

        const val OPEN_WAIT_MS = 5_000L
        const val CLOSE_WAIT_MS = 3_000L
        const val FRAMES_PER_SECOND = 30
        const val FRAME_NS = 1_000_000_000L / FRAMES_PER_SECOND + 1
        const val LARGEST_AREA = 1280L * 720

        val BUSY_REASONS =
            setOf(CameraAccessException.CAMERA_IN_USE, CameraAccessException.MAX_CAMERAS_IN_USE)
        val BUSY_ERRORS =
            setOf(
                CameraDevice.StateCallback.ERROR_CAMERA_IN_USE,
                CameraDevice.StateCallback.ERROR_MAX_CAMERAS_IN_USE,
            )
    }
}
