// What the rest of the app reads of the running call: its lease (the notification, the pill and
// playback) and how the last one ended. AppCalls publishes both; nothing here acts on the call.

package io.github.chriexpe.papo.compose.call

import com.papo.sdk.generated.FfiCallEndReason

/** The client's call as the notification, the pill and playback need it: one exact attempt. */
internal data class CallLease(
    val target: CallControlTarget,
    val channelId: String,
    val connected: Boolean,
    val microphoneOn: Boolean,
    /** The call's camera is on: the service then keeps the camera type. */
    val cameraOn: Boolean,
    val people: Int,
    /** The name of whoever the server says is speaking, when someone is. */
    val speaking: String?,
)

/**
 * How the last attempt ended, for the words the call screens show: which call it was ([channelId],
 * and its name when it was known) and why it ended.
 */
internal data class CallEnd(
    val target: CallControlTarget,
    val reason: FfiCallEndReason,
    val channelId: String,
    val channelName: String?,
)
