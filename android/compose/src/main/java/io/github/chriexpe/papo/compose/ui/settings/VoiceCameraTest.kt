// Voice and video's preview of what others see (papo-compose-design §7.7, after docs/design.md
// §17.9): your camera only while Test camera runs, through the SDK's device tests, with the camera
// background applied; during a call whose camera is on, the call's own preview instead. The camera
// opens only while the test runs and closes with Stop the test or when the page goes.

package io.github.chriexpe.papo.compose.ui.settings

import android.Manifest
import android.graphics.SurfaceTexture
import android.view.Surface
import android.view.TextureView
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.viewinterop.AndroidView
import com.papo.sdk.NativeVideo
import com.papo.sdk.generated.FfiCameraTest
import com.papo.sdk.generated.FfiCameraTestEnd
import com.papo.sdk.generated.FfiDeviceTests
import com.papo.sdk.generated.FfiVideoDestination
import com.papo.sdk.generated.FfiVideoKind
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallVideo
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.call.CallPicture
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The preview's shape until the first picture says its own: a front camera held upright. */
private const val PREVIEW_ASPECT = 3f / 4f

/**
 * What others see (docs/design.md §17.9): your camera only while Test camera runs, else nothing but
 * the card. During a call whose camera is on, the call's own preview shows instead ([call]), one
 * capture for both, and the test is not offered.
 */
@Composable
internal fun CameraPreviewBlock(
    tests: FfiDeviceTests,
    call: CallImage?,
    onNotice: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val context = LocalContext.current
    var testing by remember { mutableStateOf(false) }
    var shape by remember { mutableStateOf<Float?>(null) }
    val you = call?.people?.firstOrNull { it.you }
    val callCamera = call != null && call.cameraOn && you != null
    // A call opening the camera ends the test: its own preview shows instead.
    LaunchedEffect(callCamera) { if (callCamera) testing = false }
    StopOnBackground { testing = false }
    val permission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) testing = true else onNotice(ui(R.string.call_camera_permission))
        }
    Column(
        Modifier.fillMaxWidth()
            .clip(rowShape())
            .background(colors.surfaceTile)
            .padding(look.spaceLg),
        verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(look.spaceXs)) {
            Text(
                ui(R.string.voice_camera_preview),
                style = look.type.bodyStrong,
                color = colors.textPrimary,
            )
            Text(
                ui(R.string.voice_camera_preview_sub),
                style = look.type.caption,
                color = colors.textMuted,
            )
        }
        if (callCamera || testing)
            Box(
                Modifier.fillMaxWidth(0.6f)
                    .aspectRatio(shape ?: PREVIEW_ASPECT)
                    .clip(RoundedCornerShape(look.radiusCard))
                    .background(colors.well)
                    .testTag("voice-camera-preview")
            ) {
                if (callCamera && call != null && you != null)
                    CallPicture(call, CallVideo(you.userId, FfiVideoKind.CAMERA))
                else
                    TestCameraSurface(tests, onShape = { shape = it }) { end ->
                        testing = false
                        when (end) {
                            FfiCameraTestEnd.BUSY -> onNotice(ui(R.string.call_camera_busy))
                            FfiCameraTestEnd.UNAVAILABLE ->
                                onNotice(ui(R.string.call_camera_failed))
                            // A call opened the camera: its preview takes over above.
                            FfiCameraTestEnd.CALL_TOOK_IT -> Unit
                        }
                    }
            }
        if (!callCamera)
            RowButton(
                ui(if (testing) R.string.voice_stop_test else R.string.voice_test_camera),
                Modifier.testTag("voice-test-camera"),
            ) {
                when {
                    testing -> testing = false
                    holds(context, Manifest.permission.CAMERA) -> testing = true
                    else -> permission.launch(Manifest.permission.CAMERA)
                }
            }
    }
}

/**
 * Test camera drawn natively on a texture while this is composed, mirrored as a mirror shows the
 * front camera (docs/design.md §17.2). [onEnded] hears why it ended by itself.
 */
@Composable
private fun TestCameraSurface(
    tests: FfiDeviceTests,
    onShape: (Float) -> Unit,
    onEnded: (FfiCameraTestEnd) -> Unit,
) {
    val scope = rememberCoroutineScope()
    AndroidView(
        factory = { context ->
            TextureView(context).apply {
                surfaceTextureListener =
                    object : TextureView.SurfaceTextureListener {
                        // The test of the texture showing now; each start owns what it made.
                        private var start: Job? = null

                        override fun onSurfaceTextureAvailable(
                            texture: SurfaceTexture,
                            width: Int,
                            height: Int,
                        ) {
                            val surface = Surface(texture)
                            start = scope.launch { runTest(tests, surface, onShape, onEnded) }
                        }

                        override fun onSurfaceTextureSizeChanged(
                            texture: SurfaceTexture,
                            width: Int,
                            height: Int,
                        ) = Unit

                        // False: the texture is released once the test let its window go.
                        override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
                            val ending = start
                            start = null
                            // The page's scope may already be gone: this release runs on its own.
                            MainScope().launch {
                                ending?.cancelAndJoin()
                                texture.release()
                            }
                            return false
                        }

                        override fun onSurfaceTextureUpdated(texture: SurfaceTexture) = Unit
                    }
            }
        },
        modifier = Modifier.fillMaxWidth().fillMaxHeight().graphicsLayer { scaleX = -1f },
    )
}

/**
 * One Test camera in [surface], from binding the preview to the test's end; whatever way it ends
 * (by itself, cut short, failed), it stops the test, gives the native window back and lets the
 * surface go, in that order.
 */
private suspend fun runTest(
    tests: FfiDeviceTests,
    surface: Surface,
    onShape: (Float) -> Unit,
    onEnded: (FfiCameraTestEnd) -> Unit,
) = coroutineScope {
    var destination: FfiVideoDestination? = null
    var test: FfiCameraTest? = null
    try {
        val bound = NativeVideo.bindTestPreview(surface)
        destination = bound
        val running = tests.testCamera(bound)
        test = running
        val sizes = launch {
            NativeVideo.shownSize(bound).filterNotNull().collect {
                if (it.width > 0 && it.height > 0) onShape(it.width.toFloat() / it.height)
            }
        }
        val end = running.waitEnded()
        sizes.cancel()
        end?.let(onEnded)
    } catch (cancellation: CancellationException) {
        throw cancellation
    } catch (_: Exception) {
        onEnded(FfiCameraTestEnd.UNAVAILABLE)
    } finally {
        withContext(NonCancellable) {
            runCatching {
                test?.stop()
                test?.close()
            }
            destination?.let { runCatching { NativeVideo.release(it) } }
            surface.release()
        }
    }
}
