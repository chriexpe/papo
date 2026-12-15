// The composer's Attach and its sources (photo picker, files, camera, a custom card), the tray of
// picked files and each file's options. Staging the files is the composer's.

@file:OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)

package io.github.chriexpe.papo.compose.ui.composer

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.papo.sdk.generated.FfiPreparationState
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.ComposerTile
import io.github.chriexpe.papo.compose.composer.ConversationComposer
import io.github.chriexpe.papo.compose.composer.attach
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.HoldStackButton
import io.github.chriexpe.papo.compose.ui.common.HoldTarget
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.Description
import io.github.chriexpe.papo.compose.ui.icons.Image
import io.github.chriexpe.papo.compose.ui.icons.PhotoCamera
import io.github.chriexpe.papo.compose.ui.icons.Shield
import io.github.chriexpe.papo.compose.ui.icons.ViewAgenda
import io.github.chriexpe.papo.compose.ui.icons.VisibilityOff
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The composer's Attach (papo-compose-design §6): a tap opens the photo picker, which needs no
 * media permission; a hold grows File, Camera, Photos and videos and Embed above it (hold, slide,
 * let go). A corner mark says a hold has more; TalkBack offers every source as an action. Picked
 * files go to the composer's tray; Embed opens the custom card editor ([onEmbed]).
 */
@Composable
internal fun AttachButton(
    composer: ConversationComposer,
    enabled: Boolean,
    onEmbed: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val coroutines = rememberCoroutineScope()
    var cameraPath by rememberSaveable { mutableStateOf("") }
    var cameraName by rememberSaveable { mutableStateOf("") }
    fun keep(uris: List<Uri>) {
        uris.forEach { uri ->
            runCatching {
                context.contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            }
        }
        composer.attach(context, uris)
    }
    val gallery =
        rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(10)) {
            keep(it)
        }
    val files =
        rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) {
            keep(it)
        }
    val camera =
        rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { accepted ->
            val path = cameraPath
            cameraPath = ""
            if (path.isEmpty()) return@rememberLauncherForActivityResult
            val file = File(path)
            if (accepted)
                composer.attach(
                    context,
                    listOf(
                        FileProvider.getUriForFile(context, "${context.packageName}.files", file)
                    ),
                    name = cameraName,
                    ownedFile = file,
                )
            else file.delete()
        }
    fun openGallery() {
        runCatching {
            gallery.launch(
                PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo)
            )
        }
    }
    fun openFiles() {
        runCatching { files.launch(arrayOf("*/*")) }
            .onFailure { composer.note(ui(R.string.no_file_picker_is_available_on_this_device)) }
    }
    fun openCamera() {
        coroutines.launch {
            val file =
                withContext(Dispatchers.IO) {
                    File(context.cacheDir, "captures")
                        .apply { mkdirs() }
                        .let { File.createTempFile("photo-", ".jpg", it) }
                }
            cameraPath = file.absolutePath
            cameraName = captureName("Photo", "jpg")
            try {
                camera.launch(
                    FileProvider.getUriForFile(
                        context,
                        "${context.packageName}.files",
                        file,
                    )
                )
            } catch (_: Exception) {
                file.delete()
                cameraPath = ""
                composer.note(ui(R.string.no_camera_app_is_available_on_this_device))
            }
        }
    }
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val icon: @Composable (ImageVector) -> Unit = { image ->
        Icon(image, null, Modifier.size(20.dp), tint = colors.textSecondary)
    }
    val sources =
        listOf(
            HoldTarget("file", ui(R.string.attach_file), { icon(Icons.Outlined.Description) }) {
                openFiles()
            },
            HoldTarget("camera", ui(R.string.attach_camera), { icon(Icons.Outlined.PhotoCamera) }) {
                openCamera()
            },
            HoldTarget("gallery", ui(R.string.attach_gallery), { icon(Icons.Outlined.Image) }) {
                openGallery()
            },
            HoldTarget("embed", ui(R.string.attach_embed), { icon(Icons.Outlined.ViewAgenda) }) {
                onEmbed()
            },
        )
    HoldStackButton(
        sources,
        onTap = ::openGallery,
        tapLabel = ui(R.string.attach_label),
        modifier = modifier.size(ATTACH_SIDE).testTag("composer-attach"),
        enabled = enabled,
    ) { open ->
        GlassPill(Modifier.fillMaxSize(), shape = look.pillShape) {
            Box(
                Modifier.fillMaxSize()
                    .background(if (open) colors.accentSoft else Color.Transparent),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    Icons.Outlined.Image,
                    null,
                    Modifier.size(22.dp),
                    tint = if (enabled) colors.textSecondary else colors.textMuted,
                )
                // The corner mark: the keyboard's sign that a hold has more (§6).
                Canvas(Modifier.align(Alignment.BottomEnd).padding(9.dp).size(6.dp)) {
                    val path =
                        androidx.compose.ui.graphics.Path().apply {
                            moveTo(size.width, 0f)
                            lineTo(size.width, size.height)
                            lineTo(0f, size.height)
                            close()
                        }
                    drawPath(path, colors.textMuted)
                }
            }
        }
    }
}

/** Attach's side: a 48 squircle beside the text pill (§6). */
internal val ATTACH_SIDE = 48.dp

/** The tray: one tile per file, in order; a tile opens its options, its ✕ removes it. */
@Composable
internal fun PendingAttachments(
    tiles: List<ComposerTile>,
    enabled: Boolean,
    edit: (ComposerTile) -> Unit,
    remove: (ComposerTile) -> Unit,
    preparation: (ComposerTile) -> FfiPreparationState?,
) {
    if (tiles.isEmpty()) return
    Row(
        Modifier.fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        tiles.forEach { tile ->
            PendingAttachmentTile(
                tile,
                preparation(tile),
                enabled,
                edit = { edit(tile) },
                remove = { remove(tile) },
            )
        }
    }
}

/** Compact tiles leave room for several files; the thumbnail opens the options sheet. */
@Composable
private fun PendingAttachmentTile(
    tile: ComposerTile,
    preparation: FfiPreparationState?,
    enabled: Boolean,
    edit: () -> Unit,
    remove: () -> Unit,
) {
    Column(
        Modifier.width(104.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.surfaceContainer)
            .clickable(enabled = enabled, role = Role.Button, onClick = edit)
            .semantics { contentDescription = ui(R.string.attachment_options_named, tile.filename) }
            .padding(6.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box(Modifier.fillMaxWidth().height(72.dp)) {
            AttachmentThumbnail(tile, tile.spoiler, Modifier.fillMaxSize())
            if (tile.copying)
                CircularProgressIndicator(
                    Modifier.align(Alignment.Center).size(20.dp),
                    strokeWidth = 2.dp,
                )
            PreparationRing(preparation, Modifier.align(Alignment.Center))
            FilledTonalIconButton(
                onClick = remove,
                enabled = enabled,
                shape = RoundedCornerShape(10.dp),
                modifier = Modifier.align(Alignment.TopEnd).size(32.dp),
            ) {
                Icon(
                    Icons.Outlined.Close,
                    ui(R.string.remove_named, tile.filename),
                    Modifier.size(18.dp),
                )
            }
        }
        Text(
            tile.filename,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.labelSmall,
        )
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            PreparationLine(
                preparation,
                if (tile.sizeBytes >= 0) attachmentSize(tile.sizeBytes) else "",
                trimmed = tile.edit.trim != null,
                modifier = Modifier.weight(1f),
            )
            if (tile.spoiler)
                Icon(
                    Icons.Outlined.VisibilityOff,
                    ui(R.string.attachment_spoiler),
                    Modifier.size(12.dp),
                )
            if (tile.anonymized)
                Icon(
                    Icons.Outlined.Shield,
                    ui(R.string.attachment_metadata_removed),
                    Modifier.size(12.dp),
                )
        }
    }
}

internal fun captureName(prefix: String, extension: String) =
    "$prefix ${SimpleDateFormat("yyyy-MM-dd HH.mm.ss", Locale.ROOT).format(Date())}.$extension"
