package io.github.chriexpe.papo.compose.call

import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.exoplayer.ExoPlayer

/**
 * In-app playback gives way to a call. Outside calls a player takes audio focus when played, so
 * other apps' sound pauses for it; when a call starts every player pauses and stops asking for
 * focus, so pressing play during a call mixes in quietly instead of taking the call's focus (which
 * would turn the microphone off). Main thread; [AppCalls] says when a call runs.
 */
internal class CallPlaybackYield {
    private val players = mutableSetOf<ExoPlayer>()
    private var inCall = false

    /** Follows [player] until [forget]; it obeys the current state at once. */
    fun follow(player: ExoPlayer) {
        players += player
        apply(player)
    }

    /** Stops following [player]; call it before releasing the player. */
    fun forget(player: ExoPlayer) {
        players -= player
    }

    fun callRunning(running: Boolean) {
        if (inCall == running) return
        inCall = running
        players.forEach(::apply)
    }

    private fun apply(player: ExoPlayer) {
        if (inCall) player.pause()
        player.setAudioAttributes(MEDIA, !inCall)
    }

    private companion object {
        val MEDIA: AudioAttributes =
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                .build()
    }
}
