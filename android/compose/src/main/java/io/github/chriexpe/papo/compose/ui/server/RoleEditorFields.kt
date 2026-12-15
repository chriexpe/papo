// A role's colour and permissions as its page shows them (`docs/design.md` §8, D11's role colour):
// the colours as one row of swatches that scrolls sideways (No colour, the palette, then a custom
// swatch that opens the colour field for one colour, with the hex to type), and the eight
// permissions in the desktop's order. Saving is the role page's.

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiRolePermissions
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.BackgroundColour
import io.github.chriexpe.papo.compose.design.LinearColour
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ColourDisc
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.ScrollingSwatchRow
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.Swatch
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.common.fieldColour
import io.github.chriexpe.papo.compose.ui.settings.settingTarget
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import java.util.Locale
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/** The palette's colours, as before. */
internal val ROLE_SWATCHES =
    listOf("#FF6338", "#F6BB00", "#2CB34A", "#32BDF1", "#168BFF", "#8454FF", "#F24691", "#99999F")

private val HEX_COLOR = Regex("#[0-9a-fA-F]{6}")

/** The most chroma the field's edge stands for, as `ColourDisc` draws it. */
private const val FIELD_CHROMA = 0.15f

/** The colour field's widest in this sheet. */
private val FIELD_MOST = 240.dp

internal fun roleColor(value: String?) = runCatching {
    Color(android.graphics.Color.parseColor(value))
}
    .getOrDefault(Color.Gray)

/** A permission on a role's page: its name, its search target, and how it reads and changes. */
internal class RolePermission(
    val labelId: Int,
    val target: String,
    val of: (FfiRolePermissions) -> Boolean,
    val with: (FfiRolePermissions, Boolean) -> FfiRolePermissions,
)

/** The eight permissions, in the desktop's order. */
internal val ROLE_PERMISSIONS =
    listOf(
        RolePermission(
            R.string.manage_server,
            "role-manage-server",
            { it.manageServer == true },
            { p, on -> p.copy(manageServer = on) },
        ),
        RolePermission(
            R.string.manage_channels,
            "role-manage-channels",
            { it.manageChannels == true },
            { p, on -> p.copy(manageChannels = on) },
        ),
        RolePermission(
            R.string.manage_roles,
            "role-manage-roles",
            { it.manageRoles == true },
            { p, on -> p.copy(manageRoles = on) },
        ),
        RolePermission(
            R.string.manage_webhooks,
            "role-manage-webhooks",
            { it.manageWebhooks == true },
            { p, on -> p.copy(manageWebhooks = on) },
        ),
        RolePermission(
            R.string.ban_people,
            "role-ban-members",
            { it.banMembers == true },
            { p, on -> p.copy(banMembers = on) },
        ),
        RolePermission(
            R.string.pin_messages,
            "role-pin-message",
            { it.pinMessage == true },
            { p, on -> p.copy(pinMessage = on) },
        ),
        RolePermission(
            R.string.mention_everyone,
            "role-everyone-message",
            { it.everyoneMessage == true },
            { p, on -> p.copy(everyoneMessage = on) },
        ),
        RolePermission(
            R.string.send_attachments,
            "role-send-attachment",
            { it.sendAttachment == true },
            { p, on -> p.copy(sendAttachment = on) },
        ),
    )

/**
 * The colour row: No colour, the palette, and the custom swatch, which shows a colour set
 * elsewhere. [onPick] gets a palette colour (null for none); [onCustom] opens the field.
 */
@Composable
internal fun RoleColourRow(color: String, onPick: (String?) -> Unit, onCustom: () -> Unit) {
    val custom = color.isNotEmpty() && ROLE_SWATCHES.none { it.equals(color, true) }
    val swatches = buildList {
        add(Swatch.None(ui(R.string.default_color)))
        ROLE_SWATCHES.forEach { add(Swatch.Solid(roleColor(it), ui(R.string.color_value, it))) }
        add(Swatch.Custom(if (custom) roleColor(color) else null, ui(R.string.custom_colour)))
    }
    val selected =
        when {
            color.isEmpty() -> 0
            custom -> swatches.lastIndex
            else -> 1 + ROLE_SWATCHES.indexOfFirst { it.equals(color, true) }
        }
    ScrollingSwatchRow(
        swatches,
        selected,
        onSelect = { index ->
            when (index) {
                0 -> onPick(null)
                swatches.lastIndex -> onCustom()
                else -> onPick(ROLE_SWATCHES[index - 1])
            }
        },
        modifier = Modifier.then(settingTarget("role-color")),
    )
}

/**
 * One colour on the field, as the Background colour sheet's (D11), with its hex to type. Save waits
 * for a whole `#RRGGBB`; a failure keeps the sheet open with one line in danger.
 */
@Composable
internal fun RoleColourSheet(
    initial: String,
    onSave: suspend (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val coroutines = rememberCoroutineScope()
    // The field keeps its selection while what is typed turns upper case.
    var field by remember {
        val start = initial.ifEmpty { ROLE_SWATCHES[4] }.uppercase(Locale.ROOT)
        mutableStateOf(TextFieldValue(start, TextRange(start.length)))
    }
    val hex = field.text
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val valid = HEX_COLOR.matches(hex)
    PapoSheet(onDismiss = onDismiss, title = ui(R.string.custom_colour), dismissible = !busy) {
        Column(verticalArrangement = Arrangement.spacedBy(look.spaceMd)) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                ColourDisc(
                    listOf(fieldPlace(if (valid) hex else ROLE_SWATCHES[4])),
                    0,
                    onSelect = {},
                    onMove = { _, colour ->
                        val moved = hexOf(fieldColour(colour))
                        field = TextFieldValue(moved, TextRange(moved.length))
                    },
                    modifier = Modifier.widthIn(max = FIELD_MOST).fillMaxWidth(),
                )
            }
            WellField(
                field,
                {
                    field = it.copy(text = it.text.uppercase(Locale.ROOT))
                    error = ""
                },
                ui(R.string.hex_color),
                enabled = !busy,
            )
            if (error.isNotBlank()) Text(error, style = look.type.small, color = colors.danger)
            SheetButton(
                ui(R.string.save),
                onClick = {
                    val chosen = hex
                    busy = true
                    coroutines.launch {
                        try {
                            onSave(chosen)
                            onDismiss()
                        } catch (cancellation: CancellationException) {
                            throw cancellation
                        } catch (_: Exception) {
                            error = ui(R.string.couldn_t_save_changes)
                        } finally {
                            busy = false
                        }
                    }
                },
                container = colors.accent,
                content = colors.accentOn,
                modifier = Modifier.fillMaxWidth(),
                enabled = valid && !busy,
                busy = busy,
            )
        }
    }
}

/** Where a hex colour sits on the field: its hue, and its chroma as how vivid. */
private fun fieldPlace(hex: String): BackgroundColour {
    val oklch =
        LinearColour.fromSrgb8(android.graphics.Color.parseColor(hex) and 0xFFFFFF).toOklch()
    return BackgroundColour(oklch.hueDegrees, (oklch.chroma / FIELD_CHROMA).coerceIn(0f, 1f))
}

/** A colour as `#RRGGBB`. */
private fun hexOf(color: Color): String =
    String.format(Locale.ROOT, "#%06X", color.toArgb() and 0xFFFFFF)
