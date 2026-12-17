package io.github.chriexpe.papo.compose.design

import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The contrast floors of `docs/design.md` §4 for every palette the settings can make, as the
 * desktop's sweep measures them: each theme and accent, every 5° of background hue, the tint from
 * none to full, with a second colour so the tab screens' gradient is measured too. The highlight
 * hues take every hue of the sweep.
 */
class PaletteFloorsTest {
    private data class Case(val theme: Theme, val accent: Accent, val hue: Int, val tint: Float)

    private val sweep: List<Pair<Case, Palette>> by lazy {
        Theme.entries.flatMap { theme ->
            Accent.entries.flatMap { accent ->
                (0 until 360 step 5).flatMap { hue ->
                    listOf(0f, 0.5f, 1f).map { tint ->
                        val background =
                            Background(
                                listOf(
                                    BackgroundColour(hue.toFloat(), tint),
                                    BackgroundColour(hue + 180f, 1f),
                                ),
                                strength = 1f,
                            )
                        val spec =
                            PaletteSpec(
                                theme,
                                accent,
                                background,
                                mentionHue = hue.toFloat(),
                                roleMentionHue = (hue + 120f) % 360f,
                                replyHue = (hue + 240f) % 360f,
                            )
                        Case(theme, accent, hue, tint) to Palette.of(spec)
                    }
                }
            }
        }
    }

    private fun Palette.textSurfaces() =
        listOf(
            surfaceContent to "content",
            surfacePill to "pill",
            surfaceSidebar to "sidebar",
            surfaceHover to "hover",
            surfaceSelected to "selected",
            surfacePillHover to "pill hover",
            surfacePillSelected to "pill selected",
            surfaceCode to "code and well",
            surfaceTile to "settings tile",
            surfacePanel to "settings panel and row sheet",
            highlightMention to "mention highlight",
            highlightRoleMention to "role mention highlight",
            highlightReply to "reply highlight",
            dangerWash to "danger wash",
        ) + chromeFill.stops.map { it to "tab screen gradient" }

    @Test
    fun text_meets_its_contrast_floor_on_every_surface_it_sits_on() {
        for ((case, palette) in sweep) {
            for ((surface, name) in palette.textSurfaces()) {
                val primary = contrast(palette.textPrimary, surface)
                val secondary = contrast(palette.textSecondary, surface)
                val muted = contrast(palette.textMuted, surface)
                assertTrue("$case text.primary on $name: $primary", primary >= 13f)
                assertTrue("$case text.secondary on $name: $secondary", secondary >= 7f)
                assertTrue("$case text.muted on $name: $muted", muted >= 4.5f)
            }
        }
    }

    @Test
    fun links_and_feedback_read_on_the_conversation() {
        for ((case, palette) in sweep) {
            for ((colour, name) in
                listOf(
                    palette.link to "link",
                    palette.danger to "danger",
                    palette.warning to "warning",
                    palette.success to "success",
                )) {
                val ratio = contrast(colour, palette.surfaceContent)
                assertTrue("$case $name on content: $ratio", ratio >= 4.5f)
            }
        }
    }

    @Test
    fun links_read_on_every_surface_a_link_sits_on() {
        for ((case, palette) in sweep) {
            for (surface in
                listOf(
                    palette.surfaceContent,
                    palette.surfacePill,
                    palette.surfaceSidebar,
                    palette.surfaceSelected,
                    palette.accentSoft,
                    palette.highlightMention,
                    palette.highlightReply,
                )) {
                val ratio = contrast(palette.link, surface)
                assertTrue("$case link: $ratio", ratio >= 4.5f)
            }
        }
    }

    @Test
    fun the_focus_ring_and_the_talking_ring_stand_out() {
        for ((case, palette) in sweep) {
            for (surface in
                listOf(palette.surfaceContent, palette.surfacePill, palette.surfaceSidebar)) {
                assertTrue("$case focus", contrast(palette.focusRing, surface) >= 3f)
                assertTrue("$case speaking", contrast(palette.callSpeaking, surface) >= 3f)
            }
        }
    }

    @Test
    fun text_on_the_accent_is_whichever_of_black_and_white_reads_better() {
        for ((case, palette) in sweep) {
            val other =
                if (palette.accentOn == LinearColour.BLACK) LinearColour.WHITE
                else LinearColour.BLACK
            assertTrue(
                "$case",
                contrast(palette.accentOn, palette.accent) >= contrast(other, palette.accent),
            )
        }
    }

    @Test
    fun with_no_background_colour_the_neutrals_are_grey() {
        for (theme in Theme.entries) {
            val palette = Palette.of(PaletteSpec(theme, background = Background(emptyList(), 1f)))
            for (grey in listOf(palette.surfaceContent, palette.surfacePill, palette.textPrimary)) {
                assertTrue("$theme $grey", grey.toOklch().chroma < 1e-3f)
            }
        }
    }
}
