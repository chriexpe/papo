package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.Canvas
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.composer.ComposerTile
import io.github.chriexpe.papo.compose.composer.withStagedOriginal
import io.github.chriexpe.papo.compose.media.AudioWaveforms
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.ui.messages.key
import kotlin.coroutines.cancellation.CancellationException
import kotlin.math.max

/*
 * The waveform of a sound in the tray (Christian, 2026-12-12: an attached audio file shows its
 * waveform, as a recording does), and the bars every waveform here is drawn with. Self-contained:
 * it fills the size it is given, its colours are parameters, and it decodes through the shared
 * `AudioWaveforms` from the bytes Send takes.
 */

/** [tile]'s waveform, its bars in [color]; a flat line until it is read, or when it can't be. */
@Composable
internal fun AttachmentWaveform(
    tile: ComposerTile,
    modifier: Modifier = Modifier,
    color: Color = MaterialTheme.colorScheme.onSurfaceVariant,
) {
    WaveformBars(rememberTileWaveform(tile), modifier, color)
}

/** [tile]'s waveform levels once read from its staged bytes; none until then, or when unread. */
@Composable
internal fun rememberTileWaveform(tile: ComposerTile): FloatArray? {
    val scope = LocalAccountScope.current
    var levels by remember(tile.key) { mutableStateOf<FloatArray?>(null) }
    LaunchedEffect(tile.key, tile.payload, scope) {
        val session = scope?.session ?: return@LaunchedEffect
        levels =
            try {
                tile.withStagedOriginal { AudioWaveforms.load(session, it).levels }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                null
            }
    }
    return levels
}

/**
 * [levels] (0 to 1) as bars [barWidth] wide with gaps as wide, centred on the height, in [color].
 * No levels draws a flat line, never a made-up shape.
 */
@Composable
internal fun WaveformBars(
    levels: FloatArray?,
    modifier: Modifier = Modifier,
    color: Color,
    barWidth: Dp = 2.dp,
) {
    Canvas(modifier) {
        val middle = size.height / 2
        if (levels == null || levels.isEmpty()) {
            drawLine(
                color,
                Offset(0f, middle),
                Offset(size.width, middle),
                2.dp.toPx(),
                StrokeCap.Round,
            )
            return@Canvas
        }
        val bar = barWidth.toPx()
        val bars = (size.width / (bar * 2)).toInt().coerceIn(1, levels.size)
        val gap = size.width / bars
        repeat(bars) { index ->
            val start = index * levels.size / bars
            val end = ((index + 1) * levels.size / bars).coerceAtLeast(start + 1)
            var level = 0f
            for (sample in start until end) level = max(level, levels[sample])
            val half = (level * middle).coerceAtLeast(1.dp.toPx())
            val x = gap * (index + .5f)
            drawLine(
                color,
                Offset(x, middle - half),
                Offset(x, middle + half),
                bar,
                StrokeCap.Round,
            )
        }
    }
}
