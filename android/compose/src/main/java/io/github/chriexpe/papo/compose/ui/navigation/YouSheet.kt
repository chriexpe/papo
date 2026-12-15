// You (papo-compose-design §2.5): a tall sheet from the top pill's avatar. Your card as others see
// it, presence as a segmented control, the settings search, then the settings pages as rows in two
// groups. A row or a search hit opens its page; the pages are `ClientSettings`'. Presence is saved
// through the SDK as the Profile page saved it.

package io.github.chriexpe.papo.compose.ui.navigation

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiPresenceMark
import com.papo.sdk.generated.FfiUpdateStatusRequest
import com.papo.sdk.generated.displayName
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.downloadLocation
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SearchWell
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ChatBubbleOutline
import io.github.chriexpe.papo.compose.ui.icons.Mic
import io.github.chriexpe.papo.compose.ui.icons.MonitorHeart
import io.github.chriexpe.papo.compose.ui.icons.NotificationsNone
import io.github.chriexpe.papo.compose.ui.icons.Palette
import io.github.chriexpe.papo.compose.ui.icons.Tune
import io.github.chriexpe.papo.compose.ui.profile.PersonBanner
import io.github.chriexpe.papo.compose.ui.profile.PresenceDot
import io.github.chriexpe.papo.compose.ui.server.labelId
import io.github.chriexpe.papo.compose.ui.settings.SettingEntry
import io.github.chriexpe.papo.compose.ui.settings.SettingsPages
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.labelId
import io.github.chriexpe.papo.compose.ui.settings.searchFold
import io.github.chriexpe.papo.compose.ui.settings.settingsEntries
import io.github.chriexpe.papo.compose.ui.settings.settingsPageTitle
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.themeChoice
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** The status the backend takes for a presence: none for available (its default). */
internal fun FfiPresenceMark.wire(): String? =
    when (this) {
        FfiPresenceMark.AWAY -> "away"
        FfiPresenceMark.BUSY -> "busy"
        else -> null
    }

/** The presences offered, in §2.5's order. */
private val PRESENCES =
    listOf(FfiPresenceMark.AVAILABLE, FfiPresenceMark.AWAY, FfiPresenceMark.BUSY)

/**
 * The You sheet for [scope]'s account on [serverName]. [onPage] opens a settings page, with the row
 * a search hit names (empty for the page's top).
 */
@Composable
internal fun YouSheet(
    scope: AccountScope,
    shown: ShownServer,
    serverName: String,
    onPage: (page: String, target: String) -> Unit,
    onDismiss: () -> Unit,
) {
    val look = PapoTheme.look
    val prefs = LocalClientPreferences.current
    var query by rememberSaveable { mutableStateOf("") }
    PapoSheet(
        onDismiss = onDismiss,
        title = ui(R.string.you_title),
        onDone = onDismiss,
        rows = true,
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).testTag("you-sheet"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            YouCard(scope, shown) { onPage(SettingsPages.PROFILE, "") }
            PresenceChoice(scope)
            SettingsSearchField(query, { query = it })
            if (query.isBlank()) SettingsGroups(serverName, onPage)
            else
                SettingsHits(
                    settingsEntries(
                        serverName,
                        prefs,
                        bannerSet = scope.profile(scope.account.userId)?.bannerMedia != null,
                    ),
                    query,
                    onPage,
                )
        }
    }
}

/** Your card as others see it (§2.5); a tap edits the profile. */
@Composable
private fun YouCard(scope: AccountScope, shown: ShownServer, onEdit: () -> Unit) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val me = scope.account.userId
    val profile = scope.profile(me)
    val name =
        scope.memberName(me)
            ?: shown.account?.let { displayName(it.displayName, it.username) }.orEmpty()
    val username = shown.account?.username.orEmpty()
    val status = profile?.statusMessage.orEmpty()
    Column(
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(look.blockOuter))
            .background(colors.surfaceTile)
            .clickable(
                role = Role.Button,
                onClickLabel = ui(R.string.edit_profile),
                onClick = onEdit,
            )
            .testTag("you-card")
    ) {
        PersonBanner(scope, profile?.bannerMedia, Modifier.fillMaxWidth().height(64.dp))
        Row(
            Modifier.fillMaxWidth().padding(look.spaceLg),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
        ) {
            Box(Modifier.size(56.dp)) {
                UserAvatar(me, name, Modifier.size(56.dp))
                PresenceDot(
                    scope.presence(me),
                    Modifier.align(Alignment.BottomEnd),
                    small = true,
                    ring = colors.surfaceTile,
                )
            }
            Column(Modifier.weight(1f)) {
                Text(name, style = look.type.title, color = colors.textPrimary, maxLines = 1)
                Text(
                    listOf("@$username", status).filter { it.isNotBlank() }.joinToString(" · "),
                    style = look.type.small,
                    color = colors.textMuted,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Icon(Icons.Outlined.Edit, null, Modifier.size(20.dp), tint = colors.textSecondary)
        }
    }
}

/** Presence (§2.5): Available · Away · Busy, each with its shape; saved as the server confirms. */
@Composable
private fun PresenceChoice(scope: AccountScope) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val current = scope.presence(scope.account.userId)
    SegmentedControl(
        PRESENCES,
        current,
        label = { ui(it.labelId) },
        onSelect = { value ->
            if (busy || value == current) return@SegmentedControl
            busy = true
            error = ""
            scope.work.launch {
                try {
                    scope.session.operations().updateStatus(FfiUpdateStatusRequest(value.wire()))
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (_: Exception) {
                    error = ui(R.string.couldn_t_save_changes)
                } finally {
                    busy = false
                }
            }
        },
        enabled = !busy,
        leading = { PresenceDot(it, Modifier, small = true) },
        modifier = Modifier.testTag("you-presence"),
    )
    if (error.isNotBlank())
        Text(
            error,
            Modifier.padding(horizontal = look.spaceXs),
            style = look.type.small,
            color = colors.danger,
        )
}

private val FfiPresenceMark.labelId: Int
    get() =
        when (this) {
            FfiPresenceMark.AWAY -> R.string.presence_away
            FfiPresenceMark.BUSY -> R.string.presence_busy
            else -> R.string.presence_available
        }

/** A settings search: a 48 field on the well, saying [placeholder] while empty. */
@Composable
internal fun SettingsSearchField(
    query: String,
    onChange: (String) -> Unit,
    placeholder: String = ui(R.string.you_search),
    clearLabel: String = ui(R.string.clear_settings_search),
    modifier: Modifier = Modifier,
) {
    SearchWell(
        query,
        onChange,
        placeholder,
        clearLabel,
        modifier,
        fieldModifier = Modifier.testTag("settings-search"),
    )
}

/**
 * The pages as rows in §2.5's two groups, each with a line icon, its name and its state in one line
 * (`docs/design.md` §8).
 */
@Composable
private fun SettingsGroups(serverName: String, onPage: (String, String) -> Unit) {
    val prefs = LocalClientPreferences.current
    val context = androidx.compose.ui.platform.LocalContext.current
    RowGroup(label = ui(R.string.you_account_on, serverName)) {
        row {
            PageRow(
                SettingsPages.PROFILE,
                ui(R.string.profile_photo_nickname_status),
                Icons.Outlined.Person,
                onPage,
            )
        }
        row {
            PageRow(
                SettingsPages.PRIVACY,
                ui(R.string.privacy_summary),
                Icons.Outlined.Lock,
                onPage,
            )
        }
    }
    RowGroup(label = ui(R.string.you_app)) {
        row {
            PageRow(
                SettingsPages.APPEARANCE,
                "${prefs.themeChoice.label} · ${ui(prefs.accent.labelId)}",
                Icons.Outlined.Palette,
                onPage,
            )
        }
        row {
            PageRow(
                SettingsPages.CONVERSATIONS,
                ui(R.string.conversations_summary),
                Icons.Outlined.ChatBubbleOutline,
                onPage,
            )
        }
        row {
            PageRow(
                SettingsPages.NOTIFICATIONS,
                ui(R.string.messages_mentions_and_android_delivery),
                Icons.Outlined.NotificationsNone,
                onPage,
            )
        }
        row {
            PageRow(
                SettingsPages.VOICE,
                ui(R.string.voice_summary),
                Icons.Outlined.Mic,
                onPage,
            )
        }
        row {
            PageRow(
                SettingsPages.GENERAL,
                ui(R.string.general_summary, downloadLocation(context)),
                Icons.Outlined.Tune,
                onPage,
            )
        }
        row {
            PageRow(
                SettingsPages.DIAGNOSTICS,
                ui(R.string.connection_media_cache_and_app_info),
                Icons.Outlined.MonitorHeart,
                onPage,
            )
        }
    }
}

@Composable
private fun PageRow(
    page: String,
    summary: String,
    icon: ImageVector,
    onPage: (String, String) -> Unit,
) {
    SettingRow(
        settingsPageTitle(page),
        summary = summary,
        icon = icon,
        end = RowEnd.Opens(),
        onClick = { onPage(page, "") },
    )
}

/** Every setting matching each word of [query] (accents ignored), as rows naming their page. */
@Composable
private fun SettingsHits(
    entries: List<SettingEntry>,
    query: String,
    onPage: (String, String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val words = searchFold(query).trim().split(Regex("\\s+")).filter { it.isNotBlank() }
    val hits = entries.filter { entry ->
        val haystack =
            searchFold(
                "${entry.title} ${entry.summary} ${settingsPageTitle(entry.page)} ${entry.keywords}"
            )
        words.all { haystack.contains(it) }
    }
    if (hits.isEmpty())
        Text(
            ui(R.string.no_matching_settings),
            Modifier.padding(look.spaceLg),
            style = look.type.body,
            color = colors.textMuted,
        )
    else
        RowGroup {
            hits.forEach { entry ->
                row {
                    SettingRow(
                        entry.title,
                        summary = "${settingsPageTitle(entry.page)} · ${entry.summary}",
                        end = RowEnd.Opens(),
                        onClick = { onPage(entry.page, entry.id) },
                    )
                }
            }
        }
}
