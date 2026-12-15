// Changing the profile's photo or banner (Settings › Profile; desktop's own pictures): a picked
// picture is staged, framed in the image editor, then cut, scaled and uploaded by the SDK
// (`updateAvatarFromImage` / `updateBannerFromImage`). Owns picking, staging and the editor; the
// rows that start it are the page's.

package io.github.chriexpe.papo.compose.ui.profile

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.Avatar
import io.github.chriexpe.papo.compose.ui.media.EditorPicture
import io.github.chriexpe.papo.compose.ui.media.ImageEditor
import io.github.chriexpe.papo.compose.ui.media.ImageUse
import io.github.chriexpe.papo.compose.ui.media.stagePicture
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** What a profile picture may be picked as; the SDK refuses an animated one once read. */
private val PICKABLE = arrayOf("image/png", "image/jpeg", "image/gif", "image/webp")

/** A picture change in progress: which picture, and the staged pick the editor frames. */
@Stable
internal class PictureChange {
    internal var use by mutableStateOf(ImageUse.Avatar)
    internal var picture by mutableStateOf<EditorPicture?>(null)
    /** Staging a pick (reading the file), which the rows wait on. */
    var staging by mutableStateOf(false)
        internal set

    internal var launch: (ImageUse) -> Unit = {}

    /** Opens Android's picker for the photo or the banner. */
    fun pick(use: ImageUse) = launch(use)
}

/**
 * The picker behind [PictureChange.pick]. A pick that cannot be opened reports through [onError];
 * the editor ([PictureEditor]) shows saving's progress and failure.
 */
@Composable
internal fun rememberPictureChange(scope: AccountScope, onError: (String) -> Unit): PictureChange {
    val context = LocalContext.current
    val coroutines = rememberCoroutineScope()
    val change = remember { PictureChange() }
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            if (uri == null || change.staging) return@rememberLauncherForActivityResult
            change.staging = true
            onError("")
            coroutines.launch {
                try {
                    change.picture = scope.stagePicture(context, uri)
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (_: Exception) {
                    onError(ui(R.string.couldn_t_open_this_image))
                } finally {
                    change.staging = false
                }
            }
        }
    change.launch = { use ->
        change.use = use
        picker.launch(PICKABLE)
    }
    return change
}

/** The image editor for a staged pick; Save uploads it and reloads the profile. */
@Composable
internal fun PictureEditor(change: PictureChange, scope: AccountScope, feedback: (String) -> Unit) {
    val chosen = change.picture ?: return
    val framing = change.use
    ImageEditor(
        chosen,
        framing,
        onDismiss = {
            change.picture = null
            chosen.staged.release()
        },
    ) { edit ->
        val operations = scope.session.operations()
        val turns = edit.turns.toUByte()
        if (framing == ImageUse.Banner)
            operations.updateBannerFromImage(chosen.staged, turns, edit.crop)
        else operations.updateAvatarFromImage(chosen.staged, turns, edit.crop)
        scope.loadProfile(scope.account.userId)
        feedback(
            if (framing == ImageUse.Banner) ui(R.string.profile_banner_updated)
            else ui(R.string.profile_photo_updated)
        )
    }
}
