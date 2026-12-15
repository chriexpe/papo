// The voice recorder in the composer: the field while it records, and how full a level bar is.

package io.github.chriexpe.papo.compose.ui.composer

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.RecorderShown
import io.github.chriexpe.papo.compose.media.VoiceRecorder
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The quietest level a bar shows, in dBov (desktop's meter floor): at or under it, a flat bar. */
private const val FLOOR_DBOV = -60f

/** How much of a bar's height [levelDbov] fills: none at the floor, all of it at 0 dBov. */
internal fun levelShare(levelDbov: Byte): Float =
    ((levelDbov - FLOOR_DBOV) / -FLOOR_DBOV).coerceIn(0f, 1f)

/**
 * The field while a voice message records (papo-compose-design §6): ✕ to discard, a red dot, the
 * time in mono, the microphone's levels as the SDK measures them (newest at the right). The slot's
 * Stop ends it and keeps it in the tray; nothing is sent until Send. Back, or the app going to the
 * background, stops and keeps it too.
 */
@Composable
internal fun RecorderField(recorder: VoiceRecorder, shown: RecorderShown, modifier: Modifier) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    BackHandler { recorder.stop() }
    DisposableEffect(recorder, lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_PAUSE) recorder.stop()
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    val elapsedMs =
        when (shown) {
            is RecorderShown.Recording -> shown.elapsedMs
            is RecorderShown.Finishing -> shown.elapsedMs
            RecorderShown.Starting -> 0L
        }
    val seconds = elapsedMs / 1000
    Row(
        modifier.testTag("voice-recorder"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
    ) {
        IconButton(onClick = recorder::discard, enabled = shown !is RecorderShown.Finishing) {
            Icon(Icons.Outlined.Close, ui(R.string.record_discard), tint = colors.textSecondary)
        }
        Box(Modifier.size(8.dp).background(colors.danger, CircleShape))
        Text(
            "%d:%02d".format(seconds / 60, seconds % 60),
            style = look.type.mono,
            color = colors.textPrimary,
        )
        val levels = (shown as? RecorderShown.Recording)?.levels.orEmpty()
        val color = colors.textSecondary
        Canvas(
            Modifier.weight(1f).height(24.dp).semantics {
                contentDescription = ui(R.string.live_microphone_waveform)
            }
        ) {
            val gap = 4.dp.toPx()
            val count = (size.width / gap).toInt().coerceAtLeast(1)
            val visible = levels.takeLast(count)
            visible.forEachIndexed { index, level ->
                val x = size.width - (visible.size - index) * gap + gap / 2
                val half = (levelShare(level) * size.height / 2).coerceAtLeast(1.dp.toPx())
                drawLine(
                    color,
                    Offset(x, size.height / 2 - half),
                    Offset(x, size.height / 2 + half),
                    2.dp.toPx(),
                    StrokeCap.Round,
                )
            }
        }
    }
}
