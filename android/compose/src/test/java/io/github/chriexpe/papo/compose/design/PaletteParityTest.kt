package io.github.chriexpe.papo.compose.design

import kotlin.math.abs
import kotlin.math.roundToInt
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The port computes the desktop's colours, not only colours that pass the floors (a wrong constant
 * would still pass them, the fitting would hide it). The expected values were printed by the
 * desktop's own `design` module (`Palette::with`) on 2026-12-12; each channel may differ by one
 * step of 255, from `f32` rounding between Rust and the JVM. The light themes' tile and panel are
 * the phone's own: the pill and the sidebar, as on dark themes (Christian, 2026-12-12).
 */
class PaletteParityTest {
    private class Golden(
        val name: String,
        val spec: PaletteSpec,
        val tokens: (Palette) -> List<Pair<String, Pair<LinearColour, String>>>,
    )

    private val goldens =
        listOf(
            Golden(
                "graphite",
                PaletteSpec(Theme.Graphite, Accent.Blue, Background.Default),
            ) { palette ->
                listOf(
                    "sidebar" to (palette.surfaceSidebar to "#1a1d20"),
                    "content" to (palette.surfaceContent to "#1f2226"),
                    "pill" to (palette.surfacePill to "#23272b"),
                    "hover" to (palette.surfaceHover to "#25282c"),
                    "pillHover" to (palette.surfacePillHover to "#191c20"),
                    "pillSelected" to (palette.surfacePillSelected to "#111c2a"),
                    "selected" to (palette.surfaceSelected to "#1f2833"),
                    "code" to (palette.surfaceCode to "#191b1f"),
                    "tile" to (palette.surfaceTile to "#23272b"),
                    "panel" to (palette.surfacePanel to "#1a1d20"),
                    "lineSubtle" to (palette.lineSubtle to "#2d3135"),
                    "lineStrong" to (palette.lineStrong to "#41454b"),
                    "linePill" to (palette.linePill to "#393d43"),
                    "textPrimary" to (palette.textPrimary to "#eff0f2"),
                    "textSecondary" to (palette.textSecondary to "#bcbec0"),
                    "textMuted" to (palette.textMuted to "#929497"),
                    "accent" to (palette.accent to "#499eff"),
                    "accentSoft" to (palette.accentSoft to "#29394c"),
                    "link" to (palette.link to "#7bb3ff"),
                    "danger" to (palette.danger to "#e88f87"),
                    "warning" to (palette.warning to "#e3be80"),
                    "success" to (palette.success to "#87c293"),
                    "mention" to (palette.mention to "#f4514f"),
                    "highlightMention" to (palette.highlightMention to "#2d2214"),
                    "presenceOnline" to (palette.presenceOnline to "#3fc168"),
                    "presenceAway" to (palette.presenceAway to "#e7ac2a"),
                )
            },
            Golden(
                "oled",
                PaletteSpec(Theme.Oled, Accent.Blue, Background.Default),
            ) { palette ->
                listOf(
                    "sidebar" to (palette.surfaceSidebar to "#000000"),
                    "content" to (palette.surfaceContent to "#000000"),
                    "pill" to (palette.surfacePill to "#0e1114"),
                    "hover" to (palette.surfaceHover to "#131518"),
                    "pillHover" to (palette.surfacePillHover to "#191c20"),
                    "pillSelected" to (palette.surfacePillSelected to "#121c29"),
                    "selected" to (palette.surfaceSelected to "#0e151f"),
                    "code" to (palette.surfaceCode to "#07080b"),
                    "tile" to (palette.surfaceTile to "#0e1114"),
                    "panel" to (palette.surfacePanel to "#000000"),
                    "lineSubtle" to (palette.lineSubtle to "#191c20"),
                    "lineStrong" to (palette.lineStrong to "#2f3338"),
                    "linePill" to (palette.linePill to "#202327"),
                    "textPrimary" to (palette.textPrimary to "#f2f3f5"),
                    "textSecondary" to (palette.textSecondary to "#bcbec0"),
                    "textMuted" to (palette.textMuted to "#8b8e91"),
                    "accent" to (palette.accent to "#499eff"),
                    "accentSoft" to (palette.accentSoft to "#020916"),
                    "link" to (palette.link to "#7bb3ff"),
                    "danger" to (palette.danger to "#e88f87"),
                    "warning" to (palette.warning to "#e3be80"),
                    "success" to (palette.success to "#87c293"),
                    "mention" to (palette.mention to "#f4514f"),
                    "highlightMention" to (palette.highlightMention to "#180d00"),
                    "presenceOnline" to (palette.presenceOnline to "#3fc168"),
                    "presenceAway" to (palette.presenceAway to "#e7ac2a"),
                )
            },
            Golden(
                "light",
                PaletteSpec(Theme.Light, Accent.Blue, Background.Default),
            ) { palette ->
                listOf(
                    "sidebar" to (palette.surfaceSidebar to "#f4f6f9"),
                    "content" to (palette.surfaceContent to "#ffffff"),
                    "pill" to (palette.surfacePill to "#ffffff"),
                    "hover" to (palette.surfaceHover to "#e9ebef"),
                    "pillHover" to (palette.surfacePillHover to "#e9ebef"),
                    "pillSelected" to (palette.surfacePillSelected to "#e2ecfa"),
                    "selected" to (palette.surfaceSelected to "#e1eaf7"),
                    "code" to (palette.surfaceCode to "#f2f5f8"),
                    "tile" to (palette.surfaceTile to "#ffffff"),
                    "panel" to (palette.surfacePanel to "#f4f6f9"),
                    "lineSubtle" to (palette.lineSubtle to "#e1e4e8"),
                    "lineStrong" to (palette.lineStrong to "#c7cbcf"),
                    "linePill" to (palette.linePill to "#dde0e3"),
                    "textPrimary" to (palette.textPrimary to "#181a1b"),
                    "textSecondary" to (palette.textSecondary to "#46484b"),
                    "textMuted" to (palette.textMuted to "#66696d"),
                    "accent" to (palette.accent to "#1270d9"),
                    "accentSoft" to (palette.accentSoft to "#e4eefc"),
                    "link" to (palette.link to "#1c62b6"),
                    "danger" to (palette.danger to "#9f4d48"),
                    "warning" to (palette.warning to "#865725"),
                    "success" to (palette.success to "#397247"),
                    "mention" to (palette.mention to "#de3b3d"),
                    "highlightMention" to (palette.highlightMention to "#fff0db"),
                    "presenceOnline" to (palette.presenceOnline to "#009040"),
                    "presenceAway" to (palette.presenceAway to "#a17500"),
                )
            },
            Golden(
                "soft",
                PaletteSpec(Theme.SoftLight, Accent.Blue, Background.Default),
            ) { palette ->
                listOf(
                    "sidebar" to (palette.surfaceSidebar to "#eceff2"),
                    "content" to (palette.surfaceContent to "#f5f7f9"),
                    "pill" to (palette.surfacePill to "#ffffff"),
                    "hover" to (palette.surfaceHover to "#e1e4e8"),
                    "pillHover" to (palette.surfacePillHover to "#e1e4e8"),
                    "pillSelected" to (palette.surfacePillSelected to "#dbe5f3"),
                    "selected" to (palette.surfaceSelected to "#dae4f1"),
                    "code" to (palette.surfaceCode to "#eaedf0"),
                    "tile" to (palette.surfaceTile to "#ffffff"),
                    "panel" to (palette.surfacePanel to "#eceff2"),
                    "lineSubtle" to (palette.lineSubtle to "#dbdee2"),
                    "lineStrong" to (palette.lineStrong to "#c1c4c9"),
                    "linePill" to (palette.linePill to "#d8dbdf"),
                    "textPrimary" to (palette.textPrimary to "#181a1b"),
                    "textSecondary" to (palette.textSecondary to "#444749"),
                    "textMuted" to (palette.textMuted to "#626568"),
                    "accent" to (palette.accent to "#1270d9"),
                    "accentSoft" to (palette.accentSoft to "#dce7f7"),
                    "link" to (palette.link to "#1c62b6"),
                    "danger" to (palette.danger to "#9f4d48"),
                    "warning" to (palette.warning to "#865725"),
                    "success" to (palette.success to "#397247"),
                    "mention" to (palette.mention to "#de3b3d"),
                    "highlightMention" to (palette.highlightMention to "#fce9cf"),
                    "presenceOnline" to (palette.presenceOnline to "#009040"),
                    "presenceAway" to (palette.presenceAway to "#a17500"),
                )
            },
            Golden(
                "graphite-teal-tint",
                PaletteSpec(
                    Theme.Graphite,
                    Accent.Teal,
                    Background(listOf(BackgroundColour(30f, 1f)), 1f),
                ),
            ) { palette ->
                listOf(
                    "sidebar" to (palette.surfaceSidebar to "#2f130f"),
                    "content" to (palette.surfaceContent to "#361814"),
                    "pill" to (palette.surfacePill to "#3c1c17"),
                    "hover" to (palette.surfaceHover to "#3d1d18"),
                    "pillHover" to (palette.surfacePillHover to "#2e130e"),
                    "pillSelected" to (palette.surfacePillSelected to "#271713"),
                    "selected" to (palette.surfaceSelected to "#35231e"),
                    "code" to (palette.surfaceCode to "#2d120e"),
                    "tile" to (palette.surfaceTile to "#3c1c17"),
                    "panel" to (palette.surfacePanel to "#2f130f"),
                    "lineSubtle" to (palette.lineSubtle to "#48251f"),
                    "lineStrong" to (palette.lineStrong to "#633730"),
                    "linePill" to (palette.linePill to "#59302a"),
                    "textPrimary" to (palette.textPrimary to "#f9edeb"),
                    "textSecondary" to (palette.textSecondary to "#cbb9b6"),
                    "textMuted" to (palette.textMuted to "#a58e89"),
                    "accent" to (palette.accent to "#00bec3"),
                    "accentSoft" to (palette.accentSoft to "#413733"),
                    "link" to (palette.link to "#00cacc"),
                    "danger" to (palette.danger to "#e88f87"),
                    "warning" to (palette.warning to "#e3be80"),
                    "success" to (palette.success to "#87c293"),
                    "mention" to (palette.mention to "#f4514f"),
                    "highlightMention" to (palette.highlightMention to "#2d2214"),
                    "presenceOnline" to (palette.presenceOnline to "#3fc168"),
                    "presenceAway" to (palette.presenceAway to "#e7ac2a"),
                )
            },
            Golden(
                "soft-green-tint",
                PaletteSpec(
                    Theme.SoftLight,
                    Accent.Green,
                    Background(listOf(BackgroundColour(150f, 0.8f)), 0.7f),
                ),
            ) { palette ->
                listOf(
                    "sidebar" to (palette.surfaceSidebar to "#e8f2e9"),
                    "content" to (palette.surfaceContent to "#f2f9f3"),
                    "pill" to (palette.surfacePill to "#ffffff"),
                    "hover" to (palette.surfaceHover to "#dce7de"),
                    "pillHover" to (palette.surfacePillHover to "#dce7de"),
                    "pillSelected" to (palette.surfacePillSelected to "#dce8dd"),
                    "selected" to (palette.surfaceSelected to "#d7e9d9"),
                    "code" to (palette.surfaceCode to "#e6f0e7"),
                    "tile" to (palette.surfaceTile to "#ffffff"),
                    "panel" to (palette.surfacePanel to "#e8f2e9"),
                    "lineSubtle" to (palette.lineSubtle to "#d6e2d8"),
                    "lineStrong" to (palette.lineStrong to "#bac9bc"),
                    "linePill" to (palette.linePill to "#d2ded4"),
                    "textPrimary" to (palette.textPrimary to "#151b16"),
                    "textSecondary" to (palette.textSecondary to "#404941"),
                    "textMuted" to (palette.textMuted to "#5d685e"),
                    "accent" to (palette.accent to "#008e37"),
                    "accentSoft" to (palette.accentSoft to "#daecdc"),
                    "link" to (palette.link to "#00763a"),
                    "danger" to (palette.danger to "#9f4d48"),
                    "warning" to (palette.warning to "#865725"),
                    "success" to (palette.success to "#397247"),
                    "mention" to (palette.mention to "#de3b3d"),
                    "highlightMention" to (palette.highlightMention to "#fce9cf"),
                    "presenceOnline" to (palette.presenceOnline to "#009040"),
                    "presenceAway" to (palette.presenceAway to "#a17500"),
                )
            },
        )

    private fun LinearColour.srgb8(): List<Int> =
        listOf(r, g, b).map { (srgbEncode(it) * 255f).roundToInt() }

    private fun hex8(hex: String): List<Int> =
        listOf(1, 3, 5).map { hex.substring(it, it + 2).toInt(16) }

    @Test
    fun the_palette_matches_the_desktop_module() {
        for (golden in goldens) {
            val palette = Palette.of(golden.spec)
            for ((token, value) in golden.tokens(palette)) {
                val (colour, expected) = value
                val got = colour.srgb8()
                val want = hex8(expected)
                val close = got.zip(want).all { (a, b) -> abs(a - b) <= 1 }
                assertTrue("${golden.name} $token: $got, desktop $want", close)
            }
        }
    }
}
