package com.papo.sdk

import android.Manifest
import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.display.DisplayManager
import android.view.Display
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.papo.sdk.generated.ffiClientConfig
import java.io.File
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The call camera on the device: the real Camera2 host ([CallCamera], installed by
 * [NativeVideo.openClient]) feeding the real `papocamerasrc`. Each camera opens, delivers frames at
 * the size it declared, upright for the screen, and lets the device go when closed, so the other
 * facing (or the same one again) opens at once.
 */
@RunWith(AndroidJUnit4::class)
class NativeCameraBoundaryTest {
    private val context: Context = InstrumentationRegistry.getInstrumentation().targetContext

    @Before
    fun nativeImageWithCameraHost(): Unit = runBlocking {
        InstrumentationRegistry.getInstrumentation()
            .uiAutomation
            .grantRuntimePermission(context.packageName, Manifest.permission.CAMERA)
        val root = File(context.cacheDir, "camera-bootstrap-${UUID.randomUUID()}")
        try {
            NativeVideo.openClient(context, ffiClientConfig(root.absolutePath)).shutdown()
        } finally {
            withContext(NonCancellable + Dispatchers.IO) { root.deleteRecursively() }
        }
    }

    @Test(timeout = 60000)
    fun eachCameraDeliversUprightFramesAndLetsTheDeviceGo(): Unit = runBlocking {
        val facings = listOf(false, true).filter { hasCamera(front = it) }
        assumeTrue("the device has a camera", facings.isNotEmpty())
        // Each facing, then the first again at once: a closed camera was let go.
        for (front in facings + facings.first()) {
            val run = NativeCameraProof.capture(front, RUN_MS)
            val which = if (front) "front" else "back"
            assertEquals("$which camera opened", NativeCameraProof.CAPTURED, run.status)
            assertTrue("$which camera frames flowed (${run.frames})", run.frames >= MIN_FRAMES)
            assertTrue("$which size is even", run.width % 2 == 0 && run.height % 2 == 0)
            assertEquals(
                "$which frames upright for the screen (${run.width}×${run.height})",
                uprightIsPortrait(front),
                run.height > run.width,
            )
        }
    }

    private fun hasCamera(front: Boolean): Boolean {
        val manager = context.getSystemService(CameraManager::class.java)
        val wanted =
            if (front) CameraCharacteristics.LENS_FACING_FRONT
            else CameraCharacteristics.LENS_FACING_BACK
        return manager.cameraIdList.any {
            manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) == wanted
        }
    }

    /**
     * Whether upright frames are taller than wide now: when the sensor's landscape frames need a
     * quarter turn on the screen as it is turned.
     */
    private fun uprightIsPortrait(front: Boolean): Boolean {
        val manager = context.getSystemService(CameraManager::class.java)
        val wanted =
            if (front) CameraCharacteristics.LENS_FACING_FRONT
            else CameraCharacteristics.LENS_FACING_BACK
        val id =
            manager.cameraIdList.first {
                manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) ==
                    wanted
            }
        val sensor =
            manager.getCameraCharacteristics(id).get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
        val screen =
            (context
                .getSystemService(DisplayManager::class.java)
                .getDisplay(Display.DEFAULT_DISPLAY)
                ?.rotation ?: 0) * 90
        return (sensor + screen) % 180 == 90
    }

    private companion object {
        const val RUN_MS = 3_000L
        /** Fewer than a third of what 30 a second would give over [RUN_MS]: a slow emulator. */
        const val MIN_FRAMES = 20
    }
}
