// The camera background (papo-compose-design §7.7, after the desktop's gallery): what the SDK
// says is chosen, the gallery's pictures, and each change asked of the SDK: Off, Blur with its
// strength, Hills, Dusk, a saved image, adding one, removing one, and the quality. The SDK keeps
// the choice and the images and does every decoding and processing; this holds only what the
// page shows. The rows are `CameraGallery.kt`'s.

package io.github.chriexpe.papo.compose.ui.settings

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import com.papo.sdk.generated.FfiCameraBackground
import com.papo.sdk.generated.FfiCameraEffectQuality
import com.papo.sdk.generated.FfiCameraEffectState
import com.papo.sdk.generated.FfiCameraEffectStatus
import com.papo.sdk.generated.FfiCameraImport
import com.papo.sdk.generated.FfiCameraThumbnail
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiException
import io.github.chriexpe.papo.compose.PapoApplication
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.SdkOpening
import io.github.chriexpe.papo.compose.session.input
import io.github.chriexpe.papo.compose.ui.theme.background
import java.nio.ByteBuffer
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private const val IMAGE_LIMIT_BYTES = 8 * 1024 * 1024

/** The blur strength before any was chosen, as the desktop's. */
internal const val DEFAULT_BLUR = 55

/** One choice of the gallery. */
internal sealed interface BackgroundChoice {
    data object Off : BackgroundChoice

    data object Blur : BackgroundChoice

    data object Hills : BackgroundChoice

    data object Dusk : BackgroundChoice

    /** A saved image, by the SDK's identity for it. */
    data class Saved(val id: String) : BackgroundChoice
}

/** A picture of the gallery: its choice and its thumbnail (none when it can't be read). */
internal data class BackgroundPicture(val choice: BackgroundChoice, val thumbnail: ImageBitmap?)

/**
 * The choice [background] and [image] (the saved image's identity) make, as the gallery marks it;
 * none for an image the SDK can't name (an empty one, which blocks the picture).
 */
internal fun chosenOf(background: FfiCameraBackground, image: String?): BackgroundChoice? =
    when (background) {
        FfiCameraBackground.OFF -> BackgroundChoice.Off
        FfiCameraBackground.BLUR -> BackgroundChoice.Blur
        FfiCameraBackground.HILLS -> BackgroundChoice.Hills
        FfiCameraBackground.DUSK -> BackgroundChoice.Dusk
        FfiCameraBackground.CUSTOM -> image?.let(BackgroundChoice::Saved)
    }

/** Why the last change didn't happen. */
internal enum class BackgroundFailure(val message: Int) {
    Read(R.string.camera_effect_file_error),
    Save(R.string.camera_effect_unsaved),
    Full(R.string.camera_effect_full),
}

/**
 * The background as the page shows it, for one [client]. Changes run in [scope] (the page's): one
 * still running when the page goes is dropped with it, and the SDK keeps the last one it took.
 */
internal class CameraBackgroundModel(
    private val client: FfiClient,
    private val scope: CoroutineScope,
) {
    /** The SDK's latest state; null until it says. */
    var state by mutableStateOf<FfiCameraEffectState?>(null)
        private set

    /** Hills, Dusk, then the saved images, oldest first; filled as they are read. */
    var pictures by mutableStateOf<List<BackgroundPicture>>(emptyList())
        private set

    /** The blur strength while the slider moves, ahead of the SDK's word. */
    var draftBlur by mutableStateOf<Int?>(null)
        private set

    var failure by mutableStateOf<BackgroundFailure?>(null)
        private set

    /** An image being added or removed: the gallery takes no other change meanwhile. */
    var busy by mutableStateOf(false)
        private set

    /** A saved image being chosen: it can't be removed meanwhile. */
    var picking by mutableStateOf<String?>(null)
        private set

    // Every change, in the order asked: a later tap never lands before an earlier one.
    private val changes = Channel<suspend () -> Unit>(Channel.UNLIMITED)

    // The latest slider move: a queued strength already passed is skipped.
    private var blurTicket = 0

    // The gallery's first read: adding or removing an image waits for it.
    private var loading: Job? = null

    /** What is chosen, as the gallery marks it. */
    val chosen: BackgroundChoice?
        get() = state?.let { chosenOf(it.background, it.image) }

    /** The strength the slider shows. */
    val blur: Int
        get() = draftBlur ?: state?.lastBlur?.toInt() ?: DEFAULT_BLUR

    /** Follows the SDK's state until the page goes; false where this phone has no processing. */
    suspend fun follow(): Boolean {
        val effects = client.cameraEffects() ?: return false
        scope.launch { for (change in changes) run(change) }
        loading = scope.launch { loadPictures() }
        try {
            while (true) state = effects.next() ?: break
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            failure = BackgroundFailure.Save
        } finally {
            effects.cancel()
            effects.close()
        }
        return true
    }

    fun choose(choice: BackgroundChoice) {
        if (busy) return
        failure = null
        val strength = blur
        draftBlur = null
        blurTicket++
        if (choice is BackgroundChoice.Saved) picking = choice.id
        save {
            try {
                when (choice) {
                    BackgroundChoice.Off -> fixed(FfiCameraBackground.OFF)
                    BackgroundChoice.Blur -> blurTo(strength)
                    BackgroundChoice.Hills -> fixed(FfiCameraBackground.HILLS)
                    BackgroundChoice.Dusk -> fixed(FfiCameraBackground.DUSK)
                    is BackgroundChoice.Saved -> client.chooseCameraImage(choice.id)
                }
            } finally {
                if (choice is BackgroundChoice.Saved && picking == choice.id) picking = null
            }
        }
    }

    /** The slider moved to [strength] (0–100). */
    fun moveBlur(strength: Int) {
        failure = null
        draftBlur = strength
        val ticket = ++blurTicket
        save { if (ticket == blurTicket) blurTo(strength) }
    }

    fun setQuality(quality: FfiCameraEffectQuality) {
        failure = null
        save { client.setCameraEffectQuality(quality) }
    }

    /** Reads [uri] (the picker's), adds it to the gallery and chooses it. */
    fun add(context: Context, uri: Uri) {
        if (busy) return
        failure = null
        busy = true
        scope.launch {
            try {
                loading?.join()
                val bytes = withContext(Dispatchers.IO) { readUri(context, uri) }
                when (val imported = bytes?.let { client.importCameraImage(it) }) {
                    is FfiCameraImport.Saved -> {
                        val choice = BackgroundChoice.Saved(imported.id)
                        if (pictures.none { it.choice == choice })
                            pictures += BackgroundPicture(choice, imported.thumbnail.bitmap())
                        busy = false
                        choose(choice)
                    }
                    FfiCameraImport.Full -> failure = BackgroundFailure.Full
                    FfiCameraImport.Unreadable,
                    null -> failure = BackgroundFailure.Read
                }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                failure = BackgroundFailure.Save
            } finally {
                busy = false
            }
        }
    }

    /** Removes saved image [id]; the current background is never removed. */
    fun remove(id: String) {
        if (busy || state?.image == id || picking == id) return
        failure = null
        busy = true
        scope.launch {
            try {
                loading?.join()
                client.removeCameraImage(id)
                pictures = pictures.filterNot { it.choice == BackgroundChoice.Saved(id) }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                failure = BackgroundFailure.Save
            } finally {
                busy = false
            }
        }
    }

    /** The line under the gallery: the last failure, else what the camera's processing says. */
    val hint: Int
        get() =
            failure?.message
                ?: when (state?.status) {
                    FfiCameraEffectStatus.LOADING -> R.string.camera_effect_loading
                    FfiCameraEffectStatus.FAILED -> R.string.camera_effect_failed
                    FfiCameraEffectStatus.INVALID_IMAGE -> R.string.camera_effect_bad_image
                    else -> R.string.camera_effect_hint
                }

    private suspend fun blurTo(strength: Int) =
        client.setCameraBackground(FfiCameraBackground.BLUR, strength.toUByte(), byteArrayOf())

    private suspend fun fixed(background: FfiCameraBackground) =
        client.setCameraBackground(background, 0u, byteArrayOf())

    /** Queues one change behind those asked before it. */
    private fun save(change: suspend () -> Unit) {
        changes.trySend(change)
    }

    /** Runs one change; a refusal is said under the gallery, an overtaken one is not. */
    private suspend fun run(change: suspend () -> Unit) {
        try {
            change()
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: FfiException.Superseded) {
            // A later change took its place.
        } catch (_: Exception) {
            failure = BackgroundFailure.Save
        }
    }

    /** The bundled pictures, then the saved images, one thumbnail at a time. */
    private suspend fun loadPictures() {
        try {
            val loaded = mutableListOf<BackgroundPicture>()
            val bundled =
                listOf(
                    BackgroundChoice.Hills to FfiCameraBackground.HILLS,
                    BackgroundChoice.Dusk to FfiCameraBackground.DUSK,
                )
            for ((choice, background) in bundled) {
                val thumbnail = client.cameraThumbnail(background, null)
                loaded += BackgroundPicture(choice, thumbnail?.bitmap())
            }
            pictures = loaded.toList()
            for (id in client.savedCameraImages()) {
                val thumbnail = client.cameraThumbnail(FfiCameraBackground.CUSTOM, id)
                loaded += BackgroundPicture(BackgroundChoice.Saved(id), thumbnail?.bitmap())
                pictures = loaded.toList()
            }
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            failure = BackgroundFailure.Read
        }
    }
}

/** The SDK's client once its profile is open; null before. */
@Composable
internal fun readyClient(): FfiClient? {
    val app = LocalContext.current.applicationContext as? PapoApplication
    val opening = app?.sdk?.opening?.collectAsState()?.value
    return (opening as? SdkOpening.Ready)?.client
}

/** The model for [client], following the SDK while composed; null where there is no processing. */
@Composable
internal fun rememberCameraBackground(client: FfiClient?): CameraBackgroundModel? {
    val scope = rememberCoroutineScope()
    val model = remember(client) { client?.let { CameraBackgroundModel(it, scope) } }
    var available by remember(client) { mutableStateOf(true) }
    LaunchedEffect(model) { if (model != null) available = model.follow() }
    return model?.takeIf { available }
}

/** The thumbnail as a bitmap: its RGBA rows are ARGB_8888's bytes. */
private suspend fun FfiCameraThumbnail.bitmap(): ImageBitmap? =
    withContext(Dispatchers.Default) {
        val width = widthPx.toInt()
        val height = heightPx.toInt()
        if (width <= 0 || height <= 0 || rgba.size != width * height * 4) return@withContext null
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
        bitmap.asImageBitmap()
    }

private fun readUri(context: Context, uri: Uri): ByteArray? =
    try {
        context.contentResolver.openInputStream(uri)?.use(::readCameraImage)
    } catch (_: java.io.IOException) {
        null
    } catch (_: SecurityException) {
        null
    }

/** An image of at most 8 MiB, whole; null when empty or larger. */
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
