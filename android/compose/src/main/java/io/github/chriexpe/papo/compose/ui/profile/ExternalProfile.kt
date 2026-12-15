// A bridged or app author's card, opened from a message they wrote: the same card as a person's
// (`PersonProfile`), with the app badge and where they come from, then their page and Copy name.

package io.github.chriexpe.papo.compose.ui.profile

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.AppBadge
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ContentCopy
import io.github.chriexpe.papo.compose.ui.icons.automirrored.OpenInNew
import io.github.chriexpe.papo.compose.ui.messages.MessageItem
import io.github.chriexpe.papo.compose.ui.messages.WebhookAvatar
import io.github.chriexpe.papo.compose.ui.messages.markdownHref
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** A bridged or app author's card: who they are, where from, their page and Copy name. */
@Composable
internal fun ExternalProfileSheet(message: MessageItem, onDismiss: () -> Unit) {
    val author = message.external ?: return
    val name = author.name ?: ui(R.string.someone)
    val uriHandler = LocalUriHandler.current
    val clipboard = LocalClipboardManager.current
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var copied by remember(author) { mutableStateOf(false) }
    val page = author.profileUrl?.let { markdownHref("", it) }
    PapoSheet(onDismiss, rows = true) {
        Column(
            Modifier.fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .testTag("external-profile"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            ProfileCard(
                banner = null,
                picture = { WebhookAvatar(message, it) },
                presence = null,
                name = name,
                handle = author.source?.let { ui(R.string.via_provider, it) },
                status = null,
                badge = { AppBadge() },
            )
            SettingsNote(ui(R.string.this_identity_is_provided_by_an_app_integration))
            RowGroup {
                if (page != null)
                    row {
                        SettingRow(
                            ui(R.string.open_external_profile),
                            icon = Icons.AutoMirrored.Outlined.OpenInNew,
                            onClick = { runCatching { uriHandler.openUri(page) } },
                        )
                    }
                row {
                    SettingRow(
                        if (copied) ui(R.string.copied_name) else ui(R.string.copy_name),
                        icon = Icons.Outlined.ContentCopy,
                        onClick = {
                            clipboard.setText(AnnotatedString(name))
                            copied = true
                        },
                    )
                }
            }
        }
    }
}
