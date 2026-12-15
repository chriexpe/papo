package io.github.chriexpe.papo.compose.ui.media

import android.content.Context
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import com.papo.sdk.generated.FfiStagedAttachment
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.copyFrom
import io.github.chriexpe.papo.compose.composer.describe
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.input
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.Avatar
import io.github.chriexpe.papo.compose.ui.common.EditorBody
import io.github.chriexpe.papo.compose.ui.common.EditorShell
import io.github.chriexpe.papo.compose.ui.common.PapoSlider
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.Restore
import io.github.chriexpe.papo.compose.ui.icons.RotateRight
import io.github.chriexpe.papo.compose.ui.settings.SettingsError
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.scale
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * What a picture is framed for (desktop's `Use`): the shape it is cut to, or none for an
 * attachment, where the sender picks one. The SDK does the cutting, scaling and encoding.
 */
internal enum class ImageUse(val aspect: Float?) {
    /** The profile photo: a circle, 1 : 1. */
    Avatar(1f),
    /** The profile banner: 3 : 1. */
    Banner(3f),
    /** The server's picture: the rail tile's rounded square, 1 : 1. */
    ServerImage(1f),
    /** A server emoji: square or the picture's own shape. */
    Emoji(null),
    /** A webhook's picture: a circle, 1 : 1, as a profile photo. */
    WebhookImage(1f),
    /** A picture in the composer's tray: original, square or 16 : 9. */
    Attachment(null),
}

/**
 * A staged picture the editor frames. [width] and [height] are the SDK's, as displayed (its
 * orientation applied), so the crop the editor sends is in the same pixels the SDK cuts. [preview]
 * is the picked file, shown while framing.
 */
internal data class EditorPicture(
    val staged: FfiStagedAttachment,
    val preview: Uri,
    val name: String,
    val width: Int,
    val height: Int,
)

/**
 * Copies the picture at [uri] into the SDK's staging and reads its size there. Throws when it can't
 * be read or staged; the staged copy is released then. An animation is framed like a still: the SDK
 * crops every frame alike and keeps it animated.
 */
internal suspend fun AccountScope.stagePicture(context: Context, uri: Uri): EditorPicture {
    val input = session.beginAttachmentInput()
    try {
        input.copyFrom(context, uri)
        input.finish()
    } catch (failure: Throwable) {
        input.cancel()
        throw failure
    }
    val staged = input.pending().wait()
    try {
        val info = session.inspectImage(staged)
        return EditorPicture(
            staged,
            uri,
            context.describe(uri).name,
            info.width.toInt(),
            info.height.toInt(),
        )
    } catch (failure: Throwable) {
        staged.release()
        throw failure
    }
}

/**
 * The image editor (§14.10, in the established Android layout): drag to move, pinch or the slider
 * to zoom, Rotate to turn a quarter clockwise, the frame drawn in the use's shape, and for an
 * attachment the shape chips, Free among them with corners to drag. Save hands the turns and the
 * crop, in the turned picture's pixels (none for the whole picture), to [onApply]; the editor stays
 * open with its progress while that runs, shows its failure, and closes when it is done. Back, the
 * header's arrow and Cancel all leave without saving.
 */
@Composable
internal fun ImageEditor(
    picture: EditorPicture,
    use: ImageUse,
    initial: PictureEdit = PictureEdit.Unedited,
    onDismiss: () -> Unit,
    /**
     * More of what is being made, under the framing (an emoji's name and how it will look), given
     * the part kept, the frame's proportions and the turns; [canSave] holds Save while it isn't
     * complete.
     */
    details: (@Composable ColumnScope.(CropFrame, aspect: Float, turns: Int) -> Unit)? = null,
    canSave: Boolean = true,
    saveLabel: String? = null,
    onApply: suspend (PictureEdit) -> Unit,
) {
    val coroutines = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    var turns by rememberSaveable(picture.staged) { mutableIntStateOf(initial.turns.mod(4)) }
    val turned = TurnedSize.of(picture.width, picture.height, turns)
    val opened =
        remember(picture) {
            val first = TurnedSize.of(picture.width, picture.height, initial.turns.mod(4))
            reopenedFraming(initial.crop, first.width, first.height)
        }
    var zoom by rememberSaveable(picture.staged) { mutableFloatStateOf(opened.zoom) }
    var centerX by rememberSaveable(picture.staged) { mutableFloatStateOf(opened.centerX) }
    var centerY by rememberSaveable(picture.staged) { mutableFloatStateOf(opened.centerY) }
    var shape by
        rememberSaveable(picture.staged) {
            // An emoji starts square, as before.
            mutableStateOf(
                if (use == ImageUse.Emoji && initial.crop == null) FrameShape.Square
                else opened.shape
            )
        }
    // A Free frame's proportions; none starts it at the picture's own.
    var freeAspect by rememberSaveable(picture.staged) { mutableStateOf(opened.freeAspect) }
    val aspect =
        use.aspect
            ?: shape.aspect
            ?: if (shape == FrameShape.Free) freeAspect ?: turned.aspect else turned.aspect
    val crop = cropFrame(turned.width, turned.height, aspect, zoom, centerX, centerY)
    val title =
        when (use) {
            ImageUse.Avatar,
            ImageUse.WebhookImage -> ui(R.string.adjust_profile_photo)
            ImageUse.Banner -> ui(R.string.adjust_banner)
            ImageUse.ServerImage -> ui(R.string.adjust_server_picture)
            ImageUse.Emoji -> ui(R.string.new_emoji)
            ImageUse.Attachment -> ui(R.string.edit_image)
        }
    fun update(value: Float, x: Float = centerX, y: Float = centerY) {
        val next = cropFrame(turned.width, turned.height, aspect, value, x, y)
        zoom = value.coerceIn(1f, MOST_ZOOM)
        centerX = next.x + next.width / 2
        centerY = next.y + next.height / 2
    }
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val kept = crop.pixels(turned.width, turned.height)
    fun restart() {
        zoom = 1f
        centerX = .5f
        centerY = .5f
    }
    EditorShell(
        title,
        "media-editor",
        onDismiss,
        onSave = {
            busy = true
            error = ""
            coroutines.launch {
                try {
                    onApply(PictureEdit(turns, crop.pixels(turned.width, turned.height)))
                    onDismiss()
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (_: Exception) {
                    error = ui(R.string.couldn_t_save_this_image)
                } finally {
                    busy = false
                }
            }
        },
        about = "${picture.name} · ${turned.width} × ${turned.height}",
        // What will be sent (§14.10's foot note).
        note =
            ui(
                R.string.image_editor_kept_size,
                (kept?.width ?: turned.width.toUInt()).toString(),
                (kept?.height ?: turned.height.toUInt()).toString(),
            ),
        canSave = canSave,
        busy = busy,
        saveLabel = saveLabel ?: ui(R.string.save),
        saveTag = "save-media-edit",
    ) {
        EditorBody {
            val resize: ((CropFrame) -> Unit)? =
                if (shape == FrameShape.Free && use.aspect == null)
                    { part ->
                        val framing =
                            framingOf(
                                part,
                                turned.width,
                                turned.height,
                                FrameShape.Free,
                            )
                        freeAspect = framing.freeAspect
                        zoom = framing.zoom
                        centerX = framing.centerX
                        centerY = framing.centerY
                    }
                else null
            CropStage(
                picture,
                use,
                aspect,
                crop,
                turns,
                busy,
                zoom,
                ::update,
                resize,
            ) { centroid, pan, scale, frame ->
                val oldScale = frame.width / (turned.width * crop.width)
                val newZoom = (zoom * scale).coerceIn(1f, MOST_ZOOM)
                val after =
                    cropFrame(
                        turned.width,
                        turned.height,
                        aspect,
                        newZoom,
                        centerX,
                        centerY,
                    )
                val newScale = frame.width / (turned.width * after.width)
                // The point under the fingers stays under them while zooming.
                val keep = 1 / oldScale - 1 / newScale
                update(
                    newZoom,
                    centerX +
                        ((centroid.x - frame.center.x) * keep - pan.x / newScale) / turned.width,
                    centerY +
                        ((centroid.y - frame.center.y) * keep - pan.y / newScale) / turned.height,
                )
            }
            SettingsNote(
                if (resize != null) ui(R.string.drag_the_corners_to_resize_the_image)
                else ui(R.string.drag_to_reposition_pinch_or_use_the_slider_to_zoom)
            )
            if (use == ImageUse.Emoji)
                ShapeChoice(EMOJI_SHAPES, shape, enabled = !busy) {
                    shape = it
                    restart()
                }
            details?.invoke(this, crop, aspect, turns)
            if (use == ImageUse.Attachment)
                ShapeChoice(ATTACHMENT_SHAPES, shape, enabled = !busy) {
                    // Free starts from the frame shown, as desktop.
                    if (it == FrameShape.Free && shape != it) freeAspect = aspect
                    shape = it
                    restart()
                }
            RowGroup {
                // Zoom is a row of the block, as the rows under it (the call volume's way).
                row {
                    PapoSlider(
                        ui(R.string.crop_zoom),
                        zoom,
                        1f..MOST_ZOOM,
                        step = 0.01f,
                        valueLabel = "${(zoom * 100).roundToInt()} %",
                        onChange = { if (!busy) update(it) },
                        modifier =
                            Modifier.clip(rowShape())
                                .background(colors.surfaceTile)
                                .padding(horizontal = look.spaceLg, vertical = look.spaceMd)
                                .testTag("crop-zoom"),
                    )
                }
                row {
                    SettingRow(
                        ui(R.string.rotate),
                        Modifier.testTag("crop-rotate"),
                        icon = Icons.Outlined.RotateRight,
                        onClick = {
                            if (busy) return@SettingRow
                            // A turn starts the frame again from its shape, a Free one from the
                            // turned picture's own proportions (desktop's rule).
                            turns = (turns + 1) % 4
                            freeAspect = null
                            restart()
                        },
                    )
                }
                row {
                    SettingRow(
                        ui(R.string.reset),
                        Modifier.semantics { contentDescription = ui(R.string.reset_crop) },
                        icon = Icons.Outlined.Restore,
                        onClick = { if (!busy) restart() },
                    )
                }
            }
            if (error.isNotBlank()) SettingsError(error)
        }
    }
}
