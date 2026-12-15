package io.github.chriexpe.papo.compose.call

import android.util.Log
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import com.papo.sdk.generated.FfiActiveCallView
import com.papo.sdk.generated.FfiSpotlight
import com.papo.sdk.generated.FfiTalkers
import com.papo.sdk.generated.FfiTileKey
import com.papo.sdk.generated.FfiVideoKind
import io.github.chriexpe.papo.compose.session.everyone
import io.github.chriexpe.papo.compose.ui.call.appCalls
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

    /** A picture in the grid was tapped: the spotlight, following whoever talks, or the pin. */
    Spotlight,

    /** A picture in the spotlight was tapped: the grid, even with a share on. */
    Grid,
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
 * tap on a picture switches between the grid and the spotlight, which starts on the tapped one; the
 * pin keeps a person in it. Fed every image of the attempt by the call owner. Main thread.
 */
internal class CallSpotlight(private val scope: CoroutineScope) {
    private var sdk: FfiSpotlight? = null
    private var redraw: Job? = null
    // The latest image and talking history, to look again when a hold ends: the spotlight moves
    // only when it observes.
    private var latest: FfiActiveCallView? = null
    private var talkers: FfiTalkers? = null
    private var choice = CallLayoutChoice.Automatic
    // The picture last spotlit, kept while the SDK names none (nobody has talked yet, or a choice
    // was just made), so the pictures never vanish while someone is sending one.
    private var lastSpotlit: CallVideo? = null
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
        lastSpotlit = null
        changed()
    }

    /** The spotlight among [pictures], the pictures the call screen can show now. */
    fun now(pictures: List<CallVideo>): SpotlightNow {
        val view = sdk?.let { spotlight -> attempt { spotlight.snapshot(pictures.map(::tile)) } }
        val named = (view?.spotlit ?: view?.featured)?.let(::video)?.takeIf { it in pictures }
        val spotlit =
            named
                ?: lastSpotlit?.takeIf { it in pictures }
                ?: pictures.firstOrNull { it.kind == FfiVideoKind.SCREEN }
                ?: pictures.firstOrNull()
        lastSpotlit = spotlit
        return SpotlightNow(spotlit, pinned = view?.byHand?.let(::video), choice = choice)
    }

    /** A choice was made: the SDK looks at the latest image again, so it names its picture now. */
    private fun chosen() {
        val view = latest
        val history = talkers
        if (view != null && history != null) observe(view, history) else changed()
    }

    /**
     * A picture in the grid was tapped: the spotlight, on [tapped] until someone talks (your own
     * camera, none: never spotlit), then following whoever does.
     */
    fun spotlightFrom(tapped: CallVideo?) {
        choice = CallLayoutChoice.Spotlight
        if (tapped != null) lastSpotlit = tapped
        sdk?.featureAgain()
        chosen()
    }

    /** A picture in the spotlight was tapped: the grid. */
    fun grid() {
        choice = CallLayoutChoice.Grid
        chosen()
    }

    /** The pin on [picture]: keep it spotlit until unpinned. */
    fun pin(picture: CallVideo) {
        choice = CallLayoutChoice.Spotlight
        sdk?.let { spotlight -> attempt { spotlight.spotlight(tile(picture)) } }
        chosen()
    }

    /**
     * The pin was tapped off: the spotlight follows whoever talks again. The SDK has no unpin of
     * its own; Show everyone clears the pin, then the spotlight layout is chosen again.
     */
    fun unpin() {
        choice = CallLayoutChoice.Spotlight
        sdk?.everyone()
        sdk?.featureAgain()
        chosen()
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
