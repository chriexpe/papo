// One custom card's form in the embed editor: its texts on the well, the Author and footer, Media
// and Fields sections as tiles that open in place. What the values mean is the SDK's.

@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiEmbedFieldInput
import com.papo.sdk.generated.FfiEmbedInput
import com.papo.sdk.generated.FfiEmbedMediaInput
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.composer.EmbedFile
import io.github.chriexpe.papo.compose.composer.attachedMedia
import io.github.chriexpe.papo.compose.composer.linkedMedia
import io.github.chriexpe.papo.compose.composer.scalars
import io.github.chriexpe.papo.compose.composer.typed
import io.github.chriexpe.papo.compose.composer.withAuthor
import io.github.chriexpe.papo.compose.composer.withFooter
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.PapoSwitch
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.AttachFile
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.icons.ExpandLess
import io.github.chriexpe.papo.compose.ui.icons.ExpandMore
import io.github.chriexpe.papo.compose.ui.icons.Image
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

private val VIDEO_TYPES = listOf("video/mp4", "video/webm", "video/ogg")
private val PICTURE_TYPES = listOf("image/png", "image/jpeg", "image/webp", "image/gif")

/** One card's form, in the established order and sections. */
@Composable
internal fun EmbedForm(
    d: FfiEmbedInput,
    files: List<EmbedFile>,
    onChange: (FfiEmbedInput) -> Unit,
) {
    EmbedText(d.title, R.string.embed_title, 256) { onChange(d.copy(title = typed(it))) }
    EmbedText(d.description, R.string.embed_description, 4192, multiline = true) {
        onChange(d.copy(description = typed(it)))
    }
    EmbedText(d.url, R.string.embed_url, 2048) { onChange(d.copy(url = typed(it))) }
    EmbedText(d.color, R.string.embed_color, 7) { onChange(d.copy(color = typed(it))) }
    EmbedText(d.siteName, R.string.embed_site, 256) { onChange(d.copy(siteName = typed(it))) }
    EmbedSection(ui(R.string.embed_author_footer)) {
        EmbedText(d.author?.name, R.string.embed_author, 256) {
            onChange(d.withAuthor(name = typed(it)))
        }
        EmbedText(d.author?.url, R.string.embed_author_url, 2048) {
            onChange(d.withAuthor(url = typed(it)))
        }
        EmbedText(d.author?.iconUrl, R.string.embed_author_icon, 2048) {
            onChange(d.withAuthor(icon = typed(it)))
        }
        EmbedText(d.footer?.text, R.string.embed_footer, 2048, multiline = true) {
            onChange(d.withFooter(typed(it)))
        }
    }
    EmbedSection(ui(R.string.embed_media)) {
        Text(
            ui(R.string.embed_media_note),
            Modifier.padding(horizontal = PapoTheme.look.spaceXs),
            style = PapoTheme.look.type.small,
            color = PapoTheme.colors.textMuted,
        )
        EmbedImageInput(ui(R.string.embed_image), d.image, files) { onChange(d.copy(image = it)) }
        EmbedImageInput(ui(R.string.embed_thumbnail), d.thumbnail, files) {
            onChange(d.copy(thumbnail = it))
        }
        EmbedText(d.video?.url, R.string.embed_video, 2048) { url ->
            onChange(
                d.copy(
                    video =
                        typed(url)?.let {
                            linkedMedia(it, d.video?.mimeType ?: VIDEO_TYPES.first())
                        }
                )
            )
        }
        d.video?.let { video ->
            // Three fixed values: a segmented control (§3).
            SegmentedControl(
                VIDEO_TYPES,
                video.mimeType,
                label = { it.removePrefix("video/").uppercase() },
                onSelect = { onChange(d.copy(video = video.copy(mimeType = it))) },
            )
        }
    }
    val fields = d.fields.orEmpty()
    EmbedSection(ui(R.string.embed_fields, fields.size)) {
        fields.forEachIndexed { index, field ->
            fun update(next: FfiEmbedFieldInput) =
                onChange(d.copy(fields = fields.toMutableList().also { it[index] = next }))
            // Each field after the first starts under a line of its own.
            if (index > 0)
                Box(Modifier.fillMaxWidth().height(1.dp).background(PapoTheme.colors.lineSubtle))
            EmbedText(field.name, R.string.embed_field_name, 256) { update(field.copy(name = it)) }
            EmbedText(field.value, R.string.embed_field_value, 1024, multiline = true) {
                update(field.copy(value = it))
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Row(
                    Modifier.weight(1f)
                        .clip(PapoTheme.look.pillShape)
                        .toggleable(
                            field.inline == true,
                            role = Role.Switch,
                            onValueChange = { update(field.copy(inline = it)) },
                        )
                        .heightIn(min = 48.dp)
                        .padding(horizontal = PapoTheme.look.spaceXs),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(PapoTheme.look.spaceMd),
                ) {
                    Text(
                        ui(R.string.embed_field_inline),
                        Modifier.weight(1f),
                        style = PapoTheme.look.type.body,
                        color = PapoTheme.colors.textPrimary,
                    )
                    PapoSwitch(field.inline == true)
                }
                IconButton(
                    onClick = {
                        onChange(d.copy(fields = fields.filterIndexed { i, _ -> i != index }))
                    }
                ) {
                    Icon(
                        Icons.Outlined.DeleteOutline,
                        ui(R.string.embed_remove_field),
                        tint = PapoTheme.colors.textSecondary,
                    )
                }
            }
        }
        if (fields.size < 25)
            EmbedAction(ui(R.string.embed_add_field), Icons.Outlined.Add) {
                onChange(d.copy(fields = fields + FfiEmbedFieldInput("", "", false)))
            }
    }
}

/**
 * A section of the form as a tile that opens in place: its title and ⌄, then its fields on the
 * well.
 */
@Composable
private fun EmbedSection(title: String, content: @Composable ColumnScope.() -> Unit) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var expanded by rememberSaveable { mutableStateOf(false) }
    Column(
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(look.blockOuter))
            .background(colors.surfaceTile)
    ) {
        Row(
            Modifier.fillMaxWidth()
                .clickable(
                    onClickLabel =
                        ui(if (expanded) R.string.embed_collapse else R.string.embed_expand)
                ) {
                    expanded = !expanded
                }
                .heightIn(min = 56.dp)
                .padding(horizontal = look.spaceLg),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                title,
                Modifier.weight(1f),
                style = look.type.bodyMedium,
                color = colors.textPrimary,
            )
            Icon(
                if (expanded) Icons.Outlined.ExpandLess else Icons.Outlined.ExpandMore,
                null,
                tint = colors.textMuted,
            )
        }
        if (expanded)
            Column(
                Modifier.padding(horizontal = look.spaceLg).padding(bottom = look.spaceLg),
                verticalArrangement = Arrangement.spacedBy(look.spaceMd),
                content = content,
            )
    }
}

/** A text of the card: its name above, the field on the well, and its count against [limit]. */
@Composable
private fun EmbedText(
    value: String?,
    label: Int,
    limit: Int,
    multiline: Boolean = false,
    onChange: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val text = value.orEmpty()
    val over = text.scalars() > limit
    Column(verticalArrangement = Arrangement.spacedBy(look.spaceXs)) {
        Row(Modifier.padding(horizontal = look.spaceXs)) {
            Text(
                ui(label),
                Modifier.weight(1f),
                style = look.type.captionMedium,
                color = colors.textMuted,
            )
            if (text.isNotEmpty())
                Text(
                    "${text.scalars()} / $limit",
                    style = look.type.caption,
                    color = if (over) colors.danger else colors.textMuted,
                )
        }
        WellField(
            text,
            onChange,
            ui(label),
            Modifier.testTag("embed-field-$label"),
            singleLine = !multiline,
            minLines = if (multiline) 3 else 1,
            maxLines = if (multiline) 8 else 1,
        )
    }
}

/** An action inside a section, in the link colour: Add field, Use attached image. */
@Composable
private fun EmbedAction(label: String, icon: ImageVector, onClick: () -> Unit) {
    Row(
        Modifier.clip(PapoTheme.look.pillShape)
            .clickable(role = Role.Button, onClick = onClick)
            .heightIn(min = 44.dp)
            .padding(horizontal = PapoTheme.look.spaceXs),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(PapoTheme.look.spaceSm),
    ) {
        Icon(icon, null, Modifier.size(18.dp), tint = PapoTheme.colors.link)
        Text(label, style = PapoTheme.look.type.bodyMedium, color = PapoTheme.colors.link)
    }
}

/**
 * An image or thumbnail: an HTTPS address on the well, or an attached picture shown by name with ✕;
 * Use attached image opens the pictures attached to the message in a sheet.
 */
@Composable
private fun EmbedImageInput(
    label: String,
    value: FfiEmbedMediaInput?,
    files: List<EmbedFile>,
    onChange: (FfiEmbedMediaInput?) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var choosing by remember { mutableStateOf(false) }
    Text(
        label,
        Modifier.padding(horizontal = look.spaceXs),
        style = look.type.captionMedium,
        color = colors.textMuted,
    )
    val attached = value?.attachmentName
    if (!attached.isNullOrEmpty())
        Row(
            Modifier.fillMaxWidth()
                .clip(RoundedCornerShape(look.pillCorner(48.dp)))
                .background(colors.well)
                .heightIn(min = 48.dp)
                .padding(start = look.spaceLg),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Outlined.Image, null, Modifier.size(18.dp), tint = colors.textSecondary)
            Text(
                attached,
                Modifier.weight(1f).padding(horizontal = look.spaceSm),
                style = look.type.body,
                color = colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            IconButton(onClick = { onChange(null) }) {
                Icon(Icons.Outlined.Close, ui(R.string.remove), tint = colors.textSecondary)
            }
        }
    else
        WellField(
            value?.url.orEmpty(),
            { url -> onChange(typed(url)?.let { linkedMedia(it) }) },
            ui(R.string.embed_https_image),
        )
    val choices = files.filter {
        it.mime in PICTURE_TYPES && files.count { other -> other.name == it.name } == 1
    }
    if (choices.isNotEmpty())
        EmbedAction(ui(R.string.embed_use_attachment), Icons.Outlined.AttachFile) {
            choosing = true
        }
    if (choosing)
        PapoSheet(
            onDismiss = { choosing = false },
            title = ui(R.string.embed_use_attachment),
            rows = true,
        ) {
            RowGroup {
                choices.forEach { file ->
                    row {
                        SettingRow(
                            file.shown,
                            icon = Icons.Outlined.Image,
                            selected = file.name == attached,
                            onClick = {
                                choosing = false
                                onChange(attachedMedia(file.name, file.mime))
                            },
                        )
                    }
                }
            }
        }
}
