// The six motions of papo-compose-design §12, named once: every animation in the app takes one of
// these. Springs move position and size; tweens move opacity and colour. With Android's Remove
// animations on ([LocalReduceMotion]) nothing grows or slides: surfaces appear and rings stand
// still. Owns the specs and the press modifier; what animates is each screen's.

package io.github.chriexpe.papo.compose.design

import android.provider.Settings
import androidx.compose.animation.core.AnimationSpec
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext

/** Whether Android's Remove animations is on (the animator duration scale is 0). */
internal val LocalReduceMotion = staticCompositionLocalOf { false }

/** Reads Remove animations once per composition of the theme root. */
@Composable
internal fun rememberReduceMotion(): Boolean {
    val resolver = LocalContext.current.contentResolver
    return remember(resolver) {
        Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }
}

/** Accelerating, for exits: quicker than entrances and never bouncing. */
private val Accelerate = CubicBezierEasing(0.4f, 0f, 1f, 1f)

/** How far a pressed button on a pill shrinks. */
private const val PRESS_SCALE = 0.94f

/** How long a press takes to shrink, in milliseconds. */
private const val PRESS_MS = 90

/** The six motions; each falls back to a jump when [reduce] is on. */
internal class Motion(private val reduce: Boolean) {
    /** A surface growing from its pill or control: the call row, a picker, a stack, a sheet. */
    fun <T> grow(): FiniteAnimationSpec<T> =
        if (reduce) snap() else spring(dampingRatio = 0.80f, stiffness = 380f)

    /** Thumbs and things that snap: segmented controls, the bottom bar, a card to a corner. */
    fun <T> slide(): FiniteAnimationSpec<T> =
        if (reduce) snap() else spring(dampingRatio = 0.85f, stiffness = 500f)

    /** A reaction added, a badge count changing, a chosen swatch, the slot changing face. */
    fun <T> pop(): FiniteAnimationSpec<T> =
        if (reduce) snap() else spring(dampingRatio = 0.55f, stiffness = 600f)

    /** Content inside a grown surface, scrims, any colour change. */
    fun <T> fade(): FiniteAnimationSpec<T> =
        if (reduce) snap() else tween(durationMillis = 120, easing = LinearEasing)

    /** Anything leaving. */
    fun <T> exit(): FiniteAnimationSpec<T> =
        if (reduce) snap() else tween(durationMillis = 160, easing = Accelerate)

    /** A press: shrinking quickly, then springing back. */
    internal fun press(pressed: Boolean): AnimationSpec<Float> =
        when {
            reduce -> snap()
            pressed -> tween(durationMillis = PRESS_MS, easing = LinearEasing)
            else -> spring(dampingRatio = 0.55f, stiffness = 600f)
        }

    /** Whether infinite motion (a talking ring's pulse) may run. */
    val loops: Boolean
        get() = !reduce
}

internal val LocalMotion = staticCompositionLocalOf { Motion(reduce = false) }

/** `press` (§12): a button on a pill scales to 0.94 while pressed, then springs back. */
@Composable
internal fun Modifier.pressScale(interactions: InteractionSource): Modifier {
    val pressed by interactions.collectIsPressedAsState()
    val motion = LocalMotion.current
    val scale by
        animateFloatAsState(
            if (pressed) PRESS_SCALE else 1f,
            motion.press(pressed),
            label = "press",
        )
    return graphicsLayer {
        scaleX = scale
        scaleY = scale
    }
}
