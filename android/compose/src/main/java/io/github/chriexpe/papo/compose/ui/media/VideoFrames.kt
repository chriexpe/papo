package io.github.chriexpe.papo.compose.ui.media

import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import com.papo.sdk.generated.FfiSession
import com.papo.sdk.generated.FfiStagedAttachment
import io.github.chriexpe.papo.compose.composer.ComposerTile
import io.github.chriexpe.papo.compose.composer.withStagedOriginal
import io.github.chriexpe.papo.compose.media.StagedExtractorSource
import io.github.chriexpe.papo.compose.ui.messages.key
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/*
 * A video's frame strip behind its trim (`docs` §14.10): frames at even times across it, read
 * from the staged bytes Send takes by the platform's retriever, each scaled to the strip's
 * height. Shown as they come; a frame that can't be read leaves its place dark.
 */

/** How many frames the strip shows. */
private const val STRIP_FRAMES = 8

/** A frame's height as read, in pixels: the strip's, with room for dense screens. */
private const val FRAME_HEIGHT_PX = 160

/** [tile]'s frames across [durationUs], filling the strip as they are read. */
@Composable
internal fun VideoFrameStrip(
    session: FfiSession,
    tile: ComposerTile,
    durationUs: ULong,
    modifier: Modifier = Modifier,
) {
    var frames by remember(tile.key) { mutableStateOf<List<Bitmap?>>(emptyList()) }
    LaunchedEffect(tile.key, durationUs) {
        try {
            tile.withStagedOriginal { staged ->
                readFrames(session, staged, durationUs) { frames = it }
            }
        } catch (cancellation: CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            // The strip stays dark; the trim works without it.
        }
    }
    Row(modifier) {
        repeat(STRIP_FRAMES) { index ->
            val frame = frames.getOrNull(index)
            val cell = Modifier.weight(1f).fillMaxHeight()
            if (frame == null) androidx.compose.foundation.layout.Spacer(cell)
            else
                Image(
                    frame.asImageBitmap(),
                    null,
                    cell,
                    contentScale = ContentScale.Crop,
                )
        }
    }
}

/** Reads the strip's frames off the main thread, handing the list over after each one. */
private suspend fun readFrames(
    session: FfiSession,
    staged: FfiStagedAttachment,
    durationUs: ULong,
    shown: (List<Bitmap?>) -> Unit,
) =
    withContext(Dispatchers.IO) {
        StagedExtractorSource.open(session, staged).use { source ->
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(source)
                val read = MutableList<Bitmap?>(STRIP_FRAMES) { null }
                repeat(STRIP_FRAMES) { index ->
                    ensureActive()
                    val atUs = (durationUs.toLong() * (2 * index + 1)) / (2 * STRIP_FRAMES)
                    read[index] =
                        retriever.getScaledFrameAtTime(
                            atUs,
                            MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                            FRAME_HEIGHT_PX * 16 / 9,
                            FRAME_HEIGHT_PX,
                        )
                    val now = read.toList()
                    withContext(Dispatchers.Main) { shown(now) }
                }
            } finally {
                retriever.release()
            }
        }
    }
