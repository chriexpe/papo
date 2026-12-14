package io.github.chriexpe.papo.compose

import java.io.ByteArrayInputStream
import org.junit.Assert.assertArrayEquals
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
}
