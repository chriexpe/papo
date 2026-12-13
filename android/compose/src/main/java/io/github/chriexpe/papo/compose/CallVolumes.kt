package io.github.chriexpe.papo.compose

import android.content.SharedPreferences
import androidx.core.content.edit

/** A voice's volume as you hear it: 0 to 200 %, and whether you muted it for yourself. */
internal data class Volume(val percent: Int = FULL, val muted: Boolean = false) {
    /** Full and unmuted: nothing to keep. */
    val plain: Boolean
        get() = percent == FULL && !muted

    companion object {
        const val FULL = 100
        const val MOST = 200
    }
}

/**
 * Each person's voice volume for you in calls, on this phone (papo-compose-design §7.6, after
 * docs/design.md §17.6: per person, remembered by their ID across calls). Only volumes set apart
 * from full and unmuted are kept. The call owner applies them to every call the person is in.
 */
internal class CallVolumes(private val storage: SharedPreferences) {
    /** [userId]'s volume; full and unmuted when none was set. */
    fun of(userId: String): Volume {
        val percent = storage.getInt(percentKey(userId), Volume.FULL).coerceIn(0, Volume.MOST)
        return Volume(percent, storage.getBoolean(mutedKey(userId), false))
    }

    fun set(userId: String, volume: Volume) {
        storage.edit {
            if (volume.plain) {
                remove(percentKey(userId))
                remove(mutedKey(userId))
            } else {
                putInt(percentKey(userId), volume.percent)
                putBoolean(mutedKey(userId), volume.muted)
            }
        }
    }

    private fun percentKey(userId: String) = "$userId/percent"

    private fun mutedKey(userId: String) = "$userId/muted"
}
