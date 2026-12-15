package io.github.chriexpe.papo.compose.session

import android.app.Activity
import android.content.pm.ActivityInfo
import io.github.chriexpe.papo.compose.ui.media.activity
import io.github.chriexpe.papo.compose.ui.settings.holds
import java.util.WeakHashMap

/**
 * Who asks an activity to follow the phone's sensor (the media viewer, a call that may go
 * fullscreen), counted, so overlapping asks give the screen back in the right order: the first
 * keeps what was there before, the last puts it back. Main thread.
 */
internal object SensorOrientation {
    private class Hold(val previous: Int, var count: Int)

    private val holds = WeakHashMap<Activity, Hold>()

    /** [activity] follows the sensor, even with auto-rotate off, until every hold is released. */
    fun hold(activity: Activity) {
        val hold = holds[activity]
        if (hold != null) {
            hold.count++
            return
        }
        holds[activity] = Hold(activity.requestedOrientation, 1)
        activity.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
    }

    fun release(activity: Activity) {
        val hold = holds[activity] ?: return
        hold.count--
        if (hold.count > 0) return
        holds.remove(activity)
        activity.requestedOrientation = hold.previous
    }
}
