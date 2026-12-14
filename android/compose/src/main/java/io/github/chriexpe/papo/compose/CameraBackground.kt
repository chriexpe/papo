// The device-wide camera choice in General and your own call sheet. The SDK owns its
// persistence and processes the same frames shown in the existing local video tile.
package io.github.chriexpe.papo.compose

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import com.papo.sdk.generated.FfiCameraBackground
import com.papo.sdk.generated.FfiCameraEffectState
import com.papo.sdk.generated.FfiCameraEffectStatus
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val IMAGE_LIMIT_BYTES = 8 * 1024 * 1024

private enum class BackgroundOption(
    val label: Int,
    val mode: FfiCameraBackground,
    val strength: Int = 0,
) {
    Off(R.string.camera_effect_off, FfiCameraBackground.OFF),
    Light(R.string.camera_effect_light, FfiCameraBackground.BLUR, 15),
    Medium(R.string.camera_effect_medium, FfiCameraBackground.BLUR, 55),
    Strong(R.string.camera_effect_strong, FfiCameraBackground.BLUR, 100),
    Hills(R.string.camera_effect_hills, FfiCameraBackground.HILLS),
    Dusk(R.string.camera_effect_dusk, FfiCameraBackground.DUSK),
    Custom(R.string.camera_effect_choose, FfiCameraBackground.CUSTOM),
}

private fun FfiCameraEffectState.option() =
    when (background) {
        FfiCameraBackground.BLUR ->
            when (strength.toInt()) {
                in 0..32 -> BackgroundOption.Light
                in 33..74 -> BackgroundOption.Medium
                else -> BackgroundOption.Strong
            }
        else -> BackgroundOption.entries.first { it.mode == background }
    }

@Composable
internal fun CameraBackgroundSetting() {
    val context = LocalContext.current
    val app = context.applicationContext as? PapoApplication ?: return
    val client = (app.sdk.opening.value as? SdkOpening.Ready)?.client ?: return
    var state by remember(client) { mutableStateOf<FfiCameraEffectState?>(null) }
    var error by remember { mutableStateOf<Int?>(null) }
    var choosing by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    var pending by remember { mutableStateOf<Job?>(null) }
    LaunchedEffect(client) {
        val effects = client.cameraEffects() ?: return@LaunchedEffect
        try {
            while (true) state = effects.next() ?: break
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (_: Exception) {
            error = R.string.camera_effect_unsaved
        } finally {
            effects.cancel()
            effects.close()
        }
    }
    val selection = state ?: return
    val current = selection.option()
    fun select(choice: BackgroundOption, uri: android.net.Uri? = null) {
        choosing = false
        error = null
        pending?.cancel()
        pending = scope.launch {
            val image =
                if (uri == null) byteArrayOf()
                else
                    withContext(Dispatchers.IO) {
                        try {
                            context.contentResolver.openInputStream(uri)?.use { input ->
                                readCameraImage(input)
                            }
                        } catch (_: java.io.IOException) {
                            null
                        } catch (_: SecurityException) {
                            null
                        }
                    }
            if (image == null) {
                error = R.string.camera_effect_file_error
                return@launch
            }
            try {
                client.setCameraBackground(choice.mode, choice.strength.toUByte(), image)
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (_: Exception) {
                error = R.string.camera_effect_unsaved
            }
        }
    }
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
            if (uri != null) select(BackgroundOption.Custom, uri)
        }
    val hint =
        when (selection.status) {
            FfiCameraEffectStatus.LOADING -> R.string.camera_effect_loading
            FfiCameraEffectStatus.FAILED -> R.string.camera_effect_failed
            FfiCameraEffectStatus.INVALID_IMAGE -> R.string.camera_effect_bad_image
            else -> R.string.camera_effect_hint
        }
    RowGroup {
        row {
            SettingRow(
                ui(R.string.camera_effect_background),
                summary = ui(error ?: hint),
                end =
                    RowEnd.Choice(
                        ui(
                            if (current == BackgroundOption.Custom) R.string.camera_effect_custom
                            else current.label
                        )
                    ),
                target = "camera-background",
                onClick = { choosing = true },
            )
        }
    }
    if (choosing) {
        PapoSheet(
            onDismiss = { choosing = false },
            title = ui(R.string.camera_effect_background),
            rows = true,
        ) {
            RowGroup {
                BackgroundOption.entries.forEach { option ->
                    row {
                        SettingRow(
                            ui(option.label),
                            selected = option == current,
                            onClick = {
                                if (option == BackgroundOption.Custom) {
                                    choosing = false
                                    picker.launch("image/*")
                                } else select(option)
                            },
                        )
                    }
                }
            }
        }
    }
}

internal fun readCameraImage(input: java.io.InputStream): ByteArray? {
    val bytes = java.io.ByteArrayOutputStream()
    val chunk = ByteArray(DEFAULT_BUFFER_SIZE)
    while (true) {
        val count = input.read(chunk)
        if (count < 0) break
        if (count == 0 || bytes.size() + count > IMAGE_LIMIT_BYTES) return null
        bytes.write(chunk, 0, count)
    }
    return bytes.toByteArray().takeIf { it.isNotEmpty() }
}
