// Synthetic card layout with no network, media fetch or real message.
package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import androidx.test.platform.app.InstrumentationRegistry
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiLinkDisplay
import dev.chrisbanes.haze.HazeState
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.ClientPreferences
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.settings.CardLinkSample
import io.github.chriexpe.papo.compose.ui.settings.CardLinkSheet
import io.github.chriexpe.papo.compose.ui.settings.SettingsPage
import io.github.chriexpe.papo.compose.ui.settings.labelId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test

class LinkCardTest {
    @get:Rule val compose = createComposeRule()
    private val prefs = ClientPreferences()

    @Before
    fun resources() {
        AppLanguage.update(InstrumentationRegistry.getInstrumentation().targetContext)
    }

    @Test
    fun aPortraitKeepsItsHeightAndStacksOnlyWhenTheColumnIsNarrow() {
        val width = mutableStateOf(320.dp)
        val video = mutableStateOf(false)
        val caption = ui(R.string.card_link_sample_title)
        val description = mutableStateOf<String?>(caption)
        val title = mutableStateOf<String?>(null)
        var played = false
        var playerStarts = 0
        compose.setContent {
            PapoTheme(prefs) {
                Box(Modifier.width(width.value)) {
                    val card =
                        fixtureCard(
                                FfiCardKind.GENERIC,
                                "photos.example",
                                null,
                                title = title.value,
                                description = description.value,
                            )
                            .copy(embedId = "sample", page = null)
                    val placement =
                        CardPlacement(portraitBounds) {
                            if (video.value) {
                                CardPlayerFrame("sample", true, 100, 150) {
                                    DisposableEffect(Unit) {
                                        playerStarts++
                                        onDispose {}
                                    }
                                    PosterPlayDisc("Sample") { played = true }
                                }
                            }
                        }
                    LinkCardLayout(card, placement = placement) {}
                }
            }
        }
        fun bounds(tag: String) =
            compose.onNodeWithTag(tag, useUnmergedTree = true).fetchSemanticsNode().boundsInRoot
        fun words() =
            compose
                .onNodeWithText(caption, useUnmergedTree = true)
                .fetchSemanticsNode()
                .boundsInRoot
        val tile = bounds("embed-sample")
        assertTrue(words().left > tile.right)
        assertEquals(tile.height, bounds("link-card-sample").height, 1f)
        compose.runOnIdle { description.value = null }
        assertEquals(tile.height, bounds("link-card-sample").height, 1f)
        compose.runOnIdle {
            video.value = true
            description.value = caption
        }
        val player = bounds("embed-sample")
        assertEquals(tile.width, player.width, 1f)
        assertEquals(tile.height, player.height, 1f)
        assertTrue(words().left > player.right)
        compose.onNodeWithContentDescription(ui(R.string.play_named, "Sample")).performClick()
        compose.runOnIdle {
            assertTrue(played)
            title.value = "Long headline ".repeat(8)
        }
        assertTrue(words().top > bounds("embed-sample").bottom)
        compose.runOnIdle {
            title.value = null
            width.value = 250.dp
        }
        assertTrue(words().top > bounds("embed-sample").bottom)
        compose.runOnIdle { width.value = 320.dp }
        assertTrue(words().left > bounds("embed-sample").right)
        compose.runOnIdle { assertEquals(1, playerStarts) }
    }

    @Test
    fun allThreeSettingsUpdateThePinnedExample() {
        compose.setContent {
            CompositionLocalProvider(
                LocalClientPreferences provides prefs,
                LocalHaze provides remember { HazeState() },
            ) {
                PapoTheme(prefs) {
                    SettingsPage(
                        ui(R.string.conversations),
                        {},
                        scope = ui(R.string.scope_device),
                        // Keep the example at phone width even on a tablet so Whole wraps.
                        preview = {
                            Box(Modifier.width(360.dp)) { CardLinkSample(prefs.cardLinks) }
                        },
                        sheetOpen = true,
                    ) {
                        CardLinkSheet(it) {}
                    }
                }
            }
        }
        fun link() = compose.onNodeWithText("https://", substring = true, useUnmergedTree = true)
        link().assertDoesNotExist()
        var whole = 0f
        for (mode in FfiLinkDisplay.entries) {
            compose.onNodeWithText(ui(mode.labelId)).performClick()
            compose.runOnIdle { assertEquals(mode, prefs.cardLinks) }
            compose.onNodeWithTag("embed-sample", useUnmergedTree = true).assertExists()
            compose
                .onNodeWithText(ui(R.string.card_link_sample_description), useUnmergedTree = true)
                .assertExists()
            val address = compose.onNodeWithText("photos.example", useUnmergedTree = true)
            if (mode == FfiLinkDisplay.IN_CARD) address.assertExists()
            else address.assertDoesNotExist()
            when (mode) {
                FfiLinkDisplay.WHOLE -> whole = link().fetchSemanticsNode().boundsInRoot.height
                FfiLinkDisplay.ONE_LINE ->
                    assertTrue(link().fetchSemanticsNode().boundsInRoot.height < whole)
                FfiLinkDisplay.IN_CARD -> link().assertDoesNotExist()
            }
        }
    }
}
