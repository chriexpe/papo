package com.papo.sdk

import kotlinx.coroutines.flow.MutableStateFlow

/** A picture's size as a destination shows it, in pixels, upright. */
data class VideoSize(val width: Int, val height: Int)

/**
 * Hears, from the native writer of one destination, each new size of the picture it shows
 * (`picture_size.rs`), for [NativeVideo.shownSize]. Called on the writer's thread.
 */
internal class PictureSizeSink {
    val size = MutableStateFlow<VideoSize?>(null)

    fun shown(width: Int, height: Int) {
        size.value = VideoSize(width, height)
    }
}
