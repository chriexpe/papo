// Voice and video's device tests (papo-compose-design §7.7, after docs/design.md §17.9): the Level
// row's meter with Test microphone, and Play a test sound (Test camera is `VoiceCameraTest.kt`'s).
// A test opens its device only while it runs, never when the page opens (Christian, 2026-11-29),
// and stops with Stop the test or when the page goes. The SDK runs the tests on the devices calls
// use (`FfiDeviceTests`); this owns their rows and Android's microphone permission.

package io.github.chriexpe.papo.compose.ui.settings

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.papo.sdk.generated.FfiDeviceTests
import com.papo.sdk.generated.FfiMicrophoneLevel
import com.papo.sdk.generated.FfiMicrophoneTest
import com.papo.sdk.generated.FfiNoiseSuppressionLevel
import com.papo.sdk.generated.FfiTestSound
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.VoiceSettings
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.meterShare
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/** The meter's track height. */
private val METER_HEIGHT = 8.dp

/** The sensitivity's mark: its width, and how far it stands out of the track at each end. */
private val MARK_WIDTH = 2.dp
private val MARK_OVER = 3.dp

/**
 * The Level row: what the microphone sends, as a call would send it, while Test microphone runs;
 * the sensitivity's mark when one is set by hand ([markDbov]). The test follows [settings]' input
 * volume at once and starts again when noise suppression changes.
 */
@Composable
internal fun MicrophoneLevelRow(
    tests: FfiDeviceTests,
    settings: VoiceSettings,
    markDbov: Int?,
    onNotice: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val context = LocalContext.current
    var testing by remember { mutableStateOf(false) }
    var level by remember { mutableStateOf<Int?>(null) }
    var running by remember { mutableStateOf<FfiMicrophoneTest?>(null) }
    val permission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) testing = true
            else onNotice(ui(R.string.microphone_permission_description))
        }
    // A new test for each start and each change of noise suppression; leaving stops it.
    DisposableEffect(tests, testing, settings.noiseSuppression, settings.noiseLevel) {
        val test =
            if (testing)
                tests.testMicrophone(
                    settings.inputPercent.toUShort(),
                    settings.noiseSuppression,
                    settings.noiseLevel,
                )
            else null
        running = test
        onDispose {
            running = null
            level = null
            test?.stop()
            test?.close()
        }
    }
    LaunchedEffect(running) {
        val test = running ?: return@LaunchedEffect
        try {
            followLevels({ test.next() }) { level = it }
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            // The test ended underneath: the meter reads nothing until it starts again.
            level = null
        }
    }
    LaunchedEffect(running, settings.inputPercent) {
        // The test may have stopped in the same change: then there is nothing to follow.
        runCatching { running?.setInputVolume(settings.inputPercent.toUShort()) }
    }
    StopOnBackground { testing = false }
    Column(
        Modifier.fillMaxWidth()
            .clip(rowShape())
            .background(colors.surfaceTile)
            .padding(horizontal = look.spaceLg, vertical = look.spaceMd),
        verticalArrangement = Arrangement.spacedBy(look.spaceSm),
    ) {
        Text(ui(R.string.voice_level), style = look.type.bodyStrong, color = colors.textPrimary)
        Text(ui(R.string.voice_level_sub), style = look.type.caption, color = colors.textMuted)
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            Meter(level?.let(::meterShare) ?: 0f, markDbov?.let(::meterShare), Modifier.weight(1f))
            RowButton(
                ui(if (testing) R.string.voice_stop_test else R.string.voice_test_microphone),
                Modifier.testTag("voice-test-microphone"),
            ) {
                when {
                    testing -> testing = false
                    holds(context, Manifest.permission.RECORD_AUDIO) -> testing = true
                    else -> permission.launch(Manifest.permission.RECORD_AUDIO)
                }
            }
        }
    }
}

/**
 * Calls [onStop] when the app leaves the screen: a device test never runs unseen, also during a
 * call, whose service could keep the device open.
 */
@Composable
internal fun StopOnBackground(onStop: () -> Unit) {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val stop by rememberUpdatedState(onStop)
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP) stop()
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
}

/**
 * Hands each of Test microphone's readings to [onLevel] until the test stops, when [next] gives no
 * reading. A reading with no level (nothing measured yet, as the first one is) empties the meter
 * and the test goes on.
 */
internal suspend fun followLevels(
    next: suspend () -> FfiMicrophoneLevel?,
    onLevel: (Int?) -> Unit,
) {
    while (true) {
        val reading = next() ?: return
        onLevel(reading.levelDbov?.toInt())
    }
}

/** The meter's track, filled to [share], with the sensitivity's mark at [mark]. */
@Composable
private fun Meter(share: Float, mark: Float?, modifier: Modifier = Modifier) {
    val colors = PapoTheme.colors
    val title = ui(R.string.voice_level)
    var width by remember { mutableStateOf(0) }
    val density = LocalDensity.current
    Box(
        modifier
            .height(METER_HEIGHT + MARK_OVER * 2)
            .onSizeChanged { width = it.width }
            .semantics(mergeDescendants = true) {
                contentDescription = title
                progressBarRangeInfo = ProgressBarRangeInfo(share, 0f..1f)
            },
        contentAlignment = Alignment.CenterStart,
    ) {
        val track = RoundedCornerShape(METER_HEIGHT / 2)
        Box(
            Modifier.fillMaxWidth()
                .height(METER_HEIGHT)
                .clip(track)
                .background(colors.well)
                .border(1.dp, colors.lineSubtle, track)
        ) {
            Box(
                Modifier.fillMaxWidth(share)
                    .fillMaxHeight()
                    .clip(track)
                    .background(colors.callSpeaking)
            )
        }
        if (mark != null) {
            val at = with(density) { (width * mark).toDp() } - MARK_WIDTH / 2
            Box(
                Modifier.offset(x = at.coerceAtLeast(0.dp))
                    .width(MARK_WIDTH)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(MARK_WIDTH / 2))
                    .background(colors.textSecondary)
            )
        }
    }
}

/** Play a test sound: once at [outputPercent], through a running call or the call speaker. */
@Composable
internal fun TestSoundRow(tests: FfiDeviceTests, outputPercent: Int, onNotice: (String) -> Unit) {
    val scope = rememberCoroutineScope()
    var playing by remember { mutableStateOf<FfiTestSound?>(null) }
    DisposableEffect(tests) {
        onDispose {
            playing?.stop()
            playing?.close()
        }
    }
    SettingRow(
        ui(R.string.voice_test_sound),
        Modifier.testTag("voice-test-sound"),
        end = RowEnd.Nothing,
        onClick = {
            playing?.stop()
            val sound =
                try {
                    tests.playTestSound(outputPercent.toUShort())
                } catch (_: Exception) {
                    onNotice(ui(R.string.voice_test_sound_failed))
                    return@SettingRow
                }
            playing = sound
            scope.launch {
                try {
                    sound.waitFinished()
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (_: Exception) {
                    // Stopped by a newer sound or the page going: nothing to say.
                }
                if (playing === sound) playing = null
                sound.close()
            }
        },
    )
}

/** A small capsule button at a row's end, at least 44 tall. */
@Composable
internal fun RowButton(label: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    androidx.compose.material3.TextButton(
        onClick = onClick,
        modifier = modifier.heightIn(min = 44.dp),
        shape = look.pillShape,
        border = androidx.compose.foundation.BorderStroke(1.dp, colors.linePill),
        colors =
            androidx.compose.material3.ButtonDefaults.textButtonColors(
                containerColor = colors.well,
                contentColor = colors.textPrimary,
            ),
    ) {
        Text(label, style = look.type.bodyStrong, maxLines = 1)
    }
}

internal fun holds(context: android.content.Context, permission: String) =
    context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

/** The noise suppression levels as the page names them. */
internal val FfiNoiseSuppressionLevel.label: String
    get() =
        ui(
            when (this) {
                FfiNoiseSuppressionLevel.LOW -> R.string.voice_noise_low
                FfiNoiseSuppressionLevel.MODERATE -> R.string.voice_noise_moderate
                FfiNoiseSuppressionLevel.HIGH -> R.string.voice_noise_high
                FfiNoiseSuppressionLevel.VERY_HIGH -> R.string.voice_noise_very_high
            }
        )
