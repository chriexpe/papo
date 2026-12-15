// Video storage (Conversations › Media, docs/design.md §14): how much of this device the SDK keeps
// for videos watched to the end, apart from the media cache. This device's choice, the same for
// every account; the SDK keeps the videos and evicts the oldest. `AppSdk` hands it to the SDK.

package io.github.chriexpe.papo.compose.session

import android.content.SharedPreferences
import io.github.chriexpe.papo.compose.R

/** The choices, by their space in bytes (MiB, as the desktop's); Off keeps none. */
internal enum class VideoStorage(val value: String, val bytes: Long) {
    Off("off", 0),
    Small("256", 256L * MIB),
    Medium("512", 512L * MIB),
    Large("1024", 1024L * MIB);

    companion object {
        /** The SDK's own default, 512 MB. */
        val Default = Medium

        fun from(value: String?) = entries.firstOrNull { it.value == value } ?: Default
    }
}

private const val MIB = 1024L * 1024L

/** The preference key, in the device preferences file (`PREFERENCES_FILE`). */
internal const val VIDEO_STORAGE = "video-storage"

/** The stored choice, read outside a composition. */
internal fun SharedPreferences.videoStorage(): VideoStorage =
    VideoStorage.from(getString(VIDEO_STORAGE, null))

/**
 * A choice's name: Off in words, a size as the desktop writes it (MB and GB, in either language).
 */
internal val VideoStorage.label: String
    get() =
        when (this) {
            VideoStorage.Off -> ui(R.string.video_storage_off)
            VideoStorage.Small -> "256 MB"
            VideoStorage.Medium -> "512 MB"
            VideoStorage.Large -> "1 GB"
        }
