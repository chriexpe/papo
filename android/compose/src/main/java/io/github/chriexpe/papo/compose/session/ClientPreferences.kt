package io.github.chriexpe.papo.compose.session

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.*
import com.papo.sdk.generated.FfiCallSettings
import com.papo.sdk.generated.FfiCardLinkSetting
import com.papo.sdk.generated.FfiCompactVideos
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.trustedDomain
import io.github.chriexpe.papo.compose.ui.theme.AccountFontSize
import io.github.chriexpe.papo.compose.ui.theme.MessageAppearance
import io.github.chriexpe.papo.compose.ui.theme.MessageDensity
import io.github.chriexpe.papo.compose.ui.theme.UiDensity
import io.github.chriexpe.papo.compose.ui.theme.scale

/** Device preferences have one observable source; account data stays in core. */
@Stable
internal class ClientPreferences(
    private val storage: SharedPreferences? = null,
    initial: Map<String, *>? = null,
) {
    private var values by mutableStateOf(initial ?: storage?.all.orEmpty().toMap())
    private val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, _ ->
        values = storage?.all.orEmpty().toMap()
    }

    init {
        storage?.registerOnSharedPreferenceChangeListener(listener)
    }

    fun close() {
        storage?.unregisterOnSharedPreferenceChangeListener(listener)
    }

    fun boolean(key: String, default: Boolean = true) = values[key] as? Boolean ?: default

    fun string(key: String, default: String = "") = values[key] as? String ?: default

    /** A stored number, or null when the key has never been written. */
    fun float(key: String): Float? = values[key] as? Float

    fun set(key: String, value: Float) {
        storage?.edit()?.putFloat(key, value)?.apply()
        values = values + (key to value)
    }

    /** A stored whole number, or [default] when the key has never been written. */
    fun int(key: String, default: Int) = values[key] as? Int ?: default

    fun set(key: String, value: Int) {
        storage?.edit()?.putInt(key, value)?.apply()
        values = values + (key to value)
    }

    fun set(key: String, value: Boolean) {
        storage?.edit()?.putBoolean(key, value)?.apply()
        values = values + (key to value)
    }

    fun set(key: String, value: String) {
        storage?.edit()?.putString(key, value)?.apply()
        values = values + (key to value)
    }

    fun highlightColor(key: String, fallback: String): androidx.compose.ui.graphics.Color =
        runCatching {
            androidx.compose.ui.graphics.Color(
                android.graphics.Color.parseColor(string(key, fallback))
            )
        }
        .getOrElse {
            androidx.compose.ui.graphics.Color(android.graphics.Color.parseColor(fallback))
        }

    val theme
        get() = string("theme", "System")

    val glass
        get() = boolean("glass")

    val avatars
        get() = boolean("avatars")

    val timestamps
        get() = boolean("timestamps")

    val animations
        get() = boolean("animations")

    val compact
        get() = boolean("compact", false)

    val uiDensity
        get() =
            UiDensity.entries.firstOrNull { it.value == string("ui-density", "normal") }
                ?: UiDensity.Normal

    /**
     * Message text size, spacing, grouping and stacking: this device's, one value for every
     * account, as desktop keeps them (the backend cannot save one display field alone).
     */
    val messageAppearance: MessageAppearance
        get() =
            MessageAppearance(
                font = AccountFontSize.from(string("message-font", AccountFontSize.Normal.value)),
                textScale = scale.textSp / io.github.chriexpe.papo.compose.design.TYPE_BODY_SP,
                density = MessageDensity.from(string("message-density")),
                stacked = boolean("message-stacked", true),
                grouped = boolean("message-grouped", true),
            )

    fun setMessageDensity(density: MessageDensity) = set("message-density", density.value)

    fun setMessageStacked(enabled: Boolean) = set("message-stacked", enabled)

    fun setMessageGrouping(enabled: Boolean) = set("message-grouped", enabled)

    val enterToSend
        get() = boolean("enter-to-send", false)

    /**
     * Voice messages: the composer's Mic (papo-compose-design §6); this device's, on by default.
     */
    val voiceMessages
        get() = boolean("voice-messages")

    val catchUpHourglass
        get() = boolean("catch-up-hourglass")

    val openNewest
        get() = boolean("open-newest")

    val showDescription
        get() = boolean("description", false)

    /**
     * Anonymize on for files attached from now on (`docs` §14.10, Privacy and security); this
     * device's, off by default. Restored drafts keep each tile's own choice.
     */
    val anonymizeNewAttachments
        get() = boolean(ANONYMIZE_NEW_ATTACHMENTS, false)

    fun setAnonymizeNewAttachments(on: Boolean) = set(ANONYMIZE_NEW_ATTACHMENTS, on)

    /**
     * How videos attached from now on are compacted (§14.10, Conversations › Media); this device's,
     * off by default. Drafts keep each tile's own choice.
     */
    val compactVideos: CompactVideos
        get() = CompactVideos.from(string(COMPACT_VIDEOS, CompactVideos.Off.value))

    fun setCompactVideos(choice: CompactVideos) = set(COMPACT_VIDEOS, choice.value)

    /** Voice and video's settings (§7.7); this device's, the SDK's [defaults] until changed. */
    fun voiceSettings(defaults: FfiCallSettings): VoiceSettings = VoiceSettings.of(values, defaults)

    /** Join with the microphone off (§7.7): the join controls start with it off. */
    val joinMicrophoneOff
        get() = boolean(VoiceKeys.JOIN_MICROPHONE_OFF, false)

    /**
     * Links that have a card (papo-link-cards-design §2.1): whole, on one line, or given way to
     * their card. This device's, like the desktop's; In the card by default (Christian,
     * 2026-12-17).
     */
    val cardLinks: FfiCardLinkSetting
        get() =
            when (string(CARD_LINKS, "")) {
                "whole" -> FfiCardLinkSetting.WHOLE
                "one-line" -> FfiCardLinkSetting.ONE_LINE
                else -> FfiCardLinkSetting.IN_CARD
            }

    fun setCardLinks(choice: FfiCardLinkSetting) =
        set(
            CARD_LINKS,
            when (choice) {
                FfiCardLinkSetting.WHOLE -> "whole"
                FfiCardLinkSetting.ONE_LINE -> "one-line"
                FfiCardLinkSetting.IN_CARD -> "in-card"
            },
        )

    /** Video storage (Conversations › Media); this device's, 512 MB by default. */
    val videoStorage: VideoStorage
        get() = VideoStorage.from(string(VIDEO_STORAGE, VideoStorage.Default.value))

    fun setVideoStorage(choice: VideoStorage) = set(VIDEO_STORAGE, choice.value)

    val trustedDomains
        get() = runCatching {
            val items = org.json.JSONArray(string("trusted-domains", "[]"))
            (0 until items.length()).mapNotNull { trustedDomain(items.getString(it)) }.toSet()
        }
            .getOrDefault(emptySet())

    fun trust(host: String) {
        trustedDomain(host)?.let {
            set("trusted-domains", org.json.JSONArray((trustedDomains + it).sorted()).toString())
        }
    }

    fun untrust(host: String) {
        set("trusted-domains", org.json.JSONArray((trustedDomains - host).sorted()).toString())
    }
}

internal val LocalClientPreferences = compositionLocalOf { ClientPreferences() }

/** The file the device preferences are kept in. */
internal const val PREFERENCES_FILE = "compose-appearance"

private const val ANONYMIZE_NEW_ATTACHMENTS = "anonymize-new-attachments"

private const val COMPACT_VIDEOS = "compact-videos"

private const val CARD_LINKS = "card-links"

/**
 * The device preferences as they stand, read once for work outside a composition (a file being
 * attached); it follows no later change.
 */
internal fun storedClientPreferences(context: Context): ClientPreferences =
    ClientPreferences(initial = context.getSharedPreferences(PREFERENCES_FILE, 0).all.toMap())

/** The Compact videos levels (§14.10): none, the same resolution and rate, or a smaller file. */
internal enum class CompactVideos(val value: String) {
    Off("off"),
    KeepQuality("keep-quality"),
    SmallerFile("smaller-file");

    /** The SDK's level, whose rules size a video. */
    val sdk: FfiCompactVideos
        get() =
            when (this) {
                Off -> FfiCompactVideos.OFF
                KeepQuality -> FfiCompactVideos.KEEP_QUALITY
                SmallerFile -> FfiCompactVideos.SMALLER
            }

    companion object {
        fun from(value: String) = entries.firstOrNull { it.value == value } ?: Off
    }
}
