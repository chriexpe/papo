// Android 13+ (API 33+) liquid-glass backdrop sampling modifier and cycle-safe backdrop scope.
// Owns capturing overlapping `HazeArea` layers into a padded `GraphicsLayer` and applying the
// AGSL lens effect without ever creating a `RenderNode` cycle; leaves the shader maths to
// `LiquidGlassShader.kt`, elevation shadows to `PillShadow.kt`, and pill wiring to
// `AppSurfaces.kt`.

package io.github.chriexpe.papo.compose.ui.theme

import android.graphics.RenderEffect as AndroidRenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.isUnspecified
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.CompositingStrategy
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
import androidx.compose.ui.node.TraversableNode
import androidx.compose.ui.node.currentValueOf
import androidx.compose.ui.node.invalidateDraw
import androidx.compose.ui.node.traverseAncestors
import androidx.compose.ui.platform.InspectorInfo
import androidx.compose.ui.platform.LocalGraphicsContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.IntSize
import dev.chrisbanes.haze.HazeArea
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.hazeSource
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.key
import kotlin.math.ceil
import kotlin.math.min
import kotlin.math.roundToInt

private object BackdropScopeTraverseKey

/**
 * Registers this subtree as a backdrop source for floating [GlassPill] surfaces while marking the
 * ancestor chain with a private traverse key so nested pills skip this layer instead of creating a
 * `RenderNode` cycle.
 */
internal fun Modifier.glassBackdrop(state: HazeState, zIndex: Float = 0f): Modifier =
    this.then(BackdropScopeElement(state, zIndex)).hazeSource(state, zIndex = zIndex)

private data class BackdropScopeElement(val state: HazeState, val zIndex: Float) :
    ModifierNodeElement<BackdropScopeNode>() {
    override fun create(): BackdropScopeNode = BackdropScopeNode(state, zIndex)

    override fun update(node: BackdropScopeNode) {
        node.state = state
        node.zIndex = zIndex
    }

    override fun InspectorInfo.inspectableProperties() {
        name = "glassBackdrop"
        properties["zIndex"] = zIndex
    }
}

private class BackdropScopeNode(var state: HazeState, var zIndex: Float) :
    Modifier.Node(), TraversableNode {
    override val traverseKey: Any = BackdropScopeTraverseKey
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
        LiquidGlassNode(hazeState, shape, level, surfaceColor, backgroundColor, params)

    override fun update(node: LiquidGlassNode) {
        node.update(hazeState, shape, level, surfaceColor, backgroundColor, params)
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
    private var cachedBlurPx: Float = Float.NaN
    private var cachedBlurEffect: AndroidRenderEffect? = null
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
        cachedBlurPx = Float.NaN
        cachedBlurEffect = null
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

        val effectiveBlurDp = ((1f - g) * params.blurDp).coerceAtLeast(0f)
        val blurPx = effectiveBlurDp * density
        val padPx = ceil(maxOf(blurPx * 2.5f, 6f * density) + 4f).toInt()
        val layerWidthPx = (ceil(widthPx).toInt() + padPx * 2).coerceAtLeast(1)
        val layerHeightPx = (ceil(heightPx).toInt() + padPx * 2).coerceAtLeast(1)

        val paddedBounds =
            Rect(
                left = pillPositionOnScreen.x - padPx,
                top = pillPositionOnScreen.y - padPx,
                right = pillPositionOnScreen.x + widthPx + padPx,
                bottom = pillPositionOnScreen.y + heightPx + padPx,
            )

        val currentWindow = windowId ?: currentValueOf(LocalView).windowId
        val areas = matchingAreas(paddedBounds, currentWindow)
        if (areas.isEmpty()) {
            drawRect(surfaceColor)
            drawContent()
            return
        }

        val cornerRadiusDp = resolveCornerRadiusPx(shape, size, layoutDirection, this) / density
        val layer = obtainBackdropLayer()
        layer.clip = true
        layer.compositingStrategy = CompositingStrategy.Offscreen
        updateRenderEffectIfNeeded(
            layer = layer,
            widthPx = widthPx,
            heightPx = heightPx,
            padPx = padPx,
            layerWidthPx = layerWidthPx,
            layerHeightPx = layerHeightPx,
            densityPxPerDp = density,
            cornerRadiusDp = cornerRadiusDp,
            g = g,
            blurPx = blurPx,
        )

        var recorded = false
        try {
            layer.record(
                density = this,
                layoutDirection = layoutDirection,
                size = IntSize(layerWidthPx, layerHeightPx),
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
            // Fall back to solid fill if an ancestor layer is mid-recording.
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
        var ancestorMinZIndex = Float.POSITIVE_INFINITY
        var insideBackdrop = false
        traverseAncestors(BackdropScopeTraverseKey) { node ->
            val scope = node as? BackdropScopeNode
            if (scope != null && scope.state === hazeState) {
                insideBackdrop = true
                ancestorMinZIndex = min(ancestorMinZIndex, scope.zIndex)
            }
            true
        }

        val result = ArrayList<HazeArea>(2)
        for (area in hazeState.areas) {
            if (insideBackdrop && area.zIndex >= ancestorMinZIndex) continue
            val contentLayer = area.contentLayer ?: continue
            if (contentLayer.isReleased) continue
            if (currentWindow != null && area.windowId != null && area.windowId != currentWindow) {
                continue
            }
            val pos = area.positionOnScreen
            val areaSize = area.size
            if (pos.isUnspecified || areaSize.isUnspecified || areaSize.isEmpty()) continue
            if (Rect(pos, areaSize).overlaps(targetBounds)) {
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
        layerWidthPx: Int,
        layerHeightPx: Int,
        densityPxPerDp: Float,
        cornerRadiusDp: Float,
        g: Float,
        blurPx: Float,
    ) {
        val key =
            EffectCacheKey(
                widthPx = widthPx.roundToInt(),
                heightPx = heightPx.roundToInt(),
                padPx = padPx,
                densityBits = densityPxPerDp.toBits(),
                cornerRadiusTenthsDp = (cornerRadiusDp * 10f).roundToInt(),
                levelMillis = (g * 1000f).roundToInt(),
                surfaceArgb = surfaceColor.toArgb(),
                params = params,
            )
        if (key == cachedEffectKey) return

        val runtimeShader = shader ?: createLiquidGlassShader().also { shader = it }
        val blurEffect =
            if (blurPx >= 0.5f) {
                if (cachedBlurEffect == null || cachedBlurPx != blurPx) {
                    cachedBlurPx = blurPx
                    AndroidRenderEffect.createBlurEffect(blurPx, blurPx, Shader.TileMode.CLAMP)
                        .also { cachedBlurEffect = it }
                } else {
                    cachedBlurEffect
                }
            } else {
                null
            }
        layer.renderEffect =
            buildLiquidGlassRenderEffect(
                    runtimeShader = runtimeShader,
                    widthPx = widthPx,
                    heightPx = heightPx,
                    padPx = padPx,
                    layerWidthPx = layerWidthPx,
                    layerHeightPx = layerHeightPx,
                    densityPxPerDp = densityPxPerDp,
                    cornerRadiusDp = cornerRadiusDp,
                    level = g,
                    blurPx = blurPx,
                    surfaceColor = surfaceColor,
                    params = params,
                    cachedBlurEffect = blurEffect,
                )
                .asComposeRenderEffect()
        cachedEffectKey = key
    }

    private data class EffectCacheKey(
        val widthPx: Int,
        val heightPx: Int,
        val padPx: Int,
        val densityBits: Int,
        val cornerRadiusTenthsDp: Int,
        val levelMillis: Int,
        val surfaceArgb: Int,
        val params: LiquidGlassParams,
    )
}
