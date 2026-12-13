// Liquid glass on Android 13 and later (`docs/design.md` §5, Glass; papo-compose-design §8.3,
// Christian 2026-12-12): a pill shows what is behind it, frosted and bent inwards at its rim, under
// a veil of its own colour. A port of the desktop's lens (Rune's `Fx::lens`, the thin-surface
// optics of `distort.wgsl`) as an AGSL shader, at the desktop's terms for the Glass setting; the
// lens draws no light of its own. What is behind comes from the content Haze already captures for
// its sources, so a screen marks its content once. Android 12 keeps the frost (`GlassPill`).

package io.github.chriexpe.papo.compose

import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import androidx.annotation.RequiresApi
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.HazeState
import kotlin.math.min
import kotlin.math.sqrt

/** The veil of the surface's colour at full glass: never thinner, so text keeps a surface. */
private const val VEIL_LEAST = 0.35f

/** At full glass, the rim's width and how far it bends: a share of a small pill, capped. */
private val BEVEL_MOST = 14.dp
private val DEPTH_MOST = 18.dp
private const val BEVEL_SHARE = 0.35f
private const val DEPTH_SHARE = 0.45f

/** The frost's blur at Glass 0+ (the desktop's default Glass blur), easing to clear at 100 %. */
private val FROST_MOST = 16.dp

/** How far the colours split at the rim, and how much the body magnifies, at full glass. */
private const val DISPERSION = 0.08f
private const val MAGNIFICATION = 0.04f

/**
 * The lens, per pixel of the pill: the rounded rectangle's distance gives the rim; across the rim
 * the tilt rises from flat to vertical (a power-3 superellipse) and a glass of index 1.5 sends the
 * backdrop inwards, red a little less and blue a little more.
 */
private const val LENS_AGSL =
    """
uniform shader backdrop;
uniform float2 size;
uniform float radius;
uniform float bevel;
uniform float depth;
uniform float dispersion;
uniform float magnification;

float roundedBox(float2 q, float2 extent, float r) {
    float2 d = abs(q) - extent + r;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
}

float bendAt(float t) {
    float u = clamp(1.0 - t, 0.0, 0.9999);
    float slope = pow(u, 2.0) * pow(max(1.0 - pow(u, 3.0), 1e-6), 1.0 / 3.0 - 1.0);
    float tilt = atan(min(slope, 1e4));
    float bent = asin(sin(tilt) / 1.5);
    return tan(tilt - bent);
}

half4 main(float2 p) {
    float2 box = size * 0.5;
    float2 q = p - box;
    float d = roundedBox(q, box, radius);
    float e = 0.5;
    float2 slope = float2(
        roundedBox(q + float2(e, 0.0), box, radius) - roundedBox(q - float2(e, 0.0), box, radius),
        roundedBox(q + float2(0.0, e), box, radius) - roundedBox(q - float2(0.0, e), box, radius));
    float2 inward = -slope / max(length(slope), 1e-5);
    float t = clamp(-d / max(bevel, 0.5), 0.0, 1.0);
    float bend = depth * bendAt(t);
    float2 green = box + (q + inward * bend) / magnification;
    float2 red = box + (q + inward * bend * (1.0 - dispersion)) / magnification;
    float2 blue = box + (q + inward * bend * (1.0 + dispersion)) / magnification;
    half4 middle = backdrop.eval(green);
    return half4(backdrop.eval(red).r, middle.g, backdrop.eval(blue).b, middle.a);
}
"""

/**
 * The lens over this pill: what [haze]'s sources draw behind it, bent and frosted at Glass [level]
 * (0–1, above 0), under a veil of [surface]. [shape] gives the rim.
 */
@RequiresApi(33)
internal fun Modifier.glassLens(
    haze: HazeState,
    level: Float,
    surface: Color,
    shape: Shape,
): Modifier = composed {
    val backdrop = rememberGraphicsLayer()
    val shader = remember { RuntimeShader(LENS_AGSL) }
    var onScreen by remember { mutableStateOf(Offset.Zero) }
    val glass = level.coerceIn(0f, 1f)
    // The veil hides what is behind until it is nearly gone, so it follows the square root and
    // the slider's middle looks half way; the frost eases linearly.
    val veil = 1f - (1f - VEIL_LEAST) * sqrt(glass)
    onGloballyPositioned { onScreen = it.positionOnScreen() }
        .drawWithContent {
            backdrop.record {
                haze.areas
                    .sortedBy { it.zIndex }
                    .forEach { area ->
                        // A capture this pill is inside is never drawn behind it (a cycle).
                        if (HazeAreas.isDrawing(area)) return@forEach
                        val layer = area.contentLayer ?: return@forEach
                        translate(
                            area.positionOnScreen.x - onScreen.x,
                            area.positionOnScreen.y - onScreen.y,
                        ) {
                            drawLayer(layer)
                        }
                    }
            }
            val side = min(size.width, size.height)
            val outline = shape.createOutline(size, layoutDirection, this)
            val radius =
                when (outline) {
                    is Outline.Rounded -> outline.roundRect.topLeftCornerRadius.x
                    else -> 0f
                }
            shader.setFloatUniform("size", size.width, size.height)
            shader.setFloatUniform("radius", min(radius, side / 2f))
            shader.setFloatUniform("bevel", min(side * BEVEL_SHARE, BEVEL_MOST.toPx()) * glass)
            shader.setFloatUniform("depth", min(side * DEPTH_SHARE, DEPTH_MOST.toPx()) * glass)
            shader.setFloatUniform("dispersion", DISPERSION * glass)
            shader.setFloatUniform("magnification", 1f + MAGNIFICATION * glass)
            val lens = RenderEffect.createRuntimeShaderEffect(shader, "backdrop")
            val frost = FROST_MOST.toPx() * (1f - glass)
            // The frost first, then the lens bends the frosted image, as on the desktop.
            backdrop.renderEffect =
                (if (frost > 0.5f)
                        RenderEffect.createChainEffect(
                            lens,
                            RenderEffect.createBlurEffect(frost, frost, Shader.TileMode.CLAMP),
                        )
                    else lens)
                    .asComposeRenderEffect()
            drawLayer(backdrop)
            drawRect(surface.copy(alpha = veil))
            drawContent()
        }
}
