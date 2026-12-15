@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

// Server settings › Emoji (docs/design.md §8: what the backend calls custom emoji; "stickers" in
// the old client): Add emoji, and the server's emoji with Delete. Cropping is the image editor's.

package io.github.chriexpe.papo.compose.ui.server

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.AddPhotoAlternate
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.media.CropFrame
import io.github.chriexpe.papo.compose.ui.media.CroppedPicture
import io.github.chriexpe.papo.compose.ui.media.EditorPicture
import io.github.chriexpe.papo.compose.ui.media.ImageEditor
import io.github.chriexpe.papo.compose.ui.media.ImageUse
import io.github.chriexpe.papo.compose.ui.media.PictureEdit
import io.github.chriexpe.papo.compose.ui.media.TurnedSize
import io.github.chriexpe.papo.compose.ui.media.stagePicture
import io.github.chriexpe.papo.compose.ui.messages.CustomEmojiGlyph
import io.github.chriexpe.papo.compose.ui.messages.emoji
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.SettingsLazyColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** An emoji name the backend takes. */
private val EMOJI_NAME = Regex("[A-Za-z0-9_+\\-]{1,32}")

/** An emoji name from a file's: its stem, lowercased, other characters as dashes (as before). */
private fun emojiName(file: String) =
    file
        .substringBeforeLast('.')
        .lowercase()
        .map { if (it.isLetterOrDigit() && it.code < 128 || it == '_' || it == '-') it else '-' }
        .joinToString("")
        .trim('-')
        .take(32)
        .ifBlank { "emoji" }

/**
 * The server's custom emoji: Add emoji as a row, then the emoji as tiles, each with Delete, which
 * asks first. Add emoji frames a still picture in the image editor with its name and how it will
 * look; an animated GIF only takes a name (the SDK keeps it as it is, desktop's rule).
 */
@Composable
internal fun ServerEmoji(scope: AccountScope, calls: AdminCalls) {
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
    val emoji = scope.emojis.values.sortedBy { it.name.lowercase() }
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    SettingsLazyColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("admin-emoji")) {
        item {
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.add_emoji),
                        summary = ui(R.string.emoji_upload_description),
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
        if (emoji.isEmpty()) item { SettingsNote(ui(R.string.no_server_emoji_yet)) }
        items(emoji.chunked(3), key = { it.first().id }) { row ->
            Row(
                Modifier.fillMaxWidth().padding(top = look.spaceSm),
                horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
            ) {
                row.forEach { one ->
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
                            CustomEmojiGlyph(one.id, ":${one.name}:", 56)
                        }
                        Text(
                            ":${one.name}:",
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            style = look.type.small,
                            color = colors.textSecondary,
                        )
                        IconButton(enabled = !calls.busy, onClick = { delete = one.id }) {
                            Icon(
                                Icons.Outlined.DeleteOutline,
                                ui(R.string.delete_emoji_1_s, one.name),
                                tint = colors.textMuted,
                            )
                        }
                    }
                }
                repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
        item { SettingsNote(ui(R.string.emoji_rename_description)) }
    }
    picture?.let { chosen ->
        var name by remember(chosen) { mutableStateOf(emojiName(chosen.name)) }
        val valid = EMOJI_NAME.matches(name)
        val close = {
            picture = null
            chosen.staged.release()
        }
        suspend fun create(edit: PictureEdit) {
            scope.session
                .operations()
                .createEmojiFromImage(name, chosen.staged, edit.turns.toUByte(), edit.crop)
            calls.note(ui(R.string.emoji_added))
        }
        ImageEditor(
            chosen,
            ImageUse.Emoji,
            onDismiss = close,
            details = { crop, aspect, turns ->
                AddEmojiDetails(scope, chosen, crop, aspect, turns, name) { name = it }
            },
            canSave = valid,
            saveLabel = ui(R.string.save_emoji),
        ) { edit ->
            create(edit)
        }
    }
    delete?.let { id ->
        val doomed = scope.emojis[id]
        AdministrationDelete(
            ui(R.string.delete_named, ":${doomed?.name.orEmpty()}:"),
            ui(R.string.delete_emoji_confirmation),
            calls.busy,
            calls.error,
            { delete = null },
        ) {
            calls.run(ui(R.string.emoji_deleted), done = { delete = null }) {
                scope.session.operations().deleteEmoji(id)
            }
        }
    }
}

/** A new emoji's name, and how it will look in a message and in the picker (as before). */
@Composable
private fun ColumnScope.AddEmojiDetails(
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
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    Column(verticalArrangement = Arrangement.spacedBy(look.spaceXs)) {
        WellField(
            name,
            onName,
            ui(R.string.emoji_name),
            Modifier.testTag("emoji-name"),
            keyboard = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Done),
        )
        // The rule, in `danger` once the name breaks it.
        SettingsNote(
            ui(R.string.up_to_32_letters_numbers_or),
            color = if (EMOJI_NAME.matches(name)) colors.textMuted else colors.danger,
        )
    }
    Column(
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(look.blockOuter))
            .background(colors.surfaceTile)
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(
                ui(R.string.in_conversation),
                style = look.type.captionMedium,
                color = colors.textMuted,
            )
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                UserAvatar(me, myName)
                Column {
                    Text(myName, style = look.type.bodyStrong, color = colors.textPrimary)
                    CroppedPicture(
                        picture.preview,
                        crop,
                        Modifier.width(72.dp).aspectRatio(aspect),
                        pictureAspect = TurnedSize.of(picture.width, picture.height, turns).aspect,
                        turns = turns,
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            ui(R.string.like_this),
                            style = look.type.body,
                            color = colors.textPrimary,
                        )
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
            Text(
                ui(R.string.in_the_picker),
                style = look.type.captionMedium,
                color = colors.textMuted,
            )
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
                    style = look.type.small,
                    color = colors.textSecondary,
                )
            }
        }
    }
}
