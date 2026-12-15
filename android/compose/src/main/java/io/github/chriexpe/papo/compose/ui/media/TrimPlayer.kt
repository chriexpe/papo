package io.github.chriexpe.papo.compose.ui.media

import androidx.annotation.OptIn
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import androidx.media3.common.MediaItem
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import com.papo.sdk.generated.FfiStagedAttachment
import com.papo.sdk.generated.FfiTrimSelection
import io.github.chriexpe.papo.compose.PapoApplication
import io.github.chriexpe.papo.compose.composer.ComposerTile
import io.github.chriexpe.papo.compose.composer.stagedOriginal
import io.github.chriexpe.papo.compose.media.StagedMediaDataSource
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.ui.messages.key
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive

/**
 * Plays a trim's kept part (`docs` §14.10): from the playhead inside it, or from its start, to its
 * end handle, where it stops. Reads the staged bytes Send takes; gives way to a call as every
 * player does (`CallPlaybackYield`). Owned by the editor: released when it leaves.
 */
@Stable
internal class TrimPlayer(
    /** The player itself, for a video's preview to show. */
    val player: ExoPlayer,
    private val selection: FfiTrimSelection,
) {
    var playing by mutableStateOf(false)
        private set

    fun play() {
        // Playing moves it; the next stop shows wherever it stands.
        shownMs = -1L
        val from = selection.playFromUs()
        player.seekTo((from / 1000uL).toLong())
        player.play()
        playing = true
    }

    fun stop() {
        player.pause()
        playing = false
    }

    /** The time last shown, in milliseconds: a drag that leaves it seeks nothing. */
    private var shownMs = -1L

    /** Stopped, shows the frame at the playhead. */
    fun showPlayhead() = show(selection.playheadUs())

    /**
     * Stopped, shows the frame at [atUs] (a video's preview follows the stage's playhead or the
     * handle being dragged).
     */
    fun show(atUs: ULong) {
        stop()
        val atMs = (atUs / 1000uL).toLong()
        if (atMs == shownMs) return
        shownMs = atMs
        player.seekTo(atMs)
    }

    /**
     * A drag on the stage starts or ends. While it lasts the player scrubs: each seek draws a frame
     * as it comes, instead of each one cancelling the last until the finger stops. At its end the
     * frame shown is sought exactly.
     */
    @OptIn(UnstableApi::class)
    fun scrub(on: Boolean) {
        player.isScrubbingModeEnabled = on
        if (on || shownMs < 0) return
        player.seekTo(shownMs)
    }

    /** Follows the player's position into the playhead; stops at the end handle. */
    fun tick(): Boolean {
        if (!playing) return false
        // Paused by something else (a call, lost focus, an unreadable file): the button follows.
        val idle = player.playbackState == ExoPlayer.STATE_IDLE
        if (!player.playWhenReady || idle) {
            stop()
            return true
        }
        val at = player.currentPosition.coerceAtLeast(0).toULong() * 1000uL
        val end = selection.kept().endUs
        if (at >= end || !player.isPlaying && player.playbackState == ExoPlayer.STATE_ENDED) {
            selection.seek(end)
            stop()
        } else selection.seek(at)
        return true
    }
}

/**
 * A [TrimPlayer] for [tile]'s staged sound or video, paused at the playhead (the kept part's start
 * when it opens); [onTick] runs as its playhead moves.
 */
@OptIn(UnstableApi::class)
@Composable
internal fun rememberTrimPlayer(
    tile: ComposerTile,
    selection: FfiTrimSelection,
    onTick: () -> Unit,
): TrimPlayer {
    val context = LocalContext.current
    val scope = LocalAccountScope.current
    val calls = (context.applicationContext as PapoApplication).calls.playback
    // The handle made for the player, when the tile's own isn't staged yet, goes with it.
    var original by remember(tile.key) { mutableStateOf<Pair<FfiStagedAttachment, Boolean>?>(null) }
    LaunchedEffect(tile.key) { original = tile.stagedOriginal() }
    DisposableEffect(original) {
        // The handle this effect was given, not the state's current one: when the handle
        // arrives, the effect that held none is disposed, and must not close the new one.
        val held = original
        onDispose { held?.let { (file, made) -> if (made) file.close() } }
    }
    val staged = original?.first
    val session = scope?.session
    val exo =
        remember(staged, session) {
            val file = staged
            ExoPlayer.Builder(context)
                .apply {
                    if (file != null && session != null)
                        setMediaSourceFactory(
                            DefaultMediaSourceFactory(StagedMediaDataSource.Factory(session, file))
                        )
                }
                .build()
                .apply {
                    if (file != null && session != null) {
                        // The address only names the item; every read goes through the SDK.
                        setMediaItem(MediaItem.fromUri("papo-staged://${file.digestHex()}"))
                        prepare()
                    }
                    playWhenReady = false
                }
        }
    DisposableEffect(exo) {
        calls.follow(exo)
        onDispose {
            calls.forget(exo)
            exo.release()
        }
    }
    val player = remember(exo, selection) { TrimPlayer(exo, selection).also { it.showPlayhead() } }
    val tick by rememberUpdatedState(onTick)
    LaunchedEffect(player) {
        while (isActive) {
            if (player.tick()) tick()
            delay(TICK_MS)
        }
    }
    return player
}

/** How often the playhead follows playing, in milliseconds. */
private const val TICK_MS = 50L
