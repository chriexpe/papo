package io.github.chriexpe.papo.compose.call

import android.net.Uri
import com.papo.sdk.generated.FfiAccountId
import io.github.chriexpe.papo.compose.ui.conversation.name

/** What a call notification action asks for. */
internal enum class CallControl(val action: String) {
    /** Turns the microphone off, or back on. */
    ToggleMute("papo.call.MUTE"),

    /** Leaves the call. */
    Leave("papo.call.LEAVE"),

    /** Turns your camera on, or off (the call's picture-in-picture window). */
    ToggleCamera("papo.call.CAMERA");

    companion object {
        fun of(action: String?): CallControl? = entries.firstOrNull { it.action == action }
    }
}

/**
 * The exact call attempt a notification action was made for: the account (server and user) and the
 * SDK's attempt id. An action whose target is not the attempt running now is refused, so a tap on
 * an old notification can never mute or leave a newer call.
 */
internal data class CallControlTarget(
    val serverId: String,
    val userId: String,
    val attempt: ULong,
) {
    constructor(
        account: FfiAccountId,
        attempt: ULong,
    ) : this(account.serverId, account.userId, attempt)

    fun isFor(account: FfiAccountId, attempt: ULong): Boolean =
        account.serverId == serverId && account.userId == userId && attempt == this.attempt

    /**
     * The action's identity. PendingIntents are told apart by their data, so each attempt and
     * action gets its own and a newer call never reuses an older one's.
     */
    fun uri(control: CallControl): Uri =
        Uri.Builder()
            .scheme(SCHEME)
            .authority(AUTHORITY)
            .apply { segments(control).forEach(::appendPath) }
            .build()

    /** The path [uri] writes: server, user, attempt and the control's name. */
    fun segments(control: CallControl): List<String> =
        listOf(serverId, userId, attempt.toString(), control.name)

    companion object {
        private const val SCHEME = "papo-call"
        private const val AUTHORITY = "control"

        /** The target an action's data names; null for anything else. */
        fun from(uri: Uri?): CallControlTarget? {
            if (uri?.scheme != SCHEME || uri.authority != AUTHORITY) return null
            return fromSegments(uri.pathSegments)
        }

        /** The target a path written by [segments] names; null for any other path. */
        fun fromSegments(segments: List<String>): CallControlTarget? {
            if (segments.size != 4 || CallControl.entries.none { it.name == segments[3] }) {
                return null
            }
            val attempt = segments[2].toULongOrNull() ?: return null
            return CallControlTarget(segments[0], segments[1], attempt)
        }
    }
}
