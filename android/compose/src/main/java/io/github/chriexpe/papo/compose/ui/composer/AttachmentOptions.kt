package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import com.papo.sdk.generated.FfiAnonymize
import com.papo.sdk.generated.randomAttachmentName
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.ComposerTile
import io.github.chriexpe.papo.compose.composer.ConversationComposer
import io.github.chriexpe.papo.compose.composer.TileInspection
import io.github.chriexpe.papo.compose.media.MediaImages
import io.github.chriexpe.papo.compose.media.attachmentExtension
import io.github.chriexpe.papo.compose.media.attachmentStem
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.media.validAttachmentName
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.SheetButtonPair
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.icons.Crop
import io.github.chriexpe.papo.compose.ui.icons.InsertDriveFile
import io.github.chriexpe.papo.compose.ui.icons.Shuffle
import io.github.chriexpe.papo.compose.ui.icons.Videocam
import io.github.chriexpe.papo.compose.ui.icons.VisibilityOff
import io.github.chriexpe.papo.compose.ui.media.CroppedPicture
import io.github.chriexpe.papo.compose.ui.media.EditorPicture
import io.github.chriexpe.papo.compose.ui.media.ImageEditor
import io.github.chriexpe.papo.compose.ui.media.ImageUse
import io.github.chriexpe.papo.compose.ui.media.PictureEdit
import io.github.chriexpe.papo.compose.ui.media.VideoEditor
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * A file's options before sending: its name (or a random one the SDK draws), Spoiler, and Remove
 * metadata, which asks the SDK to send only what shows the picture or plays the sound; for a still
 * picture Edit image, its framing; for a sound Trim audio, for a video Edit video
 * (`AttachmentMedia`), and under a preparation that failed, Try again and Use original. The
 * original stays staged as it is; Apply hands the choices to the tile, whose trim or size the SDK
 * writes ahead of Send ([composer]'s preparations) and the rest when the message is sent.
 */
@Composable
internal fun AttachmentOptions(
    tile: ComposerTile,
    composer: ConversationComposer,
    onApply: (ComposerTile) -> Unit,
    onDismiss: () -> Unit,
) {
    val extension = attachmentExtension(tile.filename)
    var stem by rememberSaveable(tile.key) { mutableStateOf(attachmentStem(tile.filename)) }
    var spoiler by rememberSaveable(tile.key) { mutableStateOf(tile.spoiler) }
    // The choice, not whether this file is cleaned yet: a file still being inspected, or one the
    // switch only shows for once inspected, keeps "Anonymize new attachments".
    var removeMetadata by
        rememberSaveable(tile.key) { mutableStateOf(tile.edit.anonymize != FfiAnonymize.OFF) }
    // A name drawn here is the SDK's random shape, so cleaning keeps it rather than draw another.
    var drawn by rememberSaveable(tile.key) { mutableStateOf(tile.edit.randomNameChosen) }
    var error by remember { mutableStateOf("") }
    // Framing is a choice like the others: it reaches the tile only with Apply.
    var framing by remember(tile.key) { mutableStateOf(PictureEdit(tile.turns, tile.edit.crop)) }
    var editing by remember { mutableStateOf<EditorPicture?>(null) }
    // A sound's trim and a video's choices, also reaching the tile only with Apply.
    var media by remember(tile.key) { mutableStateOf(MediaChoice.of(tile.edit)) }
    var mediaEditor by remember { mutableStateOf<MediaEditor?>(null) }
    val coroutines = rememberCoroutineScope()
    val filename = stem + if (extension.isEmpty()) "" else ".$extension"
    val valid = validAttachmentName(stem) && validAttachmentName(filename)
    // Only a file the SDK found it can clean offers cleaning; any other would be refused at Send.
    val canStrip = tile.inspection == TileInspection.Cleanable
    val framed =
        tile.copy(
            edit =
                media.applyTo(
                    tile.edit.copy(crop = framing.crop, quarterTurns = framing.turns.toUByte())
                )
        )
    val anonymize = appliedAnonymize(canStrip, removeMetadata, tile.edit.anonymize)
    val grid = tile.trimming
    when (mediaEditor) {
        MediaEditor.Audio ->
            if (grid != null) {
                AudioTrimEditor(framed, grid, onDismiss = { mediaEditor = null }) {
                    media = media.copy(trim = it)
                }
                return
            }
        MediaEditor.Video -> {
            val room = composer.roomFor(tile.key)
            VideoEditor(framed, room, anonymize, onDismiss = { mediaEditor = null }) { media = it }
            return
        }
        null -> {}
    }
    editing?.let { picture ->
        ImageEditor(picture, ImageUse.Attachment, framing, onDismiss = { editing = null }) {
            framing = it
        }
        return
    }
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    PapoSheet(onDismiss, title = ui(R.string.attachment_options), rows = true) {
        Column(
            Modifier.fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .testTag("attachment-options"),
            verticalArrangement = Arrangement.spacedBy(look.spaceLg),
        ) {
            Row(
                Modifier.padding(horizontal = look.spaceMd),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
            ) {
                AttachmentThumbnail(framed, spoiler, Modifier.size(64.dp))
                Column(Modifier.weight(1f)) {
                    Text(
                        filename,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        style = look.type.bodyStrong,
                        color = colors.textPrimary,
                    )
                    if (tile.sizeBytes >= 0)
                        Text(
                            attachmentSize(tile.sizeBytes),
                            style = look.type.small,
                            color = colors.textMuted,
                        )
                }
            }
            // The name, its extension fixed and muted, with Random name (docs/design.md §14.10).
            WellField(
                stem,
                {
                    stem = it
                    drawn = false
                    error = ""
                },
                ui(R.string.attachment_filename),
                Modifier.testTag("attachment-filename"),
                trailing = {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (extension.isNotEmpty())
                            Text(".$extension", style = look.type.body, color = colors.textMuted)
                        IconButton(
                            onClick = {
                                runCatching { randomAttachmentName(tile.filename) }
                                    .onSuccess {
                                        stem = attachmentStem(it)
                                        drawn = true
                                    }
                            }
                        ) {
                            Icon(
                                Icons.Outlined.Shuffle,
                                ui(R.string.attachment_random_name),
                                tint = colors.textSecondary,
                            )
                        }
                    }
                },
            )
            if (!valid)
                SettingsNote(ui(R.string.attachment_filename_invalid), color = colors.danger)
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.attachment_spoiler),
                        Modifier.testTag("attachment-spoiler"),
                        summary = ui(R.string.attachment_spoiler_description),
                        end = RowEnd.Switch(spoiler) { spoiler = it },
                    )
                }
                if (canStrip)
                    row {
                        SettingRow(
                            ui(R.string.attachment_remove_metadata),
                            Modifier.testTag("attachment-metadata"),
                            summary =
                                if (removeMetadata) ui(R.string.attachment_cleaned_random_name)
                                else ui(R.string.attachment_metadata_description),
                            end = RowEnd.Switch(removeMetadata) { removeMetadata = it },
                        )
                    }
            }
            val facts = tile.picture
            val preview = tile.preview
            val editsImage = tile.editable && facts != null && preview != null
            if (editsImage || tile.mime.startsWith("video/") || tile.trimming != null)
                RowGroup {
                    mediaEditorRows(tile) { mediaEditor = it }
                    if (editsImage && facts != null && preview != null)
                        row {
                            SettingRow(
                                ui(R.string.edit_image),
                                Modifier.testTag("attachment-edit-image"),
                                summary = ui(R.string.attachment_reencode_description),
                                icon = Icons.Outlined.Crop,
                                end = RowEnd.Opens(),
                                onClick = {
                                    error = ""
                                    coroutines.launch {
                                        try {
                                            val staged = tile.staged() ?: error("not staged")
                                            editing =
                                                EditorPicture(
                                                    staged,
                                                    preview,
                                                    tile.filename,
                                                    facts.width,
                                                    facts.height,
                                                )
                                        } catch (cancellation: CancellationException) {
                                            throw cancellation
                                        } catch (_: Exception) {
                                            error = ui(R.string.couldn_t_edit_this_image)
                                        }
                                    }
                                },
                            )
                        }
                }
            PreparationFailed(
                tile,
                composer.preparation(tile.key),
                onRetry = {
                    composer.retryPreparation(tile.key)
                    onDismiss()
                },
                onUseOriginal = {
                    onApply(tile.copy(edit = MediaChoice.original(tile.edit).applyTo(tile.edit)))
                    onDismiss()
                },
            )
            if (error.isNotEmpty()) SettingsNote(error, color = colors.danger)
            SheetButtonPair(
                ui(R.string.attachment_apply),
                onAction = {
                    onApply(
                        tile.copy(
                            filename = filename,
                            spoiler = spoiler,
                            edit =
                                media.applyTo(
                                    tile.edit.copy(
                                        anonymize = anonymize,
                                        randomNameChosen = drawn,
                                        quarterTurns = framing.turns.toUByte(),
                                        crop = framing.crop,
                                    )
                                ),
                        )
                    )
                    onDismiss()
                },
                onCancel = onDismiss,
                container = colors.accent,
                content = colors.accentOn,
                actionEnabled = valid,
                actionTag = "apply-attachment-options",
            )
        }
    }
}

/**
 * What Apply writes as a file's anonymization: the switch's choice while it shows, else the file's
 * own, unchanged. A hidden switch is no choice, so a rename or a spoiler never turns cleaning off
 * for a file the SDK can't clean (with cleaning on it refuses one rather than send it as it is) or
 * hasn't inspected yet. Turned on, a stricter choice already made stays.
 */
internal fun appliedAnonymize(
    switchShown: Boolean,
    removeMetadata: Boolean,
    current: FfiAnonymize,
): FfiAnonymize =
    when {
        !switchShown -> current
        !removeMetadata -> FfiAnonymize.OFF
        current == FfiAnonymize.OFF -> FfiAnonymize.WHERE_SUPPORTED
        else -> current
    }

internal fun attachmentSize(bytes: Long): String =
    if (bytes >= 1024 * 1024) "${bytes / (1024 * 1024)} MB"
    else "${(bytes / 1024).coerceAtLeast(1)} KB"

/**
 * Shared thumbnail treatment for the pending strip and its options sheet: a picture as it will go,
 * its framing applied.
 */
@Composable
internal fun AttachmentThumbnail(
    tile: ComposerTile,
    spoiler: Boolean,
    modifier: Modifier = Modifier,
) {
    val preview = tile.preview
    val mime = tile.mime
    val crop = tile.shownCrop
    val turned = tile.turnedSize
    Box(
        modifier.clip(RoundedCornerShape(12.dp)).background(PapoTheme.colors.surfaceTile),
        contentAlignment = Alignment.Center,
    ) {
        if (spoiler) Icon(Icons.Outlined.VisibilityOff, ui(R.string.attachment_spoiler))
        else if (preview != null && crop != null && turned != null)
            CroppedPicture(
                preview,
                crop,
                Modifier.fillMaxSize(),
                pictureAspect = turned.aspect,
                turns = tile.turns,
            )
        else if (mime.startsWith("image/") && preview != null)
            AsyncImage(
                preview,
                null,
                imageLoader = MediaImages.loader(LocalContext.current),
                modifier = Modifier.fillMaxSize(),
                contentScale = ContentScale.Crop,
            )
        else if (mime.startsWith("audio/"))
            AttachmentWaveform(
                tile,
                Modifier.fillMaxSize().padding(horizontal = 8.dp, vertical = 12.dp),
            )
        else
            Icon(
                if (mime.startsWith("video/")) Icons.Outlined.Videocam
                else Icons.Outlined.InsertDriveFile,
                null,
            )
    }
}
