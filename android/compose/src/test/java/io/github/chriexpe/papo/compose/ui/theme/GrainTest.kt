package io.github.chriexpe.papo.compose.ui.theme

import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class GrainTest {
    @Test
    fun the_noise_is_the_same_every_run_and_spread_over_its_range() {
        assertEquals(latticeValue(3, 4, 1), latticeValue(3, 4, 1), 0f)
        val values = grainNoise(GRAIN_TILE_PX)
        assertTrue("deterministic", values.contentEquals(grainNoise(GRAIN_TILE_PX)))
        val mean = values.average().toFloat()
        assertTrue("centred: $mean", abs(mean - 0.5f) < 0.03f)
        assertTrue(values.all { it in 0f..1f })
        val spread = values.map { abs(it - mean) }.average()
        assertTrue("a visible grain: $spread", spread > 0.1)
    }

    @Test
    fun the_tile_repeats_without_a_seam() {
        // The lattice wraps at the tile's side, so the noise one tile over is the noise here.
        for ((x, y) in listOf(0 to 0, 5 to 9, GRAIN_TILE_PX - 1 to 3)) {
            for (cell in listOf(1, 2)) {
                assertEquals(
                    grainOctave(x, y, cell, GRAIN_TILE_PX, 7),
                    grainOctave(x + GRAIN_TILE_PX, y, cell, GRAIN_TILE_PX, 7),
                    0f,
                )
                assertEquals(
                    grainOctave(x, y, cell, GRAIN_TILE_PX, 7),
                    grainOctave(x, y + GRAIN_TILE_PX, cell, GRAIN_TILE_PX, 7),
                    0f,
                )
            }
        }
    }
}
