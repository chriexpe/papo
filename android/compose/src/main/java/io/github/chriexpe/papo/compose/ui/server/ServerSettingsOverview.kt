@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiServerCapabilities
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.everyone
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.session.uiQuantity
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.rowGroupItems
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.Badge
import io.github.chriexpe.papo.compose.ui.icons.EmojiEmotions
import io.github.chriexpe.papo.compose.ui.icons.History
import io.github.chriexpe.papo.compose.ui.icons.PeopleOutline
import io.github.chriexpe.papo.compose.ui.icons.Tag
import io.github.chriexpe.papo.compose.ui.icons.Webhook
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.SettingsLazyColumn
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop

/** A page's row on the overview: its name, its state in one line, its icon. */
private class OverviewRow(
    val page: ServerPage,
    val title: String,
    val summary: String,
    val icon: ImageVector,
)

/**
 * Server settings' first page: the search, the server's card, then a row for each page the account
 * may use (desktop's capability rules), each with its state in one line.
 */
@Composable
internal fun ServerSettingsOverview(
    scope: AccountScope,
    identity: ServerIdentity,
    can: FfiServerCapabilities?,
    query: String,
    onQuery: (String) -> Unit,
    openHit: (ServerSettingHit) -> Unit,
    open: (ServerPage) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val server = scope.metadata?.server
    val people = server?.memberCount?.toInt() ?: scope.members.everyone.size
    val rows =
        if (can == null) emptyList()
        else
            listOfNotNull(
                OverviewRow(
                        ServerPage.General,
                        uiLabel("General"),
                        ui(R.string.name_picture_and_server_access),
                        Icons.Outlined.Settings,
                    )
                    .takeIf { ServerPage.General.allowed(can) },
                OverviewRow(
                        ServerPage.Channels,
                        uiLabel("Channels"),
                        ui(
                            R.string.label_1_s_channels_and_categories,
                            scope.channels.rows.items.size,
                        ),
                        Icons.Outlined.Tag,
                    )
                    .takeIf { ServerPage.Channels.allowed(can) },
                OverviewRow(
                        ServerPage.Roles,
                        uiLabel("Roles"),
                        ui(
                            R.string.roles_summary,
                            uiQuantity(R.plurals.role_count, scope.roles.size),
                        ),
                        Icons.Outlined.Badge,
                    )
                    .takeIf { ServerPage.Roles.allowed(can) },
                OverviewRow(
                        ServerPage.People,
                        uiLabel("People"),
                        ui(R.string.server_access_and_moderation),
                        Icons.Outlined.PeopleOutline,
                    )
                    .takeIf { ServerPage.People.allowed(can) },
                OverviewRow(
                        ServerPage.Emoji,
                        uiLabel("Emoji"),
                        uiQuantity(R.plurals.server_emoji_count, scope.emojis.size),
                        Icons.Outlined.EmojiEmotions,
                    )
                    .takeIf { ServerPage.Emoji.allowed(can) },
                OverviewRow(
                        ServerPage.Webhooks,
                        ui(R.string.webhooks),
                        ui(R.string.webhooks_summary),
                        Icons.Outlined.Webhook,
                    )
                    .takeIf { ServerPage.Webhooks.allowed(can) },
                OverviewRow(
                        ServerPage.Audit,
                        uiLabel("Audit"),
                        ui(R.string.who_changed_what),
                        Icons.Outlined.History,
                    )
                    .takeIf { ServerPage.Audit.allowed(can) },
            )
    SettingsLazyColumn(
        Modifier.glassBackdrop(LocalHaze.current).testTag("server-settings-overview")
    ) {
        item { ServerSettingsSearchField(query, onQuery) }
        if (query.isNotBlank()) {
            serverSettingsResults(serverSettingHits(scope, can), query, openHit)
            return@SettingsLazyColumn
        }
        item {
            Row(
                Modifier.fillMaxWidth()
                    .padding(top = look.spaceSm, bottom = look.spaceSm)
                    .clip(RoundedCornerShape(look.blockOuter))
                    .background(colors.surfaceTile)
                    .padding(look.spaceLg),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
            ) {
                ServerIcon(identity.name, identity.icon)
                Column {
                    Text(identity.name, style = look.type.title, color = colors.textPrimary)
                    Text(
                        "${if (server?.public != false) ui(R.string.public_server_label) else ui(R.string.private_server_label)} · ${administrationPeople(people)}",
                        style = look.type.small,
                        color = colors.textMuted,
                    )
                }
            }
        }
        rowGroupItems(rows, key = { it.page }) { row ->
            SettingRow(
                row.title,
                summary = row.summary,
                icon = row.icon,
                end = RowEnd.Opens(),
                onClick = { open(row.page) },
            )
        }
    }
}
