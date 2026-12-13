package io.github.chriexpe.papo.compose

import android.util.Log
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import com.papo.sdk.generated.FfiActiveCallView
import com.papo.sdk.generated.FfiSpotlight
import com.papo.sdk.generated.FfiTalkers
import com.papo.sdk.generated.FfiTileKey
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/** How the call screen lays its pictures out (papo-compose-design §7.6). */
internal enum class CallLayoutChoice {
    /** Nothing chosen: a grid while it fits, else the spotlight. */
    Automatic,

    /** A tile was tapped: the spotlight, following whoever talks, or the pinned picture. */
    Spotlight,
}

/** Which picture is spotlit, and why. */
internal data class SpotlightNow(
    /** The picture the spotlight shows: the pinned one, a share, else whoever talks on camera. */
    val spotlit: CallVideo?,
    /** The picture pinned by hand, if any. */
    val pinned: CallVideo?,
    val choice: CallLayoutChoice,
)

/**
 * The running call's spotlight, as the SDK decides it for every client (docs/design.md §17.2): a
 * picture pinned by hand, else the newest share, else the camera of whoever talks, moving no sooner
 * than 3 s after its last move; never your own. The phone's choices (papo-compose-design §7.6): a
 * tap on a tile switches to the spotlight, the pin keeps a person in it, a tap on the spotlit
 * picture goes back to Automatic. Fed every image of the attempt by the call owner. Main thread.
 */
internal class CallSpotlight(private val scope: CoroutineScope) {
    private var sdk: FfiSpotlight? = null
    private var redraw: Job? = null
    // The latest image and talking history, to look again when a hold ends: the spotlight moves
    // only when it observes.
    private var latest: FfiActiveCallView? = null
    private var talkers: FfiTalkers? = null
    private var choice = CallLayoutChoice.Automatic
    private val mutableChanges = MutableStateFlow(0)

    /** Bumps whenever the spotlight may have moved, so the screens ask again. */
    val changes: StateFlow<Int> = mutableChanges.asStateFlow()

    /** Gives the SDK [active]'s image; it says when the spotlight's hold next ends. */
    fun observe(active: FfiActiveCallView, talkers: FfiTalkers) {
        this.talkers = talkers
        val spotlight = sdk ?: FfiSpotlight().also { sdk = it }
        val due = attempt { spotlight.observe(active, talkers) }
        changed()
        redraw?.cancel()
        if (due != null)
            redraw = scope.launch {
                delay(due.toLong())
                val view = latest ?: return@launch
                val history = this@CallSpotlight.talkers ?: return@launch
                observe(view, history)
            }
    }

    /** Keeps [active] as the latest image, closing the one it replaces. */
    fun keep(active: FfiActiveCallView) {
        if (latest !== active) latest?.close()
        latest = active
    }

    /** The attempt ended: the next one starts over. */
    fun reset() {
        redraw?.cancel()
        latest?.close()
        latest = null
        talkers = null
        sdk?.close()
        sdk = null
        choice = CallLayoutChoice.Automatic
        changed()
    }

    /** The spotlight among [pictures], the pictures the call screen can show now. */
    fun now(pictures: List<CallVideo>): SpotlightNow {
        val view = sdk?.let { spotlight -> attempt { spotlight.snapshot(pictures.map(::tile)) } }
        return SpotlightNow(
            spotlit = (view?.spotlit ?: view?.featured)?.let(::video),
            pinned = view?.byHand?.let(::video),
            choice = choice,
        )
    }

    /** A tile was tapped: the spotlight, following whoever talks. */
    fun follow() {
        choice = CallLayoutChoice.Spotlight
        sdk?.featureAgain()
        changed()
    }

    /** The pin on [picture]: keep it spotlit until unpinned. */
    fun pin(picture: CallVideo) {
        choice = CallLayoutChoice.Spotlight
        sdk?.let { spotlight -> attempt { spotlight.spotlight(tile(picture)) } }
        changed()
    }

    /**
     * The pin was tapped off: the spotlight follows whoever talks again. The SDK has no unpin of
     * its own; Show everyone clears the pin, then the spotlight layout is chosen again.
     */
    fun unpin() {
        choice = CallLayoutChoice.Spotlight
        sdk?.everyone()
        sdk?.featureAgain()
        changed()
    }

    /** The spotlit picture was tapped: back to Automatic. */
    fun automatic() {
        choice = CallLayoutChoice.Automatic
        sdk?.everyone()
        changed()
    }

    private fun changed() {
        mutableChanges.value++
    }

    private inline fun <T> attempt(block: () -> T): T? =
        try {
            block()
        } catch (refused: Exception) {
            Log.w("PapoCall", "spotlight refused: ${refused::class.simpleName}")
            null
        }

    private companion object {
        fun tile(video: CallVideo) = FfiTileKey(video.userId, video.kind)

        fun video(tile: FfiTileKey) = CallVideo(tile.userId, tile.kind)
    }
}

/** The pictures of [call] the stage may show: everyone's but your own. */
internal fun stagePictures(call: CallImage): List<CallVideo> {
    val you = call.people.firstOrNull(CallPerson::you)?.userId
    return call.videos.filter { it.userId != you }
}

/**
 * The running call's spotlight for [call], asked again whenever it may have moved. A preview
 * without the app spotlights the first share, else the first picture.
 */
@androidx.compose.runtime.Composable
internal fun spotlightNow(call: CallImage): SpotlightNow {
    val spotlight = appCalls()?.spotlight
    val fallback = androidx.compose.runtime.remember { MutableStateFlow(0) }
    val changes by (spotlight?.changes ?: fallback).collectAsState()
    val pictures = stagePictures(call)
    return androidx.compose.runtime.remember(changes, pictures, spotlight) {
        spotlight?.now(pictures)
            ?: SpotlightNow(
                pictures.firstOrNull { it.kind == com.papo.sdk.generated.FfiVideoKind.SCREEN }
                    ?: pictures.firstOrNull(),
                pinned = null,
                CallLayoutChoice.Automatic,
            )
    }
}
