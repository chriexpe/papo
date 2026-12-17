// The portrait tile and the address line (papo-link-cards-design §4.8, §2.1), from fixtures shaped
// like the server's cards: the card is as tall as its tile, a narrow column stacks it, and the
// address line names the real host. Keeps light and dark renders in the app's external files
// (`renders/`) for review.
package io.github.chriexpe.papo.compose.ui.media

import android.graphics.Bitmap
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.test.platform.app.InstrumentationRegistry
import com.papo.sdk.generated.FfiCardAddress
import com.papo.sdk.generated.FfiCardLinkSetting
import com.papo.sdk.generated.FfiLinkCardView
import com.papo.sdk.generated.FfiMediaBox
import com.papo.sdk.generated.FfiMediaFit
import io.github.chriexpe.papo.compose.design.Theme
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.ClientPreferences
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.ThemeChoice
import io.github.chriexpe.papo.compose.ui.theme.setThemeChoice
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class PortraitCardRenders {
    @get:Rule val compose = createComposeRule()

    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    /** The tile the SDK gives a 9 : 16 picture at 135 wide. */
    private val tile = FfiMediaBox(135f, 240f, FfiMediaFit.FILL)

    private val address =
        CardAddressLine(
            FfiCardAddress(
                "fixvx.com",
                "/someone/status/1234567890123456789",
                "https://fixvx.com/someone/status/1234567890123456789",
            ),
            onActions = {},
        )

    @androidx.compose.runtime.Composable
    private fun Portrait(card: FfiLinkCardView, width: Dp, line: CardAddressLine? = null) {
        val preview = CardPreview(rule = card::canPreview, open = {})
        CompositionLocalProvider(LocalCardAddress provides line, LocalMediaViewer provides {}) {
            Box(Modifier.width(width)) {
                PortraitCard(card, tile, { null }, preview, onActions = {})
            }
        }
    }

    @Test
    fun aPortraitCardIsAsTallAsItsTile() {
        AppLanguage.update(context)
        val card = portraitPost(LONG_TEXT)
        compose.setContent { PapoTheme(ClientPreferences()) { Portrait(card, 400.dp) } }
        compose.waitForIdle()
        val bounds = compose.onNodeWithTag("link-card-${card.embedId}").getUnclippedBoundsInRoot()
        assertEquals(240f, (bounds.bottom - bounds.top).value, 1f)
        val tileBounds =
            compose
                .onNodeWithTag("card-tile-${card.embedId}", useUnmergedTree = true)
                .getUnclippedBoundsInRoot()
        assertEquals(135f, (tileBounds.right - tileBounds.left).value, 1f)
    }

    @Test
    fun aNarrowColumnStacksTheCard() {
        AppLanguage.update(context)
        val card = portraitPost("A short post.")
        // 260 less the inset, the tile and the gap leaves under 120 beside it.
        compose.setContent { PapoTheme(ClientPreferences()) { Portrait(card, 260.dp) } }
        compose.waitForIdle()
        val bounds = compose.onNodeWithTag("link-card-${card.embedId}").getUnclippedBoundsInRoot()
        assertTrue("stacked under the tile", (bounds.bottom - bounds.top).value > 260f)
    }

    @Test
    fun theAddressLineNamesTheRealHost() {
        AppLanguage.update(context)
        val card = portraitPost("A short post.")
        compose.setContent { PapoTheme(ClientPreferences()) { Portrait(card, 400.dp, address) } }
        compose.waitForIdle()
        compose.onNodeWithTag("card-address").assertExists()
        val bounds = compose.onNodeWithTag("link-card-${card.embedId}").getUnclippedBoundsInRoot()
        // The tile, then the address line (22, with the parts' gap) under it.
        assertEquals(240f + 4f + 22f, (bounds.bottom - bounds.top).value, 1f)
    }

    @Test
    fun rendersTheTileInLightAndDark() {
        AppLanguage.update(context)
        var theme by mutableStateOf(Theme.Graphite)
        compose.setContent {
            val preferences =
                remember(theme) {
                    ClientPreferences().apply { setThemeChoice(ThemeChoice.Fixed(theme)) }
                }
            PapoTheme(preferences) {
                androidx.compose.foundation.layout.Column {
                    Portrait(portraitPost(LONG_TEXT), 380.dp, address)
                    Portrait(portraitPost("A short post."), 380.dp)
                }
            }
        }
        for (shown in listOf(Theme.Light, Theme.Graphite)) {
            compose.runOnIdle { theme = shown }
            compose.waitForIdle()
            save("portrait-${shown.name.lowercase()}")
        }
    }

    @Test
    fun rendersTheSettingsExampleUnderEachPosition() {
        AppLanguage.update(context)
        var setting by mutableStateOf(FfiCardLinkSetting.IN_CARD)
        compose.setContent {
            val light = remember {
                ClientPreferences().apply { setThemeChoice(ThemeChoice.Fixed(Theme.Light)) }
            }
            PapoTheme(light) {
                Box(Modifier.width(360.dp)) {
                    io.github.chriexpe.papo.compose.ui.settings.CardLinksExample(setting)
                }
            }
        }
        for (position in FfiCardLinkSetting.entries) {
            compose.runOnIdle { setting = position }
            compose.waitForIdle()
            save("card-links-${position.name.lowercase()}")
        }
    }

    private fun save(name: String) {
        val bitmap = compose.onRoot().captureToImage().asAndroidBitmap()
        val folder = File(context.getExternalFilesDir(null), "renders").apply { mkdirs() }
        File(folder, "$name.png").outputStream().use {
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
        }
    }
}
