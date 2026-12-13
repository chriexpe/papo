// The settings pages (papo-compose-design §2.5, §8): which pages there are, what settings search
// finds on them, and the navigation from the You sheet into a page and its sub-pages. Each page
// draws itself on a [SettingsPage]; the stored values are the pages'.

@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

/** The pages, by the id the You sheet, settings search and navigation use. */
internal object SettingsPages {
    const val PROFILE = "Account"
    const val PRIVACY = "Privacy"
    const val BLOCKED = "Blocked"
    const val SESSIONS = "Sessions"
    const val APPEARANCE = "Appearance"
    const val CONVERSATIONS = "Conversations"
    const val NOTIFICATIONS = "Notifications"
    const val GENERAL = "General"
    const val TRUSTED_DOMAINS = "TrustedDomains"
    const val DIAGNOSTICS = "Diagnostics"

    /** The page a sub-page is opened from, which Back returns to. */
    fun parent(page: String): String? =
        when (page) {
            BLOCKED,
            SESSIONS -> PRIVACY
            TRUSTED_DOMAINS -> GENERAL
            else -> null
        }
}

/** A page's name, as its header and a search hit show it. */
internal fun settingsPageTitle(page: String): String =
    when (page) {
        SettingsPages.PROFILE -> ui(R.string.profile)
        SettingsPages.PRIVACY -> ui(R.string.privacy_and_security)
        SettingsPages.BLOCKED -> ui(R.string.blocked_people)
        SettingsPages.SESSIONS -> ui(R.string.sessions)
        SettingsPages.APPEARANCE -> ui(R.string.appearance)
        SettingsPages.CONVERSATIONS -> ui(R.string.conversations)
        SettingsPages.NOTIFICATIONS -> ui(R.string.notifications)
        SettingsPages.GENERAL -> ui(R.string.general)
        SettingsPages.TRUSTED_DOMAINS -> ui(R.string.trusted_domains)
        SettingsPages.DIAGNOSTICS -> ui(R.string.diagnostics)
        else -> page
    }

internal data class SettingEntry(
    val id: String,
    val page: String,
    val title: String,
    val summary: String,
    val keywords: String = "",
)

internal fun searchFold(value: String) =
    java.text.Normalizer.normalize(value, java.text.Normalizer.Form.NFD)
        .replace(Regex("\\p{M}+"), "")
        .lowercase(java.util.Locale.ROOT)

internal fun settingsEntries(
    serverName: String,
    prefs: ClientPreferences,
    bannerSet: Boolean,
): List<SettingEntry> = buildList {
    add(
        SettingEntry(
            "blocked-users",
            SettingsPages.BLOCKED,
            ui(R.string.blocked_people),
            ui(R.string.blocked_people_summary),
            ui(R.string.blocked_people_keywords),
        )
    )
    add(
        SettingEntry(
            "nickname",
            SettingsPages.PROFILE,
            ui(R.string.display_name),
            ui(R.string.your_nickname_on_1_s, serverName),
            "profile name username",
        )
    )
    add(
        SettingEntry(
            "status",
            SettingsPages.PROFILE,
            ui(R.string.status_message),
            ui(R.string.a_short_message_on_your_profile),
            "profile bio",
        )
    )
    add(
        SettingEntry(
            "about",
            SettingsPages.PROFILE,
            ui(R.string.about_you),
            ui(R.string.your_profile_description),
            "bio biography",
        )
    )
    add(
        SettingEntry(
            "avatar",
            SettingsPages.PROFILE,
            ui(R.string.change_photo),
            ui(R.string.your_profile_picture),
            "avatar image",
        )
    )
    add(
        SettingEntry(
            "banner",
            SettingsPages.PROFILE,
            ui(R.string.change_banner),
            ui(R.string.your_profile_s_cover_image),
            "photo picture",
        )
    )
    if (bannerSet)
        add(
            SettingEntry(
                "remove-banner",
                SettingsPages.PROFILE,
                ui(R.string.remove_banner),
                ui(R.string.clear_your_profile_s_cover_image),
            )
        )
    add(
        SettingEntry(
            "typing",
            SettingsPages.PROFILE,
            ui(R.string.typing_phrase),
            ui(R.string.your_custom_typing_indicator),
            "is typing status",
        )
    )
    add(
        SettingEntry(
            "password",
            SettingsPages.PRIVACY,
            ui(R.string.change_password),
            ui(R.string.choose_a_new_password_for_this_server),
            "security login",
        )
    )
    add(
        SettingEntry(
            "logout",
            SettingsPages.PRIVACY,
            ui(R.string.sign_out),
            ui(R.string.end_this_account_s_session_on_1_s, serverName),
            "logout security",
        )
    )
    add(
        SettingEntry(
            "sessions",
            SettingsPages.SESSIONS,
            ui(R.string.active_sessions),
            ui(R.string.review_and_end_signed_in_sessions),
            "devices connections security",
        )
    )
    add(
        SettingEntry(
            "language",
            SettingsPages.GENERAL,
            ui(R.string.language),
            ui(R.string.portugu_s_brasil_and_english),
            ui(R.string.idioma_portugu_s_ingles_english_language),
        )
    )
    add(
        SettingEntry(
            "confirm-external-links",
            SettingsPages.GENERAL,
            ui(R.string.confirm_external_links),
            ui(R.string.ask_before_opening_an_unfamiliar_website),
            "browser links privacy",
        )
    )
    add(
        SettingEntry(
            "trusted-domains",
            SettingsPages.TRUSTED_DOMAINS,
            ui(R.string.trusted_domains),
            ui(R.string.manage_websites_that_open_without_confirmation),
            "browser links privacy domain",
        )
    )
    add(
        SettingEntry(
            "theme",
            SettingsPages.APPEARANCE,
            ui(R.string.theme),
            prefs.themeChoice.label,
            "light dark system colors graphite oled",
        )
    )
    add(
        SettingEntry(
            "background",
            SettingsPages.APPEARANCE,
            ui(R.string.background_colour),
            ui(R.string.colour_strength),
            "tint hue preset harmony color cor fundo",
        )
    )
    add(
        SettingEntry(
            "accent",
            SettingsPages.APPEARANCE,
            ui(R.string.accent),
            ui(prefs.accent.labelId),
            "color colour cor destaque",
        )
    )
    // The sliders live in the Shape and type sheet: a hit lands on the row that opens it.
    listOf(
            R.string.shape_and_type,
            R.string.account_text_size,
            R.string.roundness,
            R.string.spacing,
            R.string.glass,
        )
        .forEach { title ->
            add(
                SettingEntry(
                    "shape",
                    SettingsPages.APPEARANCE,
                    ui(title),
                    ui(R.string.shape_and_type),
                    "font size density compact airy balanced translucency blur",
                )
            )
        }
    add(
        SettingEntry(
            "system-font",
            SettingsPages.APPEARANCE,
            ui(R.string.use_system_font),
            ui(R.string.use_system_font_sub),
            "inter typeface fonte",
        )
    )
    conversationSwitches.forEach { item ->
        add(
            SettingEntry(
                item.key,
                SettingsPages.CONVERSATIONS,
                item.title,
                "${uiLabel(if(prefs.boolean(item.key,item.default)) "On" else "Off")} · ${item.summary}",
            )
        )
    }
    add(
        SettingEntry(
            "compact-videos",
            SettingsPages.CONVERSATIONS,
            ui(R.string.compact_videos),
            ui(R.string.compact_videos_summary),
            "video compress compact size compactar tamanho",
        )
    )
    add(
        SettingEntry(
            "anonymize-new-attachments",
            SettingsPages.PRIVACY,
            ui(R.string.anonymize_new_attachments),
            ui(R.string.anonymize_new_attachments_summary),
            "anonymize metadata location privacy anonimizar metadados localização",
        )
    )
    add(
        SettingEntry(
            "highlight-colors",
            SettingsPages.CONVERSATIONS,
            ui(R.string.message_highlighting),
            ui(R.string.highlight_settings_description),
            "mention reply role colour color destaque",
        )
    )
    add(
        SettingEntry(
            "message-density",
            SettingsPages.APPEARANCE,
            ui(R.string.message_density),
            ui(prefs.messageAppearance.density.labelId),
            "extra compact messages normal comfortable spacing espaçamento mensagens compactas",
        )
    )
    add(
        // In the Message spacing sheet: the hit lands on the row that opens it.
        SettingEntry(
            "message-density",
            SettingsPages.APPEARANCE,
            ui(R.string.message_grouping),
            ui(R.string.message_grouping_description),
            "group consecutive agrupar",
        )
    )
    add(
        SettingEntry(
            "notifications-enabled",
            SettingsPages.NOTIFICATIONS,
            ui(R.string.message_notifications),
            ui(R.string.messages_and_mentions_on_this_device),
            "alerts push firebase",
        )
    )
    add(
        SettingEntry(
            "notification-permission",
            SettingsPages.NOTIFICATIONS,
            ui(R.string.android_notification_settings),
            ui(R.string.permission_sound_and_notification_channel),
            ui(R.string.alerts_push),
        )
    )
    add(
        SettingEntry(
            "notification-delivery",
            SettingsPages.NOTIFICATIONS,
            ui(R.string.background_delivery),
            ui(R.string.push_and_periodic_message_checks),
            "firebase",
        )
    )
    add(
        SettingEntry(
            "download-folder",
            SettingsPages.GENERAL,
            ui(R.string.save_media_to),
            prefs.string("download-label").ifBlank { "Downloads/Papo" },
            ui(R.string.download_downloads_folder_files_storage_location),
        )
    )
    if (prefs.string("download-tree").isNotBlank())
        add(
            SettingEntry(
                "download-reset",
                SettingsPages.GENERAL,
                ui(R.string.use_downloads_papo),
                ui(R.string.return_to_the_default_android_download_folder),
                "save location reset",
            )
        )
    add(
        SettingEntry(
            "reconnect",
            SettingsPages.DIAGNOSTICS,
            ui(R.string.reconnect),
            ui(R.string.refresh_the_connection_and_server_state),
            "offline network",
        )
    )
    add(
        SettingEntry(
            "cache",
            SettingsPages.DIAGNOSTICS,
            ui(R.string.clear_media_cache),
            ui(R.string.remove_reusable_images_audio_and_video),
            "storage space disk GIF sticker avatar",
        )
    )
    add(
        SettingEntry(
            "version",
            SettingsPages.DIAGNOSTICS,
            ui(R.string.papo_for_android),
            BuildConfig.VERSION_NAME,
            "about version build",
        )
    )
    add(
        SettingEntry(
            "android",
            SettingsPages.DIAGNOSTICS,
            ui(R.string.android_app_settings),
            ui(R.string.permissions_storage_and_system_preferences),
            "system",
        )
    )
}

/**
 * A settings page, opened from the You sheet at [page], with [target] the row a search led to: the
 * row is brought into view and briefly lit. A sub-page opens over its page, and Back returns to it;
 * Back from the first page leaves settings ([onBack]).
 */
@Composable
internal fun ClientSettings(
    scope: AccountScope,
    serverName: String,
    page: String,
    target: String,
    measure: suspend () -> com.papo.sdk.generated.FfiDiskReport,
    clearMedia: suspend () -> Unit,
    onBack: () -> Unit,
    onLogout: () -> Unit,
) {
    val snackbar = remember { SnackbarHostState() }
    val coroutines = rememberCoroutineScope()
    val feedback: (String) -> Unit = { message ->
        coroutines.launch { snackbar.showSnackbar(message) }
    }
    // A search hit on a sub-page opens it over its page, so Back lands where a tap would have.
    // Saved as the ids joined by "/", which a saved state holds as it is.
    var saved by
        rememberSaveable(page) {
            mutableStateOf(listOfNotNull(SettingsPages.parent(page), page).joinToString("/"))
        }
    val stack = saved.split("/")
    val current = stack.last()
    val back: () -> Unit = {
        if (stack.size > 1) saved = stack.dropLast(1).joinToString("/") else onBack()
    }
    // A search hit lights its row once: after a step away, the page comes back unlit.
    var targetShown by rememberSaveable(page, target) { mutableStateOf(false) }
    val open: (String) -> Unit = {
        targetShown = true
        saved = "$saved/$it"
    }
    val accountScope = ui(R.string.you_account_on, serverName)
    BackHandler { back() }
    CompositionLocalProvider(
        LocalSettingTarget provides if (current == page && !targetShown) target else ""
    ) {
        Box(Modifier.fillMaxSize().testTag("client-settings")) {
            when (current) {
                SettingsPages.PROFILE -> ProfileSettings(scope, accountScope, back, feedback)
                SettingsPages.PRIVACY ->
                    PrivacySettings(scope, serverName, accountScope, back, open, onLogout, feedback)
                SettingsPages.BLOCKED -> BlockedPeopleSettings(scope, accountScope, back)
                SettingsPages.SESSIONS -> SessionSettings(scope, accountScope, back, feedback)
                SettingsPages.APPEARANCE -> AppearanceSettings(back)
                SettingsPages.CONVERSATIONS -> ConversationSettings(back)
                SettingsPages.NOTIFICATIONS -> NotificationSettings(scope, back)
                SettingsPages.GENERAL -> GeneralSettings(back, open, feedback)
                SettingsPages.TRUSTED_DOMAINS -> TrustedDomainSettings(back)
                SettingsPages.DIAGNOSTICS ->
                    DiagnosticSettings(scope, serverName, measure, clearMedia, back, feedback)
            }
            SnackbarHost(
                snackbar,
                Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(12.dp),
            )
        }
    }
}
