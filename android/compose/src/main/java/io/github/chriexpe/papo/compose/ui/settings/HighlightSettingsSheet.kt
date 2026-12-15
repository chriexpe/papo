// Settings › Conversations › Message highlights (papo-compose-design §4; `docs/design.md` §4,
// Highlights): which highlight is shown, its colour as bare swatches, and whether a role mention
// takes the role's colour. The preview draws the highlight as the timeline does, a background with
// no bar. The colours stay stored as `#RRGGBB` under their keys; the palette turns them into hues.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.Swatch
import io.github.chriexpe.papo.compose.ui.common.SwatchRow
import io.github.chriexpe.papo.compose.ui.conversation.SheetLabel
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** A highlight the sheet sets: its key, short and full names, default and example. */
private enum class HighlightKind(
    val key: String,
    val shortId: Int,
    val nameId: Int,
    val fallback: String,
    val exampleId: Int,
) {
    Mention(
        "highlight-direct",
        R.string.highlight_short_mention,
        R.string.highlight_direct,
        "#E7A147",
        R.string.highlight_example_direct,
    ),
    Reply(
        "highlight-reply",
        R.string.highlight_short_reply,
        R.string.highlight_reply,
        "#65A8ED",
        R.string.highlight_example_reply,
    ),
    Role(
        "highlight-role",
        R.string.highlight_short_role,
        R.string.highlight_role,
        "#A78BFA",
        R.string.highlight_example_role,
    ),
}

/** The colours offered, as Android always stored them, with their spoken names. */
private val HIGHLIGHT_COLOURS =
    listOf(
        "#E7A147" to R.string.colour_amber,
        "#65A8ED" to R.string.colour_blue,
        "#A78BFA" to R.string.colour_violet,
        "#6DB89C" to R.string.colour_green,
        "#E2778C" to R.string.colour_pink,
        "#D7BF62" to R.string.colour_yellow,
    )

@Composable
internal fun HighlightSettingsSheet(onDismiss: () -> Unit) {
    val prefs = LocalClientPreferences.current
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var kind by remember { mutableStateOf(HighlightKind.Mention) }
    PapoSheet(
        onDismiss = onDismiss,
        title = ui(R.string.message_highlighting),
        onDone = onDismiss,
        rows = true,
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).testTag("highlight-settings"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            val highlight =
                when (kind) {
                    HighlightKind.Mention -> colors.highlightMention
                    HighlightKind.Reply -> colors.highlightReply
                    HighlightKind.Role -> colors.highlightRoleMention
                }
            Column(
                Modifier.fillMaxWidth()
                    .clip(RoundedCornerShape(look.blockOuter))
                    .background(highlight)
                    .padding(look.spaceLg)
                    .testTag("highlight-preview"),
                verticalArrangement = Arrangement.spacedBy(look.spaceXs),
            ) {
                Text(
                    ui(R.string.highlight_example_author),
                    style = look.type.bodyStrong,
                    color = colors.textPrimary,
                )
                Text(ui(kind.exampleId), style = look.type.body, color = colors.textPrimary)
            }
            SegmentedControl(
                HighlightKind.entries,
                kind,
                label = { ui(it.shortId) },
                onSelect = { kind = it },
            )
            SheetLabel(ui(kind.nameId))
            val stored = prefs.string(kind.key, kind.fallback)
            SwatchRow(
                HIGHLIGHT_COLOURS.map { (hex, name) ->
                    Swatch.Solid(Color(android.graphics.Color.parseColor(hex)), ui(name))
                },
                selected = HIGHLIGHT_COLOURS.indexOfFirst { it.first == stored }.takeIf { it >= 0 },
                onSelect = { prefs.set(kind.key, HIGHLIGHT_COLOURS[it].first) },
            )
            RowGroup {
                row {
                    val on = prefs.boolean("highlight-use-role-color", true)
                    SettingRow(
                        ui(R.string.highlight_use_role_color),
                        summary = ui(R.string.highlight_use_role_color_description),
                        end = RowEnd.Switch(on) { prefs.set("highlight-use-role-color", it) },
                    )
                }
            }
        }
    }
}
