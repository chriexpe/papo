package com.papo.sdk

import android.content.Context
import android.view.Surface
import com.papo.sdk.generated.FfiCall
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiClientConfig
import com.papo.sdk.generated.FfiConverterTypeFfiCall
import com.papo.sdk.generated.FfiConverterTypeFfiNativeServices
import com.papo.sdk.generated.FfiConverterTypeFfiVideoDestination
import com.papo.sdk.generated.FfiNativeServices
import com.papo.sdk.generated.FfiVideoDestination
import com.papo.sdk.generated.FfiVideoKind
import java.util.Collections
import java.util.WeakHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.BufferOverflow.DROP_OLDEST
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.withContext

/**
 * Narrow JNI ownership bridge in the same final image as generated SDK bindings and papo-call.
 * Pixel buffers never cross UniFFI. Android surfaces, the call camera's Camera2 host
 * ([CallCamera]), permissions, audio focus and UI remain native.
 */
object NativeVideo {
    private val nativeLibrary by lazy {
        System.loadLibrary("papo_sdk_android")
    }

    private val turns =
        MutableSharedFlow<Unit>(extraBufferCapacity = 1, onBufferOverflow = DROP_OLDEST)

    /** The process's one camera host, handed to native code on the first [openClient]. */
    @Volatile private var camera: CallCamera? = null

    /**
     * The screen turned: a camera open in a call is no longer upright. The call's owner calls
     * `FfiCall.devicesChanged()` on each, and the engine reopens its camera the right way up.
     */
    val cameraTurns: SharedFlow<Unit> = turns.asSharedFlow()

    private fun cameraOf(context: Context): CallCamera =
        camera
            ?: synchronized(this) {
                camera ?: CallCamera(context) { turns.tryEmit(Unit) }.also { camera = it }
            }

    /** Creates the real SDK with one shared native call/recorder factory. Local readiness only. */
    suspend fun openClient(context: Context, config: FfiClientConfig): AndroidSdkClient {
        var services: FfiNativeServices? = null
        try {
            withContext(Dispatchers.IO) {
                nativeLibrary
                nativeInitialize(cameraOf(context))
                services = FfiConverterTypeFfiNativeServices.lift(nativeServices())
            }
            currentCoroutineContext().ensureActive()
            return AndroidSdkClient.open(context, config) { settings, store ->
                FfiClient.openWithNative(settings, store, checkNotNull(services))
            }
        } finally {
            // This wrapper only holds unopened configuration ports. Closing it is synchronous;
            // suspending here could discard an already returned client on prompt cancellation.
            services?.close()
        }
    }

    /**
     * Binds a real Surface to this exact call attempt and publisher. The caller owns the Surface;
     * the returned destination owns its native window reference and must be released on detach.
     * [shownSize] tells the size of the picture it shows.
     */
    suspend fun bind(
        call: FfiCall,
        surface: Surface,
        userId: String,
        kind: FfiVideoKind,
    ): FfiVideoDestination =
        create(call, surface, userId, kind) { call.bindVideo(userId, kind, it) }

    /**
     * Binds a real Surface as this call attempt's own camera preview ([userId] is the signed-in
     * account's), from the capture the call already has. Owned and released as [bind]'s.
     */
    suspend fun bindLocalPreview(
        call: FfiCall,
        surface: Surface,
        userId: String,
    ): FfiVideoDestination =
        create(call, surface, userId, FfiVideoKind.CAMERA) { call.bindLocalPreview(it) }

    /**
     * A destination for Test camera's preview in [surface], outside any call: hand it to
     * `FfiDeviceTests.testCamera`, which revokes it when the test ends. Owned and released as
     * [bind]'s.
     */
    suspend fun bindTestPreview(surface: Surface): FfiVideoDestination {
        var destination: FfiVideoDestination? = null
        try {
            withContext(Dispatchers.IO) {
                nativeLibrary
                val sink = PictureSizeSink()
                val made =
                    FfiConverterTypeFfiVideoDestination.lift(
                        nativeCreatePreviewDestination(surface, sink)
                    )
                destination = made
                sizes[made] = sink
            }
            currentCoroutineContext().ensureActive()
            return checkNotNull(destination)
        } catch (failure: Throwable) {
            destination?.let { release(it) }
            throw failure
        }
    }

    /**
     * The size of the picture [destination] shows, in pixels, upright: none until its first frame,
     * then each new size (a turn, a new resolution). A destination not made here has none.
     */
    fun shownSize(destination: FfiVideoDestination): StateFlow<VideoSize?> =
        sizes[destination]?.size ?: MutableStateFlow(null)

    /** Each destination's sizes, while it is held. */
    private val sizes =
        Collections.synchronizedMap(WeakHashMap<FfiVideoDestination, PictureSizeSink>())

    /** Makes the native destination for [surface] and hands it to [attach] (its binding). */
    private suspend fun create(
        call: FfiCall,
        surface: Surface,
        userId: String,
        kind: FfiVideoKind,
        attach: (FfiVideoDestination) -> Unit,
    ): FfiVideoDestination {
        var destination: FfiVideoDestination? = null
        try {
            withContext(Dispatchers.IO) {
                nativeLibrary
                val sink = PictureSizeSink()
                // UniFFI 0.32.2's generated call guard makes the clone indivisible from close.
                // JNI consumes that owned clone before validating any other input. If JVM symbol
                // resolution fails before entering JNI, recover and free only that unused clone.
                val handle = call.callWithHandle { cloned ->
                    try {
                        nativeCreateDestination(
                            cloned,
                            surface,
                            userId,
                            kind == FfiVideoKind.SCREEN,
                            sink,
                        )
                    } catch (failure: UnsatisfiedLinkError) {
                        FfiConverterTypeFfiCall.lift(cloned).close()
                        throw failure
                    }
                }
                val made = FfiConverterTypeFfiVideoDestination.lift(handle)
                destination = made
                sizes[made] = sink
                attach(made)
            }
            currentCoroutineContext().ensureActive()
            return checkNotNull(destination)
        } catch (failure: Throwable) {
            destination?.let { release(it) }
            throw failure
        }
    }

    /**
     * Revokes only this Surface and waits for actual native window release. An old view's detach
     * cannot unbind a newer destination for the same publisher. A noncooperative native writer
     * keeps this await pending; cancellation/deadlines are never reported as successful native
     * drain.
     */
    suspend fun release(destination: FfiVideoDestination) {
        withContext(NonCancellable + Dispatchers.IO) {
            destination.release()
            try {
                destination.waitReleased()
            } finally {
                destination.close()
            }
        }
    }

    @JvmStatic private external fun nativeInitialize(camera: CallCamera)

    @JvmStatic private external fun nativeServices(): Long

    @JvmStatic
    private external fun nativeCreateDestination(
        callHandle: Long,
        surface: Surface,
        userId: String,
        screen: Boolean,
        sizes: PictureSizeSink,
    ): Long

    @JvmStatic
    private external fun nativeCreatePreviewDestination(
        surface: Surface,
        sizes: PictureSizeSink,
    ): Long
}
