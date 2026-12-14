@file:OptIn(dev.chrisbanes.haze.ExperimentalHazeApi::class)

package io.github.chriexpe.papo.compose

import android.graphics.BlurMaskFilter
import android.graphics.Paint
import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.isUnspecified
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.node.CompositionLocalConsumerModifierNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.GlobalPositionAwareModifierNode
import androidx.compose.ui.node.LayoutAwareModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.currentValueOf
import androidx.compose.ui.node.invalidateDraw
import androidx.compose.ui.node.traverseAncestors
import androidx.compose.ui.platform.InspectorInfo
import androidx.compose.ui.platform.LocalGraphicsContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.HazeArea
import dev.chrisbanes.haze.HazeSourceNode
import dev.chrisbanes.haze.HazeState
import kotlin.math.ceil
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Optical parameters for Rune's liquid-glass lens (`crates/papo-desktop/src/glass.rs` and
 * `rune-fx/src/shaders/distort.wgsl`), ported to Android 13+ AGSL and driven by Shape and type's
 * 0–1 Glass slider.
 */
internal data class LiquidGlassParams(
    val blurDp: Float = 8f,
    val veilLeast: Float = 0.35f,
    val bevelMostDp: Float = 14f,
    val depthMostDp: Float = 18f,
    val bevelShare: Float = 0.35f,
    val depthShare: Float = 0.45f,
    val dispersionScale: Float = 0.085f,
    val magnificationScale: Float = 0.04f,
    val rimLight: Float = 0.09f,
)

internal val DarkLiquidGlassParams = LiquidGlassParams(veilLeast = 0.35f, rimLight = 0.09f)
internal val LightLiquidGlassParams = LiquidGlassParams(veilLeast = 0.42f, rimLight = 0.14f)

private val HAZE_SOURCE_TRAVERSE_KEY: Any = HazeSourceNode(HazeState()).traverseKey

/**
 * Draws Rune's dual outer elevation shadows (soft lift + tight contact) outside [shape] without
 * darkening the translucent pill interior.
 */
internal fun Modifier.pillElevationShadow(
    shape: Shape,
    dark: Boolean,
    oled: Boolean = false,
): Modifier = drawBehind {
    if (size.minDimension < 1f) return@drawBehind
    val cornerPx = resolveCornerRadiusPx(shape, size, layoutDirection, this)
    val pillPath =
        Path().apply {
            addRoundRect(RoundRect(0f, 0f, size.width, size.height, CornerRadius(cornerPx)))
        }
    val ink = if (dark) Color.Black else Color(0xFF191E2D)
    val liftAlpha =
        when {
            oled -> 0.60f
            dark -> 0.40f
            else -> 0.10f
        }
    val contactAlpha = if (dark) 0.30f else 0.08f
    val liftOffsetY = 7.dp.toPx()
    val liftBlurSigma = 12.dp.toPx()
    val contactOffsetY = 1.dp.toPx()
    val contactBlurSigma = 1.8.dp.toPx()

    clipPath(pillPath, clipOp = ClipOp.Difference) {
        drawIntoCanvas { canvas ->
            val native = canvas.nativeCanvas
            if (native.isHardwareAccelerated) {
                val liftPaint =
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = ink.copy(alpha = liftAlpha).toArgb()
                        maskFilter = BlurMaskFilter(liftBlurSigma, BlurMaskFilter.Blur.NORMAL)
                    }
                native.drawRoundRect(
                    0f,
                    liftOffsetY,
                    size.width,
                    size.height + liftOffsetY,
                    cornerPx,
                    cornerPx,
                    liftPaint,
                )
                val contactPaint =
                    Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        color = ink.copy(alpha = contactAlpha).toArgb()
                        maskFilter = BlurMaskFilter(contactBlurSigma, BlurMaskFilter.Blur.NORMAL)
                    }
                native.drawRoundRect(
                    0f,
                    contactOffsetY,
                    size.width,
                    size.height + contactOffsetY,
                    cornerPx,
                    cornerPx,
                    contactPaint,
                )
            }
        }
    }
}

/**
 * Android 13+ (API 33+) liquid glass modifier sampling [hazeState]'s captured backdrop layers
 * through Rune's superellipse Snell-refraction lens shader.
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
internal fun Modifier.liquidGlass(
    hazeState: HazeState,
    shape: Shape,
    level: Float,
    surfaceColor: Color,
    backgroundColor: Color,
    params: LiquidGlassParams = DarkLiquidGlassParams,
): Modifier =
    this then
        LiquidGlassElement(
            hazeState = hazeState,
            shape = shape,
            level = level,
            surfaceColor = surfaceColor,
            backgroundColor = backgroundColor,
            params = params,
        )

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private data class LiquidGlassElement(
    val hazeState: HazeState,
    val shape: Shape,
    val level: Float,
    val surfaceColor: Color,
    val backgroundColor: Color,
    val params: LiquidGlassParams,
) : ModifierNodeElement<LiquidGlassNode>() {
    override fun create(): LiquidGlassNode =
        LiquidGlassNode(
            hazeState = hazeState,
            shape = shape,
            level = level,
            surfaceColor = surfaceColor,
            backgroundColor = backgroundColor,
            params = params,
        )

    override fun update(node: LiquidGlassNode) {
        node.update(
            hazeState = hazeState,
            shape = shape,
            level = level,
            surfaceColor = surfaceColor,
            backgroundColor = backgroundColor,
            params = params,
        )
    }

    override fun InspectorInfo.inspectableProperties() {
        name = "liquidGlass"
        properties["shape"] = shape
        properties["level"] = level
        properties["surfaceColor"] = surfaceColor
        properties["backgroundColor"] = backgroundColor
        properties["params"] = params
    }
}

@RequiresApi(Build.VERSION_CODES.TIRAMISU)
private class LiquidGlassNode(
    private var hazeState: HazeState,
    private var shape: Shape,
    private var level: Float,
    private var surfaceColor: Color,
    private var backgroundColor: Color,
    private var params: LiquidGlassParams,
) :
    Modifier.Node(),
    CompositionLocalConsumerModifierNode,
    GlobalPositionAwareModifierNode,
    LayoutAwareModifierNode,
    DrawModifierNode {

    private var pillPositionOnScreen: Offset = Offset.Unspecified
    private var windowId: Any? = null
    private var backdropLayer: GraphicsLayer? = null
    private var shader: RuntimeShader? = null
    private var cachedEffectKey: EffectCacheKey? = null

    fun update(
        hazeState: HazeState,
        shape: Shape,
        level: Float,
        surfaceColor: Color,
        backgroundColor: Color,
        params: LiquidGlassParams,
    ) {
        val changed =
            this.hazeState != hazeState ||
                this.shape != shape ||
                this.level != level ||
                this.surfaceColor != surfaceColor ||
                this.backgroundColor != backgroundColor ||
                this.params != params
        this.hazeState = hazeState
        this.shape = shape
        this.level = level
        this.surfaceColor = surfaceColor
        this.backgroundColor = backgroundColor
        this.params = params
        if (changed) {
            cachedEffectKey = null
            invalidateDraw()
        }
    }

    override fun onPlaced(coordinates: LayoutCoordinates) {
        updatePosition(coordinates)
    }

    override fun onGloballyPositioned(coordinates: LayoutCoordinates) {
        updatePosition(coordinates)
    }

    private fun updatePosition(coordinates: LayoutCoordinates) {
        if (!isAttached || !coordinates.isAttached) return
        val newPos = coordinates.positionOnScreen()
        val newWindowId = currentValueOf(LocalView).windowId
        if (newPos != pillPositionOnScreen || newWindowId != windowId) {
            pillPositionOnScreen = newPos
            windowId = newWindowId
            invalidateDraw()
        }
    }

    override fun onDetach() {
        backdropLayer?.let { layer ->
            if (!layer.isReleased) {
                currentValueOf(LocalGraphicsContext).releaseGraphicsLayer(layer)
            }
        }
        backdropLayer = null
        cachedEffectKey = null
        pillPositionOnScreen = Offset.Unspecified
        windowId = null
    }

    override fun ContentDrawScope.draw() {
        val widthPx = size.width
        val heightPx = size.height
        val g = level.coerceIn(0f, 1f)
        if (
            g <= 0f ||
                widthPx < 1f ||
                heightPx < 1f ||
                pillPositionOnScreen.isUnspecified ||
                !drawContext.canvas.nativeCanvas.isHardwareAccelerated
        ) {
            drawRect(surfaceColor)
            drawContent()
            return
        }

        val frost = 1f - g
        val effectiveBlurDp = (frost * params.blurDp).coerceAtLeast(0f)
        val blurPx = effectiveBlurDp * density
        val padPx = ceil(maxOf(blurPx * 2.5f, 6f * density) + 4f).toInt()
        val layerWidth = (ceil(widthPx).toInt() + padPx * 2).coerceAtLeast(1)
        val layerHeight = (ceil(heightPx).toInt() + padPx * 2).coerceAtLeast(1)

        val paddedPillBounds =
            Rect(
                left = pillPositionOnScreen.x - padPx,
                top = pillPositionOnScreen.y - padPx,
                right = pillPositionOnScreen.x + widthPx + padPx,
                bottom = pillPositionOnScreen.y + heightPx + padPx,
            )

        val currentWindow = windowId ?: currentValueOf(LocalView).windowId
        val areas = matchingAreas(paddedPillBounds, currentWindow)
        if (areas.isEmpty()) {
            drawRect(surfaceColor)
            drawContent()
            return
        }

        val cornerRadiusDp = resolveCornerRadiusPx(shape, size, layoutDirection, this) / density
        val layer = obtainBackdropLayer()
        layer.clip = true
        updateRenderEffectIfNeeded(
            layer = layer,
            widthPx = widthPx,
            heightPx = heightPx,
            padPx = padPx,
            layerWidth = layerWidth,
            layerHeight = layerHeight,
            density = density,
            cornerRadiusDp = cornerRadiusDp,
            g = g,
            blurPx = blurPx,
        )

        var recorded = false
        try {
            layer.record(
                density = this,
                layoutDirection = layoutDirection,
                size = IntSize(layerWidth, layerHeight),
            ) {
                drawRect(backgroundColor)
                for (area in areas) {
                    val contentLayer = area.contentLayer ?: continue
                    if (contentLayer.isReleased) continue
                    val areaPos = area.positionOnScreen
                    if (areaPos.isUnspecified) continue
                    translate(
                        left = areaPos.x - pillPositionOnScreen.x + padPx,
                        top = areaPos.y - pillPositionOnScreen.y + padPx,
                    ) {
                        drawLayer(contentLayer)
                    }
                }
            }
            recorded = true
        } catch (_: IllegalStateException) {
            // Guard against unexpected nested layer recording.
            recorded = false
        }

        if (recorded) {
            translate(left = -padPx.toFloat(), top = -padPx.toFloat()) { drawLayer(layer) }
        } else {
            drawRect(surfaceColor)
        }
        drawContent()
    }

    private fun matchingAreas(targetBounds: Rect, currentWindow: Any?): List<HazeArea> {
        // Never sample an ancestor HazeSourceNode's layer (or any layer at/above its zIndex),
        // which would create a RenderNode cycle when a GlassPill is nested inside a hazeSource.
        var ancestorMinZIndex = Float.POSITIVE_INFINITY
        var hasAncestorSameState = false
        traverseAncestors(HAZE_SOURCE_TRAVERSE_KEY) { node ->
            val source = node as? HazeSourceNode
            if (source != null && source.state === hazeState) {
                hasAncestorSameState = true
                ancestorMinZIndex = min(ancestorMinZIndex, source.zIndex)
            }
            true
        }
        val result = ArrayList<HazeArea>(2)
        for (area in hazeState.areas) {
            if (hasAncestorSameState && area.zIndex >= ancestorMinZIndex) continue
            val contentLayer = area.contentLayer ?: continue
            if (contentLayer.isReleased) continue
            if (currentWindow != null && area.windowId != null && area.windowId != currentWindow) {
                continue
            }
            val pos = area.positionOnScreen
            val areaSize = area.size
            if (pos.isUnspecified || areaSize.isUnspecified || areaSize.isEmpty()) continue
            val areaRect = Rect(pos, areaSize)
            if (areaRect.overlaps(targetBounds)) {
                result.add(area)
            }
        }
        if (result.size > 1) {
            result.sortBy { it.zIndex }
        }
        return result
    }

    private fun obtainBackdropLayer(): GraphicsLayer {
        val existing = backdropLayer
        if (existing != null && !existing.isReleased) return existing
        val created = currentValueOf(LocalGraphicsContext).createGraphicsLayer()
        backdropLayer = created
        cachedEffectKey = null
        return created
    }

    private fun updateRenderEffectIfNeeded(
        layer: GraphicsLayer,
        widthPx: Float,
        heightPx: Float,
        padPx: Int,
        layerWidth: Int,
        layerHeight: Int,
        density: Float,
        cornerRadiusDp: Float,
        g: Float,
        blurPx: Float,
    ) {
        val key =
            EffectCacheKey(
                widthPx = widthPx.roundToInt(),
                heightPx = heightPx.roundToInt(),
                padPx = padPx,
                densityBits = density.toBits(),
                cornerRadiusBits = (cornerRadiusDp * 10f).roundToInt(),
                levelBits = (g * 1000f).roundToInt(),
                surfaceArgb = surfaceColor.toArgb(),
                params = params,
            )
        if (key == cachedEffectKey) return

        val clear = sqrt(g)
        val optic = g.toDouble().pow(0.65).toFloat()
        val widthDp = widthPx / density
        val heightDp = heightPx / density
        val sideDp = min(widthDp, heightDp)
        val clampedRadiusDp = cornerRadiusDp.coerceIn(0f, sideDp * 0.5f)
        val bevelDp = min(sideDp * params.bevelShare, params.bevelMostDp) * optic
        val depthDp = min(sideDp * params.depthShare, params.depthMostDp) * optic
        val dispersion = params.dispersionScale * optic
        val magnification = 1f + params.magnificationScale * optic
        val frostRaw = 1f - g
        val frostK = maxOf(smoothstep(0f, 0.6f, frostRaw), 0.22f * optic)
        val veil = 1f - (1f - params.veilLeast) * clear
        val rimSoften = (1f - (blurPx / (4f * density)).coerceIn(0f, 1f))
        val grainAmount = (2.0f / 255f) * maxOf(frostK, 0.45f * optic)

        val runtimeShader = shader ?: RuntimeShader(LIQUID_GLASS_AGSL).also { shader = it }
        runtimeShader.setFloatUniform("layerSize", layerWidth.toFloat(), layerHeight.toFloat())
        runtimeShader.setFloatUniform(
            "pillCenter",
            padPx + widthPx * 0.5f,
            padPx + heightPx * 0.5f,
        )
        runtimeShader.setFloatUniform("pillHalfDp", widthDp * 0.5f, heightDp * 0.5f)
        runtimeShader.setFloatUniform("radiusDp", clampedRadiusDp)
        runtimeShader.setFloatUniform("density", density)
        runtimeShader.setFloatUniform("bevelDp", bevelDp)
        runtimeShader.setFloatUniform("depthDp", depthDp)
        runtimeShader.setFloatUniform("dispersion", dispersion)
        runtimeShader.setFloatUniform("magnification", magnification)
        runtimeShader.setFloatUniform("frost", frostK)
        runtimeShader.setFloatUniform("rimSoften", rimSoften)
        runtimeShader.setFloatUniform("rimLight", params.rimLight * optic)
        runtimeShader.setFloatUniform(
            "surfaceTint",
            srgbToLinear(surfaceColor.red),
            srgbToLinear(surfaceColor.green),
            srgbToLinear(surfaceColor.blue),
        )
        runtimeShader.setFloatUniform("veil", veil)
        runtimeShader.setFloatUniform("grainAmount", grainAmount)

        val lensEffect = RenderEffect.createRuntimeShaderEffect(runtimeShader, "backdrop")
        val combined =
            if (blurPx >= 0.5f) {
                val blurEffect =
                    RenderEffect.createBlurEffect(blurPx, blurPx, Shader.TileMode.CLAMP)
                RenderEffect.createChainEffect(lensEffect, blurEffect)
            } else {
                lensEffect
            }
        layer.renderEffect = combined.asComposeRenderEffect()
        cachedEffectKey = key
    }

    private data class EffectCacheKey(
        val widthPx: Int,
        val heightPx: Int,
        val padPx: Int,
        val densityBits: Int,
        val cornerRadiusBits: Int,
        val levelBits: Int,
        val surfaceArgb: Int,
        val params: LiquidGlassParams,
    )
}

private fun resolveCornerRadiusPx(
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

private fun smoothstep(edge0: Float, edge1: Float, x: Float): Float {
    val t = ((x - edge0) / (edge1 - edge0)).coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}

private fun srgbToLinear(c: Float): Float =
    if (c <= 0.04045f) c / 12.92f else ((c + 0.055f) / 1.055f).toDouble().pow(2.4).toFloat()

/**
 * Rune's liquid-glass lens shader (`rune-fx/src/shaders/distort.wgsl` variant 2), ported to AGSL:
 * - Rounded-rectangle SDF & central-difference outward normal in dp
 * - Superellipse power-3 bevel profile with Snell's law refraction (IOR 1.5)
 * - Per-channel chromatic dispersion (R/G/B split along the bevel normal)
 * - Gentle lens magnification in the flat body
 * - 8-tap Jimenez IGN rim softening where steep bevel compression occurs
 * - Apple/Rune frosted material transfer (saturation boost + compressive sRGB lift)
 * - Static per-pixel micro-grain texture & anti-banding TPDF dither in linear/sRGB light
 * - Surface colour veil + subtle Fresnel/edge catch-light
 */
private const val LIQUID_GLASS_AGSL =
    """
uniform shader backdrop;
uniform float2 layerSize;
uniform float2 pillCenter;
uniform float2 pillHalfDp;
uniform float radiusDp;
uniform float density;
uniform float bevelDp;
uniform float depthDp;
uniform float dispersion;
uniform float magnification;
uniform float frost;
uniform float rimSoften;
uniform float rimLight;
uniform float3 surfaceTint;
uniform float veil;
uniform float grainAmount;

float3 to_lin(float3 c) {
    float3 lo = c / 12.92;
    float3 hi = pow((max(c, float3(0.0)) + 0.055) / 1.055, float3(2.4));
    return mix(hi, lo, step(c, float3(0.04045)));
}

float3 to_srgb(float3 c) {
    float3 lo = c * 12.92;
    float3 hi = 1.055 * pow(max(c, float3(0.0)), float3(1.0 / 2.4)) - 0.055;
    return mix(hi, lo, step(c, float3(0.0031308)));
}

float ign(float2 px) {
    return fract(52.9829189 * fract(dot(floor(px), float2(0.06711056, 0.00583715))));
}

float sd_rrect(float2 q, float2 h, float r) {
    float rr = clamp(r, 0.0, min(h.x, h.y));
    float2 k = abs(q) - h + rr;
    return length(max(k, float2(0.0))) + min(max(k.x, k.y), 0.0) - rr;
}

float bend_at(float t) {
    float u = clamp(1.0 - t, 0.0, 0.9999);
    if (u <= 1e-5) {
        return 0.0;
    }
    float u2 = u * u;
    float u3 = u2 * u;
    float slope = u2 * pow(max(1.0 - u3, 1e-6), -2.0 / 3.0);
    float tilt = atan(min(slope, 1e4));
    float bent = asin(sin(tilt) / 1.5);
    return tan(tilt - bent);
}

float3 frosted(float3 c, float k) {
    float l = dot(c, float3(0.2126, 0.7152, 0.0722));
    float3 sat = max(mix(float3(l), c, 1.0 + 0.9 * k), float3(0.0));
    float3 e = to_srgb(sat);
    return to_lin(e * (1.0 - 0.32 * k) + float3(0.11 * k));
}

half4 main(float2 fragCoord) {
    float2 q = (fragCoord - pillCenter) / density;
    float d = sd_rrect(q, pillHalfDp, radiusDp);
    if (d > 2.0) {
        return half4(0.0, 0.0, 0.0, 0.0);
    }

    float e = 0.5;
    float gx = sd_rrect(q + float2(e, 0.0), pillHalfDp, radiusDp)
             - sd_rrect(q - float2(e, 0.0), pillHalfDp, radiusDp);
    float gy = sd_rrect(q + float2(0.0, e), pillHalfDp, radiusDp)
             - sd_rrect(q - float2(0.0, e), pillHalfDp, radiusDp);
    float2 nrm = float2(gx, gy) / max(length(float2(gx, gy)), 1e-5);

    float depth = max(-d, 0.0);
    float bevel = max(bevelDp, 0.5);
    float tt = clamp(depth / bevel, 0.0, 1.0);
    float bend = depthDp * bend_at(tt);
    float2 inward = -nrm;

    float2 minCoord = float2(0.5);
    float2 maxCoord = layerSize - float2(0.5);
    float2 srcG = clamp(pillCenter + ((q + inward * bend) / magnification) * density, minCoord, maxCoord);
    float2 srcR = clamp(pillCenter + ((q + inward * bend * (1.0 - dispersion)) / magnification) * density, minCoord, maxCoord);
    float2 srcB = clamp(pillCenter + ((q + inward * bend * (1.0 + dispersion)) / magnification) * density, minCoord, maxCoord);

    float3 srgbCol = float3(
        backdrop.eval(srcR).r,
        backdrop.eval(srcG).g,
        backdrop.eval(srcB).b
    );
    float3 col = to_lin(clamp(srgbCol, 0.0, 1.0));

    if (rimSoften > 0.001 && depthDp > 0.1) {
        float rim = clamp(bend / max(1.118 * depthDp, 1e-3), 0.0, 1.0);
        float soften = min((rim > 0.0 ? pow(rim, 1.5) : 0.0) * 0.55, 1.0) * rimSoften;
        if (soften > 0.005) {
            float radPx = 1.3 * density;
            float j = ign(fragCoord) * 6.2831853;
            float3 acc = float3(0.0);
            for (int k = 0; k < 8; k++) {
                float fk = float(k);
                float a = j + fk * 2.39996;
                float rr = radPx * sqrt((fk + 0.5) / 8.0);
                float2 p = clamp(srcG + float2(cos(a), sin(a)) * rr, minCoord, maxCoord);
                acc += to_lin(clamp(backdrop.eval(p).rgb, 0.0, 1.0));
            }
            col = mix(col, acc * 0.125, soften);
        }
    }

    if (frost > 0.001) {
        col = frosted(col, frost);
    }

    if (grainAmount > 0.0001) {
        float gNoise = ign(fragCoord) - ign(fragCoord + float2(37.0, 17.0));
        col = to_lin(max(to_srgb(col) + float3(gNoise * grainAmount), float3(0.0)));
    }

    if (veil > 0.0) {
        col = mix(col, surfaceTint, veil);
    }

    col = col * 0.96;

    if (rimLight > 0.001) {
        float2 L = float2(-0.496, -0.868);
        float facing = max(dot(nrm, L), 0.0);
        float away = max(-dot(nrm, L), 0.0);
        float sky = clamp(0.5 - 0.5 * q.y / max(pillHalfDp.y, 1.0), 0.0, 1.0);
        float u = 1.0 - tt;
        float fres = u * u * u * 0.05 * (0.25 + 0.75 * sky);
        float line = exp(-((depth - 0.75) * (depth - 0.75)) / (0.55 * 0.55));
        float glow = exp(-((depth - 1.4) * (depth - 1.4)) / (2.4 * 2.4));
        float fPow25 = facing > 0.0 ? pow(facing, 2.5) : 0.0;
        float aPow3 = away * away * away;
        float fPow4 = facing * facing * facing * facing;
        float spec = line * (0.9 * fPow25 + 0.35 * aPow3) + glow * 0.1 * fPow4;
        float inner = exp(-((tt - 0.32) * (tt - 0.32)) / (0.18 * 0.18)) * away * away * 0.06;
        float edge = exp(-((depth - 0.3) * (depth - 0.3)) / (0.45 * 0.45)) * 0.12;
        float light = (0.004 + fres + spec + inner + edge) * rimLight;
        col += float3(light);
    }

    float3 outSrgb = to_srgb(max(col, float3(0.0)));
    float dither = (ign(fragCoord) + ign(fragCoord + float2(13.0, 29.0)) - 1.0) / 255.0;
    float gate = smoothstep(0.0, 3.0 / 255.0, max(outSrgb.r, max(outSrgb.g, outSrgb.b)));
    outSrgb = clamp(outSrgb + float3(dither * gate), 0.0, 1.0);
    return half4(outSrgb, 1.0);
}
"""
