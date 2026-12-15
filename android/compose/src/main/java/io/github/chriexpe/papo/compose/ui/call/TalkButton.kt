// Hold to talk (papo-compose-design §7.7): while you're in a call with Push to talk, a round button
// floats over every screen on one edge (Settings › Voice and video › Button side), above the
// composer and the keyboard. It isn't draggable, since a drag would fight the hold. The microphone
// is sent only while it's held, then for the release delay; the app leaving the screen lets go at
// once. The SDK holds push to talk (`AppCalls.holdToTalk`); this owns the button and its touch.

package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.TalkButtonSide
import io.github.chriexpe.papo.compose.session.VoiceKeys
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.Mic
import io.github.chriexpe.papo.compose.ui.settings.StopOnBackground
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/** The button's diameter. */
private val TALK_SIZE = 64.dp

/** Its distance from the screen's edge. */
private val TALK_EDGE = 12.dp

/** How far above the bottom (navigation bar or keyboard) it floats: clear of the composer. */
private val TALK_LIFT = 132.dp

/** Hold to talk over the app, for [call] while it uses push to talk with the microphone on. */
@Composable
internal fun BoxScope.TalkButton(call: CallImage?) {
    val calls = appCalls() ?: return
    if (call == null || !call.pushToTalk || !call.microphoneOn) return
    val prefs = LocalClientPreferences.current
    val side = TalkButtonSide.from(prefs.string(VoiceKeys.TALK_BUTTON_SIDE, "right"))
    val target by rememberUpdatedState(call.target)
    // Leaving the screen, or the button going, lets go at once.
    StopOnBackground { calls.holdToTalk(target, held = false, lost = true) }
    DisposableEffect(call.target) {
        val held = call.target
        onDispose { calls.holdToTalk(held, held = false, lost = true) }
    }
    val colors = PapoTheme.colors
    val label = ui(R.string.voice_hold_to_talk)
    val state = ui(if (call.sending) R.string.voice_talk_sending else R.string.voice_talk_waiting)
    Box(
        Modifier.align(
                if (side == TalkButtonSide.Left) Alignment.BottomStart else Alignment.BottomEnd
            )
            .windowInsetsPadding(WindowInsets.navigationBars.union(WindowInsets.ime))
            .padding(horizontal = TALK_EDGE)
            .padding(bottom = TALK_LIFT)
            .size(TALK_SIZE)
            .clip(CircleShape)
            .background(if (call.sending) colors.accent else colors.surfacePill)
            .border(1.dp, colors.linePill, CircleShape)
            .semantics {
                contentDescription = label
                stateDescription = state
            }
            .testTag("hold-to-talk")
            .pointerInput(Unit) {
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    calls.holdToTalk(target, held = true)
                    // Up, or the finger sliding off: both let go, with the release delay.
                    waitForUpOrCancellation()
                    calls.holdToTalk(target, held = false)
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            Icons.Outlined.Mic,
            contentDescription = null,
            Modifier.size(28.dp),
            tint = if (call.sending) colors.accentOn else colors.textPrimary,
        )
    }
}
