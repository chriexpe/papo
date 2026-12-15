// Grain (`docs/design.md` §4, Background colour; papo-compose-design §8.2): a fine noise over the
// whole window, above everything and taking no input, at the Grain setting's strength. A port of
// the desktop's: screen-blended grey noise on dark themes is white drawn at alpha `a·n`, and
// multiply on light ones black at `a·(1 − n)`, so the grain is a tile of white (or black) whose
// alpha is the noise, repeated at opacity `a`. The tile is made once, deterministically (a hash,
// not randomness), and repeats without a seam. Owns the noise and the overlay; the strength is the
// Appearance setting's.

package io.github.chriexpe.papo.compose.ui.theme

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.asImageBitmap
import kotlin.math.roundToInt

/** A tile's side, in device pixels. */
internal const val GRAIN_TILE_PX = 256

/** The finest octave's cell, in pixels: the grain's size. */
private const val CELL_PX = 1

/** The overlay's opacity at Grain 1, on dark and light themes (the desktop's). */
private const val STRENGTH_DARK = 0.16f
private const val STRENGTH_LIGHT = 0.22f

/** The grain over everything this modifier draws, at [grain] (0–1); none at 0. */
@Composable
internal fun Modifier.grain(grain: Float, dark: Boolean): Modifier {
    if (grain <= 0f) return this
    val tile = remember(dark) { grainTile(dark) }
    val brush =
        remember(tile) { ShaderBrush(ImageShader(tile, TileMode.Repeated, TileMode.Repeated)) }
    val strength = grain * if (dark) STRENGTH_DARK else STRENGTH_LIGHT
    return drawWithContent {
        drawContent()
        drawRect(brush, alpha = strength)
    }
}

/** The tile: white with the noise as its alpha, or black with its complement. */
private fun grainTile(white: Boolean): ImageBitmap {
    val noise = grainNoise(GRAIN_TILE_PX)
    val channel = if (white) 0xFF else 0x00
    val pixels =
        IntArray(noise.size) { index ->
            val value = if (white) noise[index] else 1f - noise[index]
            val alpha = (value.coerceIn(0f, 1f) * 255f).roundToInt()
            (alpha shl 24) or (channel shl 16) or (channel shl 8) or channel
        }
    return android.graphics.Bitmap.createBitmap(
            pixels,
            GRAIN_TILE_PX,
            GRAIN_TILE_PX,
            android.graphics.Bitmap.Config.ARGB_8888,
        )
        .asImageBitmap()
}

/**
 * Value noise in 0–1 over a [side]-pixel square that repeats seamlessly: two octaves (the cell and
 * twice it), each a hash of its lattice point, smoothly interpolated, the finer weighted twice the
 * coarser. Row by row.
 */
internal fun grainNoise(side: Int): FloatArray =
    FloatArray(side * side) { index ->
        val x = index % side
        val y = index / side
        val fine = grainOctave(x, y, CELL_PX, side, 0x9e37)
        val coarse = grainOctave(x, y, CELL_PX * 2, side, 0x7f4a)
        (fine * 2f + coarse) / 3f
    }

/** One octave at ([x], [y]): the hashed lattice around it, wrapping at [side], interpolated. */
internal fun grainOctave(x: Int, y: Int, cell: Int, side: Int, seed: Int): Float {
    val lattice = (side / cell).coerceAtLeast(1)
    val cx = x / cell
    val cy = y / cell
    val fx = (x % cell).toFloat() / cell
    val fy = (y % cell).toFloat() / cell
    fun at(i: Int, j: Int) = latticeValue(i % lattice, j % lattice, seed)
    fun smooth(t: Float) = t * t * (3f - 2f * t)
    val sx = smooth(fx)
    val sy = smooth(fy)
    val top = at(cx, cy) + (at(cx + 1, cy) - at(cx, cy)) * sx
    val bottom = at(cx, cy + 1) + (at(cx + 1, cy + 1) - at(cx, cy + 1)) * sx
    return top + (bottom - top) * sy
}

/** A value in 0–1 for a lattice point: the desktop's integer hash, the same on every run. */
internal fun latticeValue(x: Int, y: Int, seed: Int): Float {
    var h = (x * 0x27d4eb2d) xor (y * 0x165667b1) xor seed
    h = h xor (h ushr 15)
    h *= 0x2c1b3c6d
    h = h xor (h ushr 12)
    h *= 0x297a2d39
    h = h xor (h ushr 15)
    return (h ushr 8).toFloat() / (1 shl 24).toFloat()
}
