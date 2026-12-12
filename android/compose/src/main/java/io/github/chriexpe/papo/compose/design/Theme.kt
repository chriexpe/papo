// The four themes (`docs/design.md` §4, Themes) and the OKLCH lightness each gives the neutral
// tokens before any background colour tints them. The tokens built from them are `Palette`'s; which
// theme is chosen is the Appearance settings'.

package io.github.chriexpe.papo.compose.design

/** The colour theme: a setting of its own, not the system's light or dark preference. */
internal enum class Theme {
    /** True black on every large surface. */
    Oled,
    Graphite,
    Light,
    /** Every surface a step below white, so white pills stand out. */
    SoftLight;

    val dark: Boolean
        get() = this == Oled || this == Graphite

    /** Where a highlight starts (`docs/design.md` §4, Highlights): lightness and chroma. */
    internal val highlightStart: Pair<Float, Float>
        get() =
            when (this) {
                Oled -> 0.170f to 0.040f
                Graphite -> 0.262f to 0.030f
                Light -> 0.962f to 0.035f
                SoftLight -> 0.942f to 0.040f
            }

    internal val lightness: Lightness
        get() =
            when (this) {
                Oled ->
                    Lightness(
                        surfaceRail = 0.000f,
                        surfaceSidebar = 0.000f,
                        surfaceHover = 0.195f,
                        surfaceContent = 0.000f,
                        surfacePill = 0.175f,
                        surfacePillHover = 0.225f,
                        surfaceCode = 0.135f,
                        lineSubtle = 0.225f,
                        lineStrong = 0.320f,
                        linePill = 0.255f,
                        textPrimary = 0.965f,
                        textSecondary = 0.800f,
                        textMuted = 0.645f,
                    )
                Graphite ->
                    Lightness(
                        surfaceRail = 0.205f,
                        surfaceSidebar = 0.228f,
                        surfaceHover = 0.275f,
                        surfaceContent = 0.252f,
                        surfacePill = 0.270f,
                        surfacePillHover = 0.225f,
                        surfaceCode = 0.222f,
                        lineSubtle = 0.310f,
                        lineStrong = 0.390f,
                        linePill = 0.360f,
                        textPrimary = 0.955f,
                        textSecondary = 0.800f,
                        textMuted = 0.665f,
                    )
                Light ->
                    Lightness(
                        surfaceRail = 0.952f,
                        surfaceSidebar = 0.972f,
                        surfaceHover = 0.940f,
                        surfaceContent = 1.000f,
                        surfacePill = 1.000f,
                        surfacePillHover = 0.940f,
                        surfaceCode = 0.968f,
                        lineSubtle = 0.918f,
                        lineStrong = 0.840f,
                        linePill = 0.905f,
                        textPrimary = 0.215f,
                        textSecondary = 0.400f,
                        textMuted = 0.520f,
                    )
                SoftLight ->
                    Lightness(
                        surfaceRail = 0.925f,
                        surfaceSidebar = 0.950f,
                        surfaceHover = 0.918f,
                        surfaceContent = 0.975f,
                        surfacePill = 1.000f,
                        surfacePillHover = 0.918f,
                        surfaceCode = 0.945f,
                        lineSubtle = 0.900f,
                        lineStrong = 0.820f,
                        linePill = 0.890f,
                        textPrimary = 0.215f,
                        textSecondary = 0.395f,
                        textMuted = 0.505f,
                    )
            }

    companion object {
        /** Follow the system: Light by day, [darkTheme] by night (§8.2). */
        fun followingSystem(systemDark: Boolean, darkTheme: Theme = Graphite): Theme =
            if (systemDark) darkTheme else Light
    }
}

/** OKLCH lightness (0–1) of the neutral tokens a theme defines. */
internal data class Lightness(
    val surfaceRail: Float,
    val surfaceSidebar: Float,
    val surfaceHover: Float,
    val surfaceContent: Float,
    val surfacePill: Float,
    val surfacePillHover: Float,
    val surfaceCode: Float,
    val lineSubtle: Float,
    val lineStrong: Float,
    val linePill: Float,
    val textPrimary: Float,
    val textSecondary: Float,
    val textMuted: Float,
)
