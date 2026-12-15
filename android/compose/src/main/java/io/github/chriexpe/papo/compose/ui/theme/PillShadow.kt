// Floating-pill elevation shadows matching `crates/papo-desktop/src/design/surfaces.rs`: a soft
// lift shadow plus a tight contact shadow clipped strictly outside the pill outline so translucent
// glass interiors are never darkened. Owns the shadow modifier and rounded-corner extraction;
// leaves the glass surface to `LiquidGlass.kt` and `AppSurfaces.kt`.

package io.github.chriexpe.papo.compose.ui.theme

import android.graphics.BlurMaskFilter
import android.graphics.Paint
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp

/** Light-theme shadow ink (`rgb(25, 30, 45)` in `surfaces.rs`). */
private val LIGHT_SHADOW_INK = Color(0xFF191E2D)

/**
 * Draws Rune's dual outer elevation shadows (soft lift + tight contact) outside [shape] without
 * darkening the pill interior. Resources are cached per size/theme in [drawWithCache].
 */
internal fun Modifier.pillElevationShadow(
    shape: Shape,
    dark: Boolean,
    oled: Boolean = false,
): Modifier = drawWithCache {
    if (size.minDimension < 1f) {
        return@drawWithCache onDrawBehind {}
    }
    val cornerPx = resolveCornerRadiusPx(shape, size, layoutDirection, this)
    val pillPath =
        Path().apply {
            addRoundRect(RoundRect(0f, 0f, size.width, size.height, CornerRadius(cornerPx)))
        }
    val ink = if (dark) Color.Black else LIGHT_SHADOW_INK
    val liftAlpha =
        when {
            oled -> 0.60f
            dark -> 0.40f
            else -> 0.10f
        }
    val contactAlpha = if (dark) 0.30f else 0.08f
    val liftOffsetYPx = 7.dp.toPx()
    val liftBlurSigmaPx = 12.dp.toPx()
    val contactOffsetYPx = 1.dp.toPx()
    val contactBlurSigmaPx = 1.8.dp.toPx()
    val liftPaint =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = ink.copy(alpha = liftAlpha).toArgb()
            maskFilter = BlurMaskFilter(liftBlurSigmaPx, BlurMaskFilter.Blur.NORMAL)
        }
    val contactPaint =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = ink.copy(alpha = contactAlpha).toArgb()
            maskFilter = BlurMaskFilter(contactBlurSigmaPx, BlurMaskFilter.Blur.NORMAL)
        }
    val w = size.width
    val h = size.height

    onDrawBehind {
        // Exclude the pill interior so shadows never tint translucent glass or API < 33 fallbacks.
        clipPath(pillPath, clipOp = ClipOp.Difference) {
            drawIntoCanvas { canvas ->
                val native = canvas.nativeCanvas
                if (!native.isHardwareAccelerated) return@drawIntoCanvas
                native.drawRoundRect(
                    0f,
                    liftOffsetYPx,
                    w,
                    h + liftOffsetYPx,
                    cornerPx,
                    cornerPx,
                    liftPaint,
                )
                native.drawRoundRect(
                    0f,
                    contactOffsetYPx,
                    w,
                    h + contactOffsetYPx,
                    cornerPx,
                    cornerPx,
                    contactPaint,
                )
            }
        }
    }
}

/**
 * Extracts the effective uniform corner radius of [shape] in pixels, clamped to half the shorter
 * side.
 */
internal fun resolveCornerRadiusPx(
    shape: Shape,
    size: Size,
    layoutDirection: LayoutDirection,
    density: Density,
): Float =
    when (val outline = shape.createOutline(size, layoutDirection, density)) {
        is Outline.Rounded -> {
            val rr = outline.roundRect
            maxOf(
                rr.topLeftCornerRadius.x,
                rr.topRightCornerRadius.x,
                rr.bottomLeftCornerRadius.x,
                rr.bottomRightCornerRadius.x,
            )
        }
        is Outline.Rectangle -> 0f
        is Outline.Generic -> 0f
    }.coerceIn(0f, size.minDimension * 0.5f)
