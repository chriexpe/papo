// Liquid-glass lens shader for Android 13+ (API 33+), porting `crates/papo-desktop/src/glass.rs`
// and `rune-fx`'s `distort.wgsl` lens variant to AGSL. Owns the optical parameters, the AGSL
// source, and building the chained blur + refraction `RenderEffect`; leaves backdrop capture to
// `LiquidGlass.kt` and outer shadows to `PillShadow.kt`.

package io.github.chriexpe.papo.compose.ui.theme

import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.ui.graphics.Color
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * Optical parameters for Rune's liquid-glass lens, driven by Shape and type's `0–1` Glass slider.
 * All length fields are in `dp`; dimensionless factors are in `0–1`.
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
)

internal val DarkLiquidGlassParams = LiquidGlassParams(veilLeast = 0.35f)
internal val LightLiquidGlassParams = LiquidGlassParams(veilLeast = 0.42f)

/**
 * Configures [runtimeShader] for a pill of size ([widthPx], [heightPx]) centred inside a padded
 * backdrop layer of ([layerWidthPx], [layerHeightPx]) and returns the combined hardware
 * [RenderEffect] (optional pre-blur chained into the refraction lens).
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
internal fun buildLiquidGlassRenderEffect(
    runtimeShader: RuntimeShader,
    widthPx: Float,
    heightPx: Float,
    padPx: Int,
    layerWidthPx: Int,
    layerHeightPx: Int,
    densityPxPerDp: Float,
    cornerRadiusDp: Float,
    level: Float,
    blurPx: Float,
    surfaceColor: Color,
    params: LiquidGlassParams,
    cachedBlurEffect: RenderEffect? = null,
): RenderEffect {
    val g = level.coerceIn(0f, 1f)
    val clear = sqrt(g)
    // Ramp bevel/depth faster than linear so the default 50 % Glass setting shows clear refraction.
    val optic = g.toDouble().pow(0.65).toFloat()
    val widthDp = widthPx / densityPxPerDp
    val heightDp = heightPx / densityPxPerDp
    val sideDp = min(widthDp, heightDp)
    val clampedRadiusDp = cornerRadiusDp.coerceIn(0f, sideDp * 0.5f)
    val bevelDp = min(sideDp * params.bevelShare, params.bevelMostDp) * optic
    val depthDp = min(sideDp * params.depthShare, params.depthMostDp) * optic
    val dispersion = params.dispersionScale * optic
    val magnification = 1f + params.magnificationScale * optic
    val frostRaw = 1f - g
    val frostK = maxOf(smoothstep(0f, 0.6f, frostRaw), 0.22f * optic)
    val veil = 1f - (1f - params.veilLeast) * clear
    val rimSoften = 1f - (blurPx / (4f * densityPxPerDp)).coerceIn(0f, 1f)
    val grainAmount = (2.0f / 255f) * maxOf(frostK, 0.45f * optic)

    runtimeShader.setFloatUniform("layerSize", layerWidthPx.toFloat(), layerHeightPx.toFloat())
    runtimeShader.setFloatUniform("pillCenter", padPx + widthPx * 0.5f, padPx + heightPx * 0.5f)
    runtimeShader.setFloatUniform("pillHalfDp", widthDp * 0.5f, heightDp * 0.5f)
    runtimeShader.setFloatUniform("radiusDp", clampedRadiusDp)
    runtimeShader.setFloatUniform("density", densityPxPerDp)
    runtimeShader.setFloatUniform("bevelDp", bevelDp)
    runtimeShader.setFloatUniform("depthDp", depthDp)
    runtimeShader.setFloatUniform("dispersion", dispersion)
    runtimeShader.setFloatUniform("magnification", magnification)
    runtimeShader.setFloatUniform("frost", frostK)
    runtimeShader.setFloatUniform("rimSoften", rimSoften)
    runtimeShader.setFloatUniform(
        "surfaceTint",
        srgbToLinear(surfaceColor.red),
        srgbToLinear(surfaceColor.green),
        srgbToLinear(surfaceColor.blue),
    )
    runtimeShader.setFloatUniform("veil", veil)
    runtimeShader.setFloatUniform("grainAmount", grainAmount)

    val lensEffect = RenderEffect.createRuntimeShaderEffect(runtimeShader, "backdrop")
    return if (blurPx >= 0.5f) {
        val blurEffect =
            cachedBlurEffect ?: RenderEffect.createBlurEffect(blurPx, blurPx, Shader.TileMode.CLAMP)
        RenderEffect.createChainEffect(lensEffect, blurEffect)
    } else {
        lensEffect
    }
}

internal fun createLiquidGlassShader(): RuntimeShader =
    @Suppress("NewApi") RuntimeShader(LIQUID_GLASS_AGSL)

private fun smoothstep(edge0: Float, edge1: Float, x: Float): Float {
    val t = ((x - edge0) / (edge1 - edge0)).coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}

private fun srgbToLinear(c: Float): Float =
    if (c <= 0.04045f) c / 12.92f else ((c + 0.055f) / 1.055f).toDouble().pow(2.4).toFloat()

/**
 * Rune's liquid-glass lens shader (`rune-fx` `distort.wgsl` variant 2), ported to AGSL:
 * - Rounded-rectangle SDF & central-difference outward normal in dp
 * - Superellipse power-3 bevel profile with Snell's law refraction (IOR 1.5)
 * - Per-channel chromatic dispersion (R/G/B split along the bevel normal)
 * - Gentle lens magnification in the flat body
 * - 8-tap Jimenez IGN rim softening where steep bevel compression occurs
 * - Frosted material transfer (saturation boost + compressive sRGB lift)
 * - Static per-pixel micro-grain texture & anti-banding TPDF dither
 * - Surface colour veil (lens rim light stays off, matching desktop `glass.rs`)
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

    float depth = max(-d, 0.0);
    float bevel = max(bevelDp, 0.5);
    float2 minCoord = float2(0.5);
    float2 maxCoord = layerSize - float2(0.5);
    float bend = 0.0;
    float2 srcG;
    float3 srgbCol;
    if (depth >= bevel) {
        // Interior flat body: bend is identically 0, so R/G/B sample the same coordinate once
        // without evaluating the four central-difference SDF neighbours.
        srcG = clamp(pillCenter + (q / magnification) * density, minCoord, maxCoord);
        srgbCol = backdrop.eval(srcG).rgb;
    } else {
        float e = 0.5;
        float gx = sd_rrect(q + float2(e, 0.0), pillHalfDp, radiusDp)
                 - sd_rrect(q - float2(e, 0.0), pillHalfDp, radiusDp);
        float gy = sd_rrect(q + float2(0.0, e), pillHalfDp, radiusDp)
                 - sd_rrect(q - float2(0.0, e), pillHalfDp, radiusDp);
        float2 inward = -float2(gx, gy) / max(length(float2(gx, gy)), 1e-5);
        bend = depthDp * bend_at(clamp(depth / bevel, 0.0, 1.0));
        srcG = clamp(pillCenter + ((q + inward * bend) / magnification) * density, minCoord, maxCoord);
        float2 srcR = clamp(pillCenter + ((q + inward * bend * (1.0 - dispersion)) / magnification) * density, minCoord, maxCoord);
        float2 srcB = clamp(pillCenter + ((q + inward * bend * (1.0 + dispersion)) / magnification) * density, minCoord, maxCoord);
        srgbCol = float3(
            backdrop.eval(srcR).r,
            backdrop.eval(srcG).g,
            backdrop.eval(srcB).b
        );
    }
    float3 col = to_lin(clamp(srgbCol, 0.0, 1.0));

    if (bend > 0.0 && rimSoften > 0.001 && depthDp > 0.1) {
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

    float3 outSrgb = to_srgb(max(col, float3(0.0)));
    float dither = (ign(fragCoord) + ign(fragCoord + float2(13.0, 29.0)) - 1.0) / 255.0;
    float gate = smoothstep(0.0, 3.0 / 255.0, max(outSrgb.r, max(outSrgb.g, outSrgb.b)));
    outSrgb = clamp(outSrgb + float3(dither * gate), 0.0, 1.0);
    return half4(outSrgb, 1.0);
}
"""
