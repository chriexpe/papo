// The camera background's rows (papo-compose-design §7.7, after the desktop's gallery under Test
// camera): the gallery (Off, Blur, Hills, Dusk, your saved images and Add image, each a 16 : 9
// tile with its name, the chosen one ticked, a saved one not in use with Remove), the line under
// it, Blur strength while Blur is chosen, and Background quality. What each tap asks of the SDK is
// `CameraBackgroundModel`'s.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCameraEffectQuality
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ChosenCheck
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.PapoSlider
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.AddPhotoAlternate
import io.github.chriexpe.papo.compose.ui.icons.BlurOn
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.icons.HideImage
import io.github.chriexpe.papo.compose.ui.icons.ImageNotSupported
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlin.math.roundToInt

/** Tiles to a row of the gallery on a phone. */
private const val TILES_PER_ROW = 3

/** A tile's picture shape, as the desktop's thumbnails. */
private const val TILE_ASPECT = 16f / 9f

/** The quality choices, lightest first, with their names. */
private val QUALITIES =
    listOf(
        FfiCameraEffectQuality.LIGHT to R.string.camera_quality_light,
        FfiCameraEffectQuality.AUTO to R.string.camera_quality_auto,
        FfiCameraEffectQuality.FULL to R.string.camera_quality_full,
    )

/** The camera background for the signed-in client; nothing where this phone has no processing. */
@Composable
internal fun CameraBackgroundSetting() {
    rememberCameraBackground(readyClient())?.let { CameraBackgroundSetting(it) }
}

/** The gallery, Blur strength and Background quality, as rows of the page's blocks. */
@Composable
internal fun CameraBackgroundSetting(model: CameraBackgroundModel) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var choosingQuality by remember { mutableStateOf(false) }
    val state = model.state ?: return
    RowGroup(label = ui(R.string.camera_effect_background)) {
        row {
            Column(
                Modifier.fillMaxWidth()
                    .clip(rowShape())
                    .background(colors.surfaceTile)
                    .then(settingTarget("camera-background"))
                    .padding(horizontal = look.spaceLg, vertical = look.spaceMd)
                    .testTag("camera-background"),
                verticalArrangement = Arrangement.spacedBy(look.spaceMd),
            ) {
                Gallery(model)
                Text(
                    ui(model.hint),
                    style = look.type.caption,
                    color = if (model.failure != null) colors.danger else colors.textMuted,
                )
            }
        }
        if (model.chosen == BackgroundChoice.Blur)
            row {
                PapoSlider(
                    ui(R.string.camera_effect_strength),
                    model.blur.toFloat(),
                    0f..100f,
                    1f,
                    "${model.blur} %",
                    onChange = { model.moveBlur(it.roundToInt()) },
                    Modifier.clip(rowShape())
                        .background(colors.surfaceTile)
                        .padding(horizontal = look.spaceLg, vertical = look.spaceMd)
                        .testTag("camera-blur"),
                )
            }
        row {
            SettingRow(
                ui(R.string.camera_quality),
                summary = ui(R.string.camera_quality_sub),
                end = RowEnd.Choice(ui(qualityName(state.quality))),
                target = "camera-quality",
                onClick = { choosingQuality = true },
            )
        }
    }
    if (choosingQuality)
        PapoSheet(
            onDismiss = { choosingQuality = false },
            title = ui(R.string.camera_quality),
            rows = true,
        ) {
            RowGroup {
                QUALITIES.forEach { (quality, name) ->
                    row {
                        SettingRow(
                            ui(name),
                            Modifier.testTag("camera-quality-${quality.name.lowercase()}"),
                            selected = quality == state.quality,
                            onClick = {
                                model.setQuality(quality)
                                choosingQuality = false
                            },
                        ) {
                            ChosenCheck(quality == state.quality)
                        }
                    }
                }
            }
        }
}

private fun qualityName(quality: FfiCameraEffectQuality): Int =
    QUALITIES.firstOrNull { it.first == quality }?.second ?: R.string.camera_quality_auto

/** Off, Blur, the pictures and Add image, three to a row. */
@Composable
private fun Gallery(model: CameraBackgroundModel) {
    val look = PapoTheme.look
    val context = LocalContext.current
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
            if (uri != null) model.add(context, uri)
        }
    val chosen = model.chosen
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val gap = look.spaceMd
        val width = (maxWidth - gap * (TILES_PER_ROW - 1)) / TILES_PER_ROW
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(gap),
            verticalArrangement = Arrangement.spacedBy(gap),
        ) {
            Tile(
                ui(R.string.camera_effect_off),
                chosen == BackgroundChoice.Off,
                Modifier.width(width),
                icon = Icons.Outlined.HideImage,
                onClick = { model.choose(BackgroundChoice.Off) },
            )
            Tile(
                ui(R.string.camera_effect_blur),
                chosen == BackgroundChoice.Blur,
                Modifier.width(width),
                icon = Icons.Outlined.BlurOn,
                onClick = { model.choose(BackgroundChoice.Blur) },
            )
            var number = 0
            model.pictures.forEach { picture ->
                val choice = picture.choice
                val name =
                    when (choice) {
                        BackgroundChoice.Hills -> ui(R.string.camera_effect_hills)
                        BackgroundChoice.Dusk -> ui(R.string.camera_effect_dusk)
                        else -> ui(R.string.camera_effect_image, ++number)
                    }
                val active = chosen == choice
                Tile(
                    name,
                    active,
                    Modifier.width(width),
                    picture = picture,
                    enabled = picture.thumbnail != null && !model.busy,
                    onRemove =
                        (choice as? BackgroundChoice.Saved)
                            ?.takeIf { !active && !model.busy && model.picking != it.id }
                            ?.let { saved -> { model.remove(saved.id) } },
                    onClick = { model.choose(choice) },
                )
            }
            Tile(
                ui(R.string.camera_effect_choose),
                false,
                Modifier.width(width).testTag("camera-background-add"),
                icon = Icons.Outlined.AddPhotoAlternate,
                enabled = !model.busy,
                onClick = { picker.launch("image/*") },
            )
        }
    }
}

/**
 * One choice: a 16 : 9 frame (the picture's thumbnail, or [icon] on the well), ringed in the accent
 * when [active], and its name under it with a tick, or Remove for a saved image not in use.
 */
@Composable
private fun Tile(
    name: String,
    active: Boolean,
    modifier: Modifier = Modifier,
    picture: BackgroundPicture? = null,
    icon: ImageVector? = null,
    enabled: Boolean = true,
    onRemove: (() -> Unit)? = null,
    onClick: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val shape = RoundedCornerShape(look.radiusControl)
    Column(modifier, verticalArrangement = Arrangement.spacedBy(look.spaceXs)) {
        Box(
            Modifier.fillMaxWidth()
                .aspectRatio(TILE_ASPECT)
                .clip(shape)
                .background(colors.well)
                .border(
                    if (active) 2.dp else 1.dp,
                    if (active) colors.accent else colors.lineStrong,
                    shape,
                )
                .semantics { selected = active }
                .clickable(enabled = enabled, role = Role.RadioButton, onClickLabel = name) {
                    onClick()
                },
            contentAlignment = Alignment.Center,
        ) {
            val thumbnail = picture?.thumbnail
            when {
                thumbnail != null ->
                    Image(
                        thumbnail,
                        contentDescription = name,
                        modifier = Modifier.fillMaxWidth().aspectRatio(TILE_ASPECT),
                        contentScale = ContentScale.Crop,
                    )
                picture != null ->
                    Icon(Icons.Outlined.ImageNotSupported, name, tint = colors.textMuted)
                icon != null -> Icon(icon, name, tint = colors.textSecondary)
            }
        }
        Row(
            Modifier.fillMaxWidth().heightIn(min = 44.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (active)
                Icon(
                    Icons.Outlined.Check,
                    contentDescription = null,
                    Modifier.padding(end = look.spaceXs).size(18.dp),
                    tint = colors.accent,
                )
            Text(
                name,
                Modifier.weight(1f),
                style = look.type.caption,
                color = colors.textPrimary,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            when {
                active -> Unit
                onRemove != null ->
                    IconButton(onClick = onRemove, Modifier.size(44.dp)) {
                        Icon(
                            Icons.Outlined.DeleteOutline,
                            ui(R.string.camera_effect_remove, name),
                            Modifier.size(18.dp),
                            tint = colors.textSecondary,
                        )
                    }
            }
        }
    }
}
