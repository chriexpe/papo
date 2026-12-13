package com.papo.sdk

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Explicit fixture-only input: the real call camera source, run into a sink for a while. */
internal object NativeCameraProof {
    /** How one run went: its status, how many frames came through, and their size. */
    data class Run(val status: Int, val frames: Int, val width: Int, val height: Int)

    const val CAPTURED = 0
    const val BUSY = 1
    const val UNAVAILABLE = 2

    /** Runs the front or back camera for [millis]; closing waits for the device. */
    suspend fun capture(front: Boolean, millis: Long): Run =
        withContext(Dispatchers.IO) {
            val seen = nativeCapture(front, millis)
            Run(seen[0], seen[1], seen[2], seen[3])
        }

    @JvmStatic private external fun nativeCapture(front: Boolean, millis: Long): IntArray
}
