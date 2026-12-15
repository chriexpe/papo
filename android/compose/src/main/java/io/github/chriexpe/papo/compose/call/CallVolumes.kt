package io.github.chriexpe.papo.compose.call

import android.content.SharedPreferences
import androidx.core.content.edit
import com.papo.sdk.generated.FfiAudioSource
import com.papo.sdk.generated.FfiCall
import com.papo.sdk.generated.FfiCallParticipantItem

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
 * from full and unmuted are kept, and given to every call the person is in. Main thread.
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

    // Who has had their kept volume given in the running attempt.
    private val given = mutableSetOf<String>()

    /** Gives [call] the kept volume of each of [people] it has not had yet. */
    fun give(call: FfiCall, people: List<FfiCallParticipantItem>) {
        for (person in people) {
            if (!given.add(person.userId)) continue
            val kept = of(person.userId)
            if (!kept.plain) play(call, person.userId, kept)
        }
    }

    /** The attempt ended: the next one is given every kept volume again. */
    fun forgetGiven() {
        given.clear()
    }

    /** Plays [userId]'s voice at [volume] in [call]. */
    fun play(call: FfiCall, userId: String, volume: Volume) =
        call.setPlayback(userId, FfiAudioSource.MICROPHONE, volume.percent.toUShort(), volume.muted)

    private fun percentKey(userId: String) = "$userId/percent"

    private fun mutedKey(userId: String) = "$userId/muted"
}
