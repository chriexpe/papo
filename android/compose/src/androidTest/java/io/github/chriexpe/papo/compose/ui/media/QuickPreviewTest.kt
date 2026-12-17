// Checks the pixels behind actions, since the tile and the default sheet share one colour.
package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.material3.Text
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.test.platform.app.InstrumentationRegistry
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.Theme
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.ClientPreferences
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.ThemeChoice
import io.github.chriexpe.papo.compose.ui.theme.setThemeChoice
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class QuickPreviewTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun actionsHaveVisiblePanelGapsInEveryTheme() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        AppLanguage.update(context)
        val theme = mutableStateOf(Theme.Graphite)
        compose.setContent {
            val preferences =
                remember(theme.value) {
                    ClientPreferences().apply { setThemeChoice(ThemeChoice.Fixed(theme.value)) }
                }
            PapoTheme(preferences) {
                QuickPreviewSheet("X", "x.com", "Preview", "Text", "https://x.com", {}) {
                    Text("Preview")
                }
            }
        }
        for (choice in Theme.entries) {
            compose.runOnIdle { theme.value = choice }
            compose.waitForIdle()
            val header = compose.onNodeWithTag("quick-preview")
            val left = header.fetchSemanticsNode().boundsInRoot.left
            val actions =
                listOf(R.string.copy_text, R.string.copy_link, R.string.open_in_browser)
                    .map {
                        compose
                            .onNodeWithContentDescription(ui(it))
                            .fetchSemanticsNode()
                            .boundsInRoot
                    }
                    .sortedBy { it.left }
            val image = header.captureToImage()
            val pixels = image.toPixelMap()
            val y = pixels.height / 2
            val panel = pixels[0, 0]
            for (action in actions) {
                val x = (action.left - left + action.width / 6).toInt()
                assertNotEquals("$choice action blends into sheet", panel, pixels[x, y])
            }
            actions.zipWithNext { before, after ->
                assertTrue(before.right < after.left)
                val x = ((before.right + after.left) / 2 - left).toInt()
                assertEquals("$choice gap", panel, pixels[x, y])
            }
        }
    }
}
