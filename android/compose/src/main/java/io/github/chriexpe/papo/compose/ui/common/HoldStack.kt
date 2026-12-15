// Hold, slide, let go (papo-compose-design §1, §6, §2.3): one gesture used the same way wherever
// it appears. A tap does the button's own action; a hold grows a small stack of targets above the
// button; sliding onto one and letting go picks it; letting go on the button keeps the stack open
// for a tap. TalkBack offers every target as an action, so nobody needs the hold (§11). Owns the
// gesture, the stack's placement and its look; the button's face and each target's action are the
// caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.withTimeoutOrNull

/** How long a press must last to be a hold (§15: to check against real thumbs). */
private const val HOLD_MS = 350L

/** How a press on the button ended within the hold time. */
private enum class Press {
    Tapped,
    Cancelled,
    Held,
}

/** One target in a hold stack. */
internal class HoldTarget(
    val key: String,
    val label: String,
    val leading: @Composable () -> Unit,
    val onPick: () -> Unit,
)

/** Which edge of the button the stack lines up with. */
internal enum class HoldEdge {
    Start,
    End,
}

/**
 * A button with a hold stack. [onTap] is its own action, spoken as [tapLabel]; [targets] grow from
 * it on a hold. [face] draws the button and is told whether the stack is open.
 */
@Composable
internal fun HoldStackButton(
    targets: List<HoldTarget>,
    onTap: () -> Unit,
    tapLabel: String,
    modifier: Modifier = Modifier,
    edge: HoldEdge = HoldEdge.Start,
    enabled: Boolean = true,
    face: @Composable (open: Boolean) -> Unit,
) {
    var open by remember { mutableStateOf(false) }
    var hovered by remember { mutableStateOf<String?>(null) }
    var button by remember { mutableStateOf<LayoutCoordinates?>(null) }
    val bounds = remember { mutableStateMapOf<String, Rect>() }
    val haptics = LocalHapticFeedback.current
    // The gesture outlives recompositions; it reads the latest targets and tap action.
    val currentTargets by rememberUpdatedState(targets)
    val currentTap by rememberUpdatedState(onTap)
    BackHandler(open) { open = false }
    fun pick(target: HoldTarget) {
        open = false
        hovered = null
        target.onPick()
    }
    Box(
        modifier
            .onGloballyPositioned { button = it }
            .semantics {
                role = Role.Button
                onClick(tapLabel) {
                    if (enabled) onTap()
                    enabled
                }
                customActions = targets.map { target ->
                    CustomAccessibilityAction(target.label) {
                        if (enabled) target.onPick()
                        enabled
                    }
                }
            }
            .pointerInput(enabled) {
                if (!enabled) return@pointerInput
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    // Within the hold time a press either ends (a tap) or is taken by a scroll.
                    var press = Press.Held
                    withTimeoutOrNull(HOLD_MS) {
                        press =
                            if (waitForUpOrCancellation() != null) Press.Tapped else Press.Cancelled
                    }
                    when (press) {
                        Press.Tapped -> {
                            if (open) open = false else currentTap()
                            return@awaitEachGesture
                        }
                        Press.Cancelled -> return@awaitEachGesture
                        Press.Held -> {}
                    }
                    open = true
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    var position = down.position
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Main)
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        position = change.position
                        change.consume()
                        val onScreen = button?.localToScreen(position)
                        hovered = onScreen?.let { point ->
                            bounds.entries.firstOrNull { it.value.contains(point) }?.key
                        }
                        if (!change.pressed) break
                    }
                    val chosen = currentTargets.firstOrNull { it.key == hovered }
                    val onButton =
                        button?.let {
                            Rect(Offset.Zero, it.size.toSize()).contains(position)
                        } == true
                    when {
                        chosen != null -> pick(chosen)
                        onButton -> hovered = null // Stays open for a tap.
                        else -> {
                            open = false
                            hovered = null
                        }
                    }
                }
            }
    ) {
        face(open)
        HoldStack(open, targets, hovered, edge, bounds, ::pick) { open = false }
    }
}

@Composable
private fun HoldStack(
    open: Boolean,
    targets: List<HoldTarget>,
    hovered: String?,
    edge: HoldEdge,
    bounds: MutableMap<String, Rect>,
    onPick: (HoldTarget) -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val motion = PapoTheme.motion
    val visible = remember { MutableTransitionState(false) }
    visible.targetState = open
    if (!visible.currentState && !visible.targetState) return
    val gap = with(androidx.compose.ui.platform.LocalDensity.current) { look.spaceMd.roundToPx() }
    Popup(
        popupPositionProvider = AboveAnchor(edge, gap),
        onDismissRequest = onDismiss,
        properties = PopupProperties(focusable = false),
    ) {
        AnimatedVisibility(
            visible,
            enter =
                expandVertically(motion.grow(), expandFrom = Alignment.Bottom) +
                    fadeIn(motion.fade()),
            exit =
                shrinkVertically(motion.exit(), shrinkTowards = Alignment.Bottom) +
                    fadeOut(motion.exit()),
        ) {
            val shape = RoundedCornerShape(look.radiusPill + look.spaceSm)
            Column(
                Modifier.widthIn(min = 200.dp)
                    .clip(shape)
                    .background(colors.surfacePill)
                    .border(BorderStroke(1.dp, colors.linePill), shape)
                    .padding(look.spaceSm),
                verticalArrangement = Arrangement.spacedBy(look.spaceXs),
            ) {
                targets.forEach { target ->
                    val lit = target.key == hovered
                    Row(
                        Modifier.heightIn(min = 48.dp)
                            .clip(RoundedCornerShape(look.radiusPill))
                            .background(if (lit) colors.surfacePillHover else colors.surfacePill)
                            .onGloballyPositioned { coordinates ->
                                val origin = coordinates.localToScreen(Offset.Zero)
                                bounds[target.key] = Rect(origin, coordinates.size.toSize())
                            }
                            .clickable { onPick(target) }
                            .padding(horizontal = look.spaceLg),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
                    ) {
                        target.leading()
                        Text(target.label, style = look.type.bodyMedium, color = colors.textPrimary)
                    }
                }
            }
        }
    }
}

/** Places the stack one gap above its button, lined up with [edge]. */
private class AboveAnchor(private val edge: HoldEdge, private val gap: Int) :
    PopupPositionProvider {
    override fun calculatePosition(
        anchorBounds: IntRect,
        windowSize: IntSize,
        layoutDirection: LayoutDirection,
        popupContentSize: IntSize,
    ): IntOffset {
        val start = edge == HoldEdge.Start == (layoutDirection == LayoutDirection.Ltr)
        val x = if (start) anchorBounds.left else anchorBounds.right - popupContentSize.width
        val y = anchorBounds.top - gap - popupContentSize.height
        return IntOffset(
            x.coerceIn(0, (windowSize.width - popupContentSize.width).coerceAtLeast(0)),
            y.coerceAtLeast(0),
        )
    }
}

private fun IntSize.toSize() = androidx.compose.ui.geometry.Size(width.toFloat(), height.toFloat())
