package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandHorizontally
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.spotlightNow
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.icons.VolumeUp
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The capsule's talkers, at most, and their avatars (papo-compose-design §7.2). */
private const val CAPSULE_TALKERS = 2
private val CAPSULE_AVATAR = 20.dp
private val CAPSULE_HEIGHT = 40.dp

/**
 * Whether a conversation's call row is tucked into its capsule (papo-compose-design §7.2): while
 * the person reads older messages or types ([away]), unless they tapped the capsule since; back at
 * the newest message the row opens again by itself.
 */
@Stable
internal class CallTuck {
    internal var away by mutableStateOf(false)
    private var reopened by mutableStateOf(false)

    val tucked: Boolean
        get() = away && !reopened

    /** The capsule was tapped: the row opens until the person is back at the newest message. */
    fun open() {
        reopened = true
    }

    internal fun settle() {
        if (!away) reopened = false
    }
}

/** The open conversation's [CallTuck]; null outside a conversation, where the row never tucks. */
internal val LocalCallTuck = compositionLocalOf<CallTuck?> { null }

/** A [CallTuck] that is [away] while the conversation is off its newest message or typing. */
@Composable
internal fun rememberCallTuck(away: Boolean): CallTuck {
    val tuck = remember { CallTuck() }
    tuck.away = away
    LaunchedEffect(away) { tuck.settle() }
    return tuck
}

/**
 * The call tucked into the title row (papo-compose-design §7.2): up to two talkers and the mic, so
 * mute is never more than one tap away. A tap on the talkers opens the row again.
 */
@Composable
internal fun CallCapsule() {
    val calls = appCalls() ?: return
    val tuck = LocalCallTuck.current ?: return
    val devices = LocalCallDevices.current
    val image by calls.image.collectAsState()
    AnimatedVisibility(
        image?.let { LocalCallVideoChoice.current?.card(it, spotlightNow(it).spotlit) } == null &&
            image != null &&
            tuck.tucked,
        enter = expandHorizontally(PapoTheme.motion.grow()) + fadeIn(PapoTheme.motion.fade()),
        exit = shrinkHorizontally(PapoTheme.motion.exit()) + fadeOut(PapoTheme.motion.exit()),
    ) {
        val call = image ?: return@AnimatedVisibility
        val colors = PapoTheme.colors
        val details = ui(R.string.call_details)
        Row(
            Modifier.height(CAPSULE_HEIGHT)
                .clip(PapoTheme.look.pillShape)
                .background(colors.surfacePillHover),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(
                Modifier.heightIn(min = 44.dp)
                    .clickable(role = Role.Button, onClick = tuck::open)
                    .semantics(mergeDescendants = true) { contentDescription = details }
                    .padding(start = 6.dp, end = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(-CALL_RING),
            ) {
                val talkers = call.talkers.take(CAPSULE_TALKERS)
                if (talkers.isEmpty())
                    Icon(
                        Icons.Outlined.VolumeUp,
                        null,
                        Modifier.padding(horizontal = 6.dp).size(18.dp),
                        tint = colors.callSpeaking,
                    )
                else talkers.forEach { CallAvatar(it, CAPSULE_AVATAR) }
            }
            MicrophoneButton(
                call.microphoneOn,
                { devices?.microphone(call) },
                Modifier.width(44.dp).height(CAPSULE_HEIGHT),
            )
        }
    }
}
