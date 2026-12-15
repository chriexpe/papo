// Settings › General (papo-compose-design §2.5): Language (a sheet with a checked list), Confirm
// external links and Trusted domains ›, and Save media to. Every value is this device's.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material.icons.Icons
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ChosenCheck
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.Folder
import io.github.chriexpe.papo.compose.ui.icons.Language
import io.github.chriexpe.papo.compose.ui.icons.Restore
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The languages offered, by tag ("" follows the system), with their names in themselves. */
private val LANGUAGES: List<Pair<String, String?>> =
    listOf("" to null, "pt-BR" to "Português (Brasil)", "en" to "English")

/** A language's name: its own, or System's in the app's language. */
private fun languageName(tag: String): String =
    LANGUAGES.firstOrNull { it.first == tag }?.second ?: ui(R.string.system)

@Composable
internal fun GeneralSettings(
    onBack: () -> Unit,
    onOpen: (String) -> Unit,
    feedback: (String) -> Unit,
) {
    val prefs = LocalClientPreferences.current
    val context = LocalContext.current
    val configuration = LocalConfiguration.current
    val language = remember(configuration) { AppLanguage.selected(context) }
    val folder = rememberDownloadFolder(feedback)
    var choosingLanguage by remember { mutableStateOf(false) }
    SettingsPage(
        ui(R.string.general),
        onBack,
        Modifier.testTag("general-settings"),
        scope = ui(R.string.scope_device),
    ) {
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.language),
                    icon = Icons.Outlined.Language,
                    end = RowEnd.Choice(languageName(language)),
                    target = "language",
                    onClick = { choosingLanguage = true },
                )
            }
        }
        RowGroup(label = ui(R.string.links_group)) {
            row {
                SettingRow(
                    ui(R.string.confirm_external_links),
                    summary = ui(R.string.ask_before_opening_an_unfamiliar_website),
                    end =
                        RowEnd.Switch(prefs.boolean("confirm-external-links")) {
                            prefs.set("confirm-external-links", it)
                        },
                    target = "confirm-external-links",
                )
            }
            row {
                SettingRow(
                    ui(R.string.trusted_domains),
                    summary = ui(R.string.manage_websites_that_open_without_confirmation),
                    end = RowEnd.Opens(prefs.trustedDomains.size.takeIf { it > 0 }?.toString()),
                    target = "trusted-domains",
                    onClick = { onOpen(SettingsPages.TRUSTED_DOMAINS) },
                )
            }
        }
        RowGroup(label = ui(R.string.downloads)) {
            row {
                SettingRow(
                    ui(R.string.save_media_to),
                    summary = folder.label,
                    icon = Icons.Outlined.Folder,
                    end = RowEnd.Opens(),
                    target = "download-folder",
                    onClick = folder.choose,
                )
            }
            if (folder.custom)
                row {
                    SettingRow(
                        ui(R.string.use_downloads_papo),
                        summary = ui(R.string.return_to_the_default_android_folder),
                        icon = Icons.Outlined.Restore,
                        target = "download-reset",
                        onClick = folder.reset,
                    )
                }
        }
        SettingsNote(ui(R.string.download_folder_description))
    }
    if (choosingLanguage) LanguageSheet { choosingLanguage = false }
}

/** Language: a checked list; a choice applies at once and closes the sheet. */
@Composable
internal fun LanguageSheet(onDismiss: () -> Unit) {
    val context = LocalContext.current
    val configuration = LocalConfiguration.current
    val selected = remember(configuration) { AppLanguage.selected(context) }
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    PapoSheet(onDismiss = onDismiss, title = ui(R.string.language), rows = true) {
        Column(
            Modifier.selectableGroup().testTag("language-settings"),
            verticalArrangement = Arrangement.spacedBy(look.spaceSm),
        ) {
            SettingsNote(ui(R.string.language_description))
            RowGroup {
                LANGUAGES.forEach { (tag, _) ->
                    row {
                        SettingRow(
                            languageName(tag),
                            Modifier.testTag("language-${tag.ifEmpty { "system" }}"),
                            selected = tag == selected,
                            onClick = {
                                onDismiss()
                                if (tag != selected) AppLanguage.choose(context, tag)
                            },
                        ) {
                            ChosenCheck(tag == selected)
                        }
                    }
                }
            }
        }
    }
}
