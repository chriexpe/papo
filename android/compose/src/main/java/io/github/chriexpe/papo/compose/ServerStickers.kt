@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.hazeSource
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** A sticker name the backend takes. */
private val STICKER_NAME = Regex("[A-Za-z0-9_+\\-]{1,32}")

/** A sticker name from a file's: its stem, lowercased, other characters as dashes (as before). */
private fun stickerName(file: String) =
    file
        .substringBeforeLast('.')
        .lowercase()
        .map { if (it.isLetterOrDigit() && it.code < 128 || it == '_' || it == '-') it else '-' }
        .joinToString("")
        .trim('-')
        .take(32)
        .ifBlank { "sticker" }

/**
 * The server's stickers (custom emoji): Add sticker as a row, then the stickers as tiles, each with
 * Delete, which asks first. Add sticker frames a still picture in the image editor with its name
 * and how it will look, an animated GIF only takes a name (the SDK keeps it as it is, desktop's
 * rule), and each sticker can be deleted.
 */
@Composable
internal fun ServerStickers(scope: AccountScope, calls: AdminCalls) {
    val context = LocalContext.current
    val coroutines = rememberCoroutineScope()
    var picture by remember { mutableStateOf<EditorPicture?>(null) }
    var delete by remember { mutableStateOf<String?>(null) }
    var opening by remember { mutableStateOf(false) }
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            if (uri == null) return@rememberLauncherForActivityResult
            opening = true
            coroutines.launch {
                try {
                    picture = scope.stagePicture(context, uri)
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (_: Exception) {
                    calls.error = ui(R.string.couldn_t_open_this_image)
                } finally {
                    opening = false
                }
            }
        }
    val stickers = scope.emojis.values.sortedBy { it.name.lowercase() }
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    SettingsLazyColumn(Modifier.hazeSource(LocalHaze.current).testTag("admin-stickers")) {
        item {
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.add_sticker),
                        summary = ui(R.string.sticker_upload_description),
                        icon = Icons.Outlined.AddPhotoAlternate,
                        onClick = {
                            if (!calls.busy && !opening)
                                picker.launch(
                                    arrayOf("image/png", "image/jpeg", "image/gif", "image/webp")
                                )
                        },
                    )
                }
            }
        }
        if (opening)
            item {
                LinearProgressIndicator(
                    Modifier.fillMaxWidth(),
                    color = colors.accent,
                    trackColor = colors.well,
                )
            }
        if (stickers.isEmpty()) item { SettingsNote(ui(R.string.no_server_stickers_yet)) }
        items(stickers.chunked(3), key = { it.first().id }) { row ->
            Row(
                Modifier.fillMaxWidth().padding(top = look.spaceSm),
                horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
            ) {
                row.forEach { sticker ->
                    Column(
                        Modifier.weight(1f)
                            .clip(RoundedCornerShape(look.blockOuter))
                            .background(colors.surfaceTile)
                            .padding(look.spaceSm),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Box(
                            Modifier.height(72.dp).fillMaxWidth(),
                            contentAlignment = Alignment.Center,
                        ) {
                            CustomEmojiGlyph(sticker.id, ":${sticker.name}:", 56)
                        }
                        Text(
                            ":${sticker.name}:",
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            style = look.type.small,
                            color = colors.textSecondary,
                        )
                        IconButton(enabled = !calls.busy, onClick = { delete = sticker.id }) {
                            Icon(
                                Icons.Outlined.DeleteOutline,
                                ui(R.string.delete_sticker_1_s, sticker.name),
                                tint = colors.textMuted,
                            )
                        }
                    }
                }
                repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
        item { SettingsNote(ui(R.string.sticker_rename_description)) }
    }
    picture?.let { chosen ->
        var name by remember(chosen) { mutableStateOf(stickerName(chosen.name)) }
        val valid = STICKER_NAME.matches(name)
        val close = {
            picture = null
            chosen.staged.release()
        }
        suspend fun create(edit: PictureEdit) {
            scope.session
                .operations()
                .createEmojiFromImage(name, chosen.staged, edit.turns.toUByte(), edit.crop)
            calls.note(ui(R.string.sticker_added))
        }
        ImageEditor(
            chosen,
            ImageUse.Emoji,
            onDismiss = close,
            details = { crop, aspect, turns ->
                StickerDetails(scope, chosen, crop, aspect, turns, name) { name = it }
            },
            canSave = valid,
            saveLabel = ui(R.string.save_sticker),
        ) { edit ->
            create(edit)
        }
    }
    delete?.let { id ->
        val sticker = scope.emojis[id]
        AdministrationDelete(
            ui(R.string.delete_named, ":${sticker?.name.orEmpty()}:"),
            ui(R.string.delete_sticker_confirmation),
            calls.busy,
            calls.error,
            { delete = null },
        ) {
            calls.run(ui(R.string.sticker_deleted), done = { delete = null }) {
                scope.session.operations().deleteEmoji(id)
            }
        }
    }
}

/** A sticker's name, and how it will look in a message and in the picker (as before). */
@Composable
private fun ColumnScope.StickerDetails(
    scope: AccountScope,
    picture: EditorPicture,
    crop: CropFrame,
    aspect: Float,
    turns: Int,
    name: String,
    onName: (String) -> Unit,
) {
    val me = scope.account.userId
    val myName = scope.memberName(me).orEmpty()
    OutlinedTextField(
        name,
        onName,
        Modifier.fillMaxWidth().testTag("sticker-name"),
        label = { Text(ui(R.string.sticker_name)) },
        prefix = { Text(":") },
        suffix = { Text(":") },
        singleLine = true,
        isError = !STICKER_NAME.matches(name),
        supportingText = { Text(ui(R.string.up_to_32_letters_numbers_or)) },
    )
    Column(
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(PapoTheme.look.blockOuter))
            .background(PapoTheme.colors.surfaceTile)
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(ui(R.string.in_conversation), style = MaterialTheme.typography.labelLarge)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                UserAvatar(me, myName)
                Column {
                    Text(myName, style = MaterialTheme.typography.titleSmall)
                    CroppedPicture(
                        picture.preview,
                        crop,
                        Modifier.width(72.dp).aspectRatio(aspect),
                        pictureAspect = TurnedSize.of(picture.width, picture.height, turns).aspect,
                        turns = turns,
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(ui(R.string.like_this))
                        CroppedPicture(
                            picture.preview,
                            crop,
                            Modifier.height(22.dp).aspectRatio(aspect),
                            pictureAspect =
                                TurnedSize.of(picture.width, picture.height, turns).aspect,
                            turns = turns,
                        )
                    }
                }
            }
            Text(ui(R.string.in_the_picker), style = MaterialTheme.typography.labelLarge)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                CroppedPicture(
                    picture.preview,
                    crop,
                    Modifier.width(48.dp).aspectRatio(aspect).clip(RoundedCornerShape(10.dp)),
                    pictureAspect = TurnedSize.of(picture.width, picture.height, turns).aspect,
                    turns = turns,
                )
                Text(
                    ":$name:",
                    Modifier.align(Alignment.CenterVertically),
                    style = MaterialTheme.typography.bodySmall,
                )
            }
        }
    }
}
