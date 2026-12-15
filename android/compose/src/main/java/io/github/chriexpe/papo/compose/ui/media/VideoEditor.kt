package io.github.chriexpe.papo.compose.ui.media

import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.util.UnstableApi
import androidx.media3.ui.PlayerView
import com.papo.sdk.generated.FfiAnonymize
import com.papo.sdk.generated.FfiSession
import com.papo.sdk.generated.FfiTrimGrid
import com.papo.sdk.generated.FfiTrimRange
import com.papo.sdk.generated.FfiVideoChoices
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.ComposerTile
import io.github.chriexpe.papo.compose.composer.withStagedOriginal
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.EditorBody
import io.github.chriexpe.papo.compose.ui.common.EditorShell
import io.github.chriexpe.papo.compose.ui.composer.MediaChoice
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlin.coroutines.cancellation.CancellationException

/**
 * The video editor (`docs` §14.10; Christian chose its size choices on the same screen, 2026-12-12;
 * the design review pinned the preview and the frame strip, only the choices scroll): the preview
 * over the trim on the video's frames, Play inside the kept part, Start, End and Reset, then the
 * choices (`VideoOptions`). The SDK reads the video (`inspectExport`) and plans every choice; Save
 * waits while the plan refuses them, and hands [onSave] the choices as a [MediaChoice] for the
 * options to apply. [roomBytes] is what the message has left for it; [anonymize] the cleaning
 * chosen in the options. Back, the arrow and Cancel leave without it.
 */
@Composable
internal fun VideoEditor(
    tile: ComposerTile,
    roomBytes: Long,
    anonymize: FfiAnonymize,
    onDismiss: () -> Unit,
    onSave: (MediaChoice) -> Unit,
) {
    val session = LocalAccountScope.current?.session
    var reading by remember(tile.key) { mutableStateOf<VideoReading>(VideoReading.Reading) }
    LaunchedEffect(tile.key, session) {
        reading = session?.let { readVideo(it, tile, roomBytes) } ?: VideoReading.Unreadable
    }
    val ready = reading as? VideoReading.Ready
    DisposableEffect(ready) {
        onDispose {
            ready?.grid?.close()
            ready?.choices?.close()
        }
    }
    if (ready == null || session == null) {
        val colors = PapoTheme.colors
        val look = PapoTheme.look
        EditorShell(
            ui(R.string.edit_video),
            "video-editor",
            onDismiss,
            onSave = {},
            about = tile.filename,
            canSave = false,
            saveTag = "trim-save",
        ) {
            Box(
                Modifier.weight(1f).fillMaxWidth().padding(look.spaceXl),
                contentAlignment = Alignment.Center,
            ) {
                if (reading == VideoReading.Reading)
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(look.spaceMd),
                    ) {
                        CircularProgressIndicator(color = colors.accent)
                        Text(
                            ui(R.string.video_reading),
                            style = look.type.body,
                            color = colors.textSecondary,
                        )
                    }
                else
                    Text(
                        ui(R.string.video_unreadable),
                        style = look.type.body,
                        color = colors.danger,
                    )
            }
        }
        return
    }
    VideoEditing(session, tile, ready.choices, ready.grid, anonymize, onDismiss, onSave)
}

/** Where reading the video stands: its choices and trim grid once the SDK has read it. */
private sealed interface VideoReading {
    data object Reading : VideoReading

    data object Unreadable : VideoReading

    class Ready(val choices: FfiVideoChoices, val grid: FfiTrimGrid) : VideoReading
}

/** The SDK reads [tile]'s video and makes its choices from its edit; unreadable on any failure. */
private suspend fun readVideo(
    session: FfiSession,
    tile: ComposerTile,
    roomBytes: Long,
): VideoReading =
    try {
        tile.withStagedOriginal { staged ->
            session.inspectExport(staged).use { inspection ->
                val choices =
                    FfiVideoChoices(inspection, tile.edit, roomBytes.coerceAtLeast(0).toULong())
                val grid = choices.grid()
                if (grid == null) {
                    choices.close()
                    VideoReading.Unreadable
                } else VideoReading.Ready(choices, grid)
            }
        } ?: VideoReading.Unreadable
    } catch (cancellation: CancellationException) {
        throw cancellation
    } catch (_: Exception) {
        VideoReading.Unreadable
    }

@OptIn(UnstableApi::class)
@kotlin.OptIn(ExperimentalLayoutApi::class)
@Composable
private fun VideoEditing(
    session: FfiSession,
    tile: ComposerTile,
    choices: FfiVideoChoices,
    grid: FfiTrimGrid,
    anonymize: FfiAnonymize,
    onDismiss: () -> Unit,
    onSave: (MediaChoice) -> Unit,
) {
    val editing = rememberTrimEditing(tile.key, grid, tile.edit.trim)
    val player = rememberTrimPlayer(tile, editing.selection) { editing.changed() }
    // The choices are the SDK's and not observable: each one made counts here.
    var chosen by remember { mutableIntStateOf(0) }
    val trim = editing.trim
    fun plannable(kept: FfiTrimRange?): Boolean {
        val plan = runCatching { choices.plannable(kept, anonymize) }
        return plan.getOrDefault(false)
    }
    // Read again when the trim or a choice changes, not as the playhead moves.
    val canSave = remember(trim, chosen, anonymize) { plannable(trim) }
    // The keyboard takes the preview's room while Start or End is typed.
    val typing = WindowInsets.isImeVisible
    val look = PapoTheme.look
    EditorShell(
        ui(R.string.edit_video),
        "video-editor",
        onDismiss,
        about = tile.filename,
        canSave = canSave,
        saveTag = "trim-save",
        onSave = {
            player.stop()
            // Typed times count at Save; choices the plan refuses with them stay open to change.
            val saved = editing.saved()
            val edit =
                if (plannable(saved)) runCatching { choices.edit(tile.edit, saved) }.getOrNull()
                else null
            if (edit != null) {
                onSave(MediaChoice.of(edit))
                onDismiss()
            }
        },
    ) {
        // The picture and its timeline stay put; the rest scrolls under them.
        Column(
            Modifier.padding(horizontal = look.spaceLg),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            if (!typing)
                AndroidView(
                    factory = { context ->
                        PlayerView(context).apply {
                            useController = false
                            setShutterBackgroundColor(android.graphics.Color.BLACK)
                        }
                    },
                    update = { it.player = player.player },
                    onRelease = { it.player = null },
                    modifier =
                        Modifier.fillMaxWidth()
                            .aspectRatio(16f / 9f)
                            .clip(RoundedCornerShape(look.radiusCard))
                            .background(Color.Black),
                )
            TrimStage(editing, onMoved = player::show, onDragging = player::scrub) {
                VideoFrameStrip(session, tile, editing.selection.durationUs(), it)
            }
            TrimPlayRow(editing, player)
        }
        EditorBody {
            TrimFieldsRow(editing, player)
            VideoOptions(choices, trim, anonymize, chosen) { chosen++ }
        }
    }
}
