package io.github.chriexpe.papo.compose.ui.settings

import com.papo.sdk.generated.FfiCameraBackground
import java.io.ByteArrayInputStream
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CameraBackgroundTest {
    @Test
    fun a_local_image_must_fit_without_truncation() {
        val limit = 8 * 1024 * 1024
        val bytes = ByteArray(limit + 1) { it.toByte() }
        assertNull(readCameraImage(ByteArrayInputStream(bytes)))
        assertNull(readCameraImage(ByteArrayInputStream(bytes, 0, 0)))
        assertArrayEquals(
            bytes.copyOf(limit),
            readCameraImage(ByteArrayInputStream(bytes, 0, limit)),
        )
    }

    @Test
    fun the_tile_ticked_is_the_one_the_sdk_says_is_chosen() {
        assertEquals(BackgroundChoice.Blur, chosenOf(FfiCameraBackground.BLUR, null))
        assertEquals(BackgroundChoice.Hills, chosenOf(FfiCameraBackground.HILLS, null))
        assertEquals(
            BackgroundChoice.Saved("abc"),
            chosenOf(FfiCameraBackground.CUSTOM, "abc"),
        )
        // An image the SDK can't name (an empty one) ticks nothing.
        assertEquals(null, chosenOf(FfiCameraBackground.CUSTOM, null))
    }
}
