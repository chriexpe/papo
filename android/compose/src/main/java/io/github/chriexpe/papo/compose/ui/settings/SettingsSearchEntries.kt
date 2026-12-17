// What settings search finds (papo-compose-design §2.5): one entry per setting, its page, words
// and current value. The pages themselves and the navigation are ClientSettings'.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import io.github.chriexpe.papo.compose.BuildConfig
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.server.labelId
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.theme
import io.github.chriexpe.papo.compose.ui.theme.themeChoice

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
        SettingsPages.VOICE -> ui(R.string.voice_and_video)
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
    voiceEntries().forEach(::add)
    add(
        SettingEntry(
            "camera-background",
            SettingsPages.VOICE,
            ui(R.string.camera_effect_background),
            ui(R.string.camera_effect_hint),
            ui(R.string.camera_effect_blur) + " " + ui(R.string.camera_quality),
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
        )
        .forEach { title ->
            add(
                SettingEntry(
                    "shape",
                    SettingsPages.APPEARANCE,
                    ui(title),
                    ui(R.string.shape_and_type),
                    "font size density compact airy balanced",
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
    add(
        SettingEntry(
            "glass",
            SettingsPages.APPEARANCE,
            ui(R.string.glass),
            ui(R.string.glass_sub),
            "translucency transparency blur frosted solid opaque vidro desfoque transparência",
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
            "mention-when-replying",
            SettingsPages.CONVERSATIONS,
            ui(R.string.mention_when_replying),
            ui(R.string.mention_when_replying_summary, serverName),
            "reply ping notify @ responder notificar",
        )
    )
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
            "card-links",
            SettingsPages.CONVERSATIONS,
            ui(R.string.card_link_setting),
            ui(R.string.card_link_setting_summary),
            "link card address url preview endereço cartão",
        )
    )
    add(
        SettingEntry(
            "video-storage",
            SettingsPages.CONVERSATIONS,
            ui(R.string.video_storage),
            ui(R.string.video_storage_summary),
            "video storage space cache disk armazenamento espaço",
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
