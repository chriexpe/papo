// The composer's slot (papo-compose-design §6): one 40 control at the text pill's end with four
// faces, Mic, Send, Stop and Save, which swap with `pop`. A tap on Mic records until Stop; a hold
// records while held. Either way the recording lands in the tray; nothing is sent until Send.
// Which face shows, and what each does, are the composer bar's.

package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.input
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.ArrowUpward
import io.github.chriexpe.papo.compose.ui.icons.Mic
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/** The slot's faces (§6). */
internal enum class SlotFace {
    /** An empty field with voice messages on. */
    Mic,
    /** Text or a tile in the tray. */
    Send,
    /** Recording. */
    Stop,
    /** Editing a message. */
    Save,
}

/** The slot's side (§6). */
private val SLOT = 40.dp

/**
 * The slot's box: the text pill's least height, so the 40 face sits 4 from the pill's top, end and
 * bottom alike, and the press target is larger than the face.
 */
private val SLOT_BOX = 48.dp

/** How long a press on Mic must last to record only while held. */
private const val HOLD_MS = 350L

/**
 * The slot showing [face]. [busy] shows progress in its place (files still being read in).
 * [onRecord] starts a recording; [onStop] stops it, keeping what was recorded. The press is the
 * slot's, not a face's: pressing Mic turns it into Stop at once, and a hold must still end the
 * recording when it lets go.
 */
@Composable
internal fun ComposerSlot(
    face: SlotFace,
    enabled: Boolean,
    busy: Boolean,
    onSend: () -> Unit,
    onSave: () -> Unit,
    onRecord: () -> Unit,
    onStop: () -> Unit,
) {
    val motion = PapoTheme.motion
    val colors = PapoTheme.colors
    val shownFace by rememberUpdatedState(face)
    val ready by rememberUpdatedState(enabled && !busy)
    val send by rememberUpdatedState(onSend)
    val save by rememberUpdatedState(onSave)
    val record by rememberUpdatedState(onRecord)
    val stop by rememberUpdatedState(onStop)
    fun tap(on: SlotFace) {
        when (on) {
            SlotFace.Mic -> record()
            SlotFace.Send -> send()
            SlotFace.Save -> save()
            SlotFace.Stop -> stop()
        }
    }
    val label =
        when (face) {
            SlotFace.Mic -> ui(R.string.record_start)
            SlotFace.Send -> ui(R.string.send_message)
            SlotFace.Save -> ui(R.string.save)
            SlotFace.Stop -> ui(R.string.record_stop)
        }
    Box(
        Modifier.size(SLOT_BOX)
            .testTag("composer-slot")
            .semantics {
                role = Role.Button
                contentDescription = label
                if (!enabled || busy) disabled()
                // TalkBack's double tap is a tap: on Mic it records until Stop.
                onClick(label) {
                    if (ready) tap(shownFace)
                    ready
                }
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown()
                    if (!ready) return@awaitEachGesture
                    val pressed = shownFace
                    if (pressed == SlotFace.Mic) {
                        // Mic starts at the press. A hold ends where the finger lifts, on the
                        // slot or off it; a quick press keeps recording until Stop.
                        record()
                        val upAt = awaitLift()
                        if (upAt - down.uptimeMillis >= HOLD_MS) stop()
                    } else {
                        // The other faces act when the press ends on them, as a button does.
                        if (waitForUpOrCancellation() != null) tap(pressed)
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        AnimatedContent(
            face,
            transitionSpec = {
                (scaleIn(motion.pop(), initialScale = 0.6f) + fadeIn(motion.fade())) togetherWith
                    fadeOut(motion.exit())
            },
            contentAlignment = Alignment.Center,
            label = "slot",
        ) { shown ->
            val filled = shown == SlotFace.Send || shown == SlotFace.Save
            Box(
                Modifier.size(SLOT)
                    .clip(PapoTheme.look.pillShape)
                    .background(if (filled) colors.accent else Color.Transparent),
                contentAlignment = Alignment.Center,
            ) {
                when (shown) {
                    SlotFace.Mic ->
                        Icon(
                            Icons.Outlined.Mic,
                            null,
                            tint = if (enabled) colors.textSecondary else colors.textMuted,
                        )
                    SlotFace.Send ->
                        if (busy)
                            CircularProgressIndicator(
                                Modifier.size(18.dp),
                                color = colors.accentOn,
                                strokeWidth = 2.dp,
                            )
                        else Icon(Icons.Outlined.ArrowUpward, null, tint = colors.accentOn)
                    SlotFace.Save -> Icon(Icons.Outlined.Check, null, tint = colors.accentOn)
                    // Stop: a danger rounded square (§6).
                    SlotFace.Stop ->
                        Box(
                            Modifier.size(16.dp)
                                .clip(RoundedCornerShape(4.dp))
                                .background(colors.danger)
                        )
                }
            }
        }
    }
}

/** Waits until every pointer of this gesture has lifted, wherever it went; the lift's time. */
private suspend fun androidx.compose.ui.input.pointer.AwaitPointerEventScope.awaitLift(): Long {
    while (true) {
        val event = awaitPointerEvent()
        if (event.changes.all { !it.pressed }) return event.changes.first().uptimeMillis
    }
}
