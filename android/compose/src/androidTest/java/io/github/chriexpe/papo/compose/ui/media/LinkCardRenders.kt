// Renders every kind of link card, Read more and Quick Preview in a light and a dark theme, from
// fixtures shaped like the server's cards (`LinkCardFixtures`), and keeps each screen as a PNG in
// the app's external files (`renders/`) for review. Also checks the two promises the row makes:
// Read more shows only when there is more, and a card's height is final at its first layout.
package io.github.chriexpe.papo.compose.ui.media

import android.graphics.Bitmap
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.test.platform.app.InstrumentationRegistry
import com.papo.sdk.generated.FfiCardField
import com.papo.sdk.generated.FfiLinkCard
import com.papo.sdk.generated.FfiLinkPreview
import com.papo.sdk.generated.FfiMessage
import com.papo.sdk.generated.NoHandle
import io.github.chriexpe.papo.compose.design.Theme
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.ClientPreferences
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.ThemeChoice
import io.github.chriexpe.papo.compose.ui.theme.setThemeChoice
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class LinkCardRenders {
    @get:Rule val compose = createComposeRule()

    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    @Test
    fun rendersEveryKindAndThePreviewInLightAndDark() {
        AppLanguage.update(context)
        var screen by mutableStateOf(RenderScreen.Posts)
        var theme by mutableStateOf(Theme.Graphite)
        compose.setContent {
            val preferences =
                remember(theme) {
                    ClientPreferences().apply { setThemeChoice(ThemeChoice.Fixed(theme)) }
                }
            PapoTheme(preferences) { Render(screen) }
        }
        for (shown in listOf(Theme.Light, Theme.Graphite)) {
            for (each in RenderScreen.entries) {
                compose.runOnIdle {
                    theme = shown
                    screen = each
                }
                compose.waitForIdle()
                if (each.name.startsWith("Preview")) awaitSheetSettled()
                save(
                    "${each.name.lowercase()}-${shown.name.lowercase()}",
                    sheet = each.name.startsWith("Preview"),
                )
            }
        }
    }

    @Test
    fun readMoreShowsOnlyWhenTheTextIsCut() {
        AppLanguage.update(context)
        compose.setContent {
            PapoTheme(ClientPreferences()) {
                Column {
                    FixtureCard(post(text = "Short and whole.", pictures = 0))
                    FixtureCard(post(text = LONG_TEXT, pictures = 0))
                }
            }
        }
        val shown = compose.onAllNodes(hasText("Read more")).fetchSemanticsNodes().size
        assertEquals(1, shown)
    }

    @Test
    fun previewFollowsTheSameEmbedAcrossEditsAndClosesOnRemoval() {
        fun message(vararg ids: String) =
            object : FfiMessage(NoHandle) {
                override fun linkPreviews() = ids.map { id ->
                    FfiLinkPreview.Card(
                        object : FfiLinkCard(NoHandle) {
                            override fun snapshot() = pageImage.copy(embedId = id)
                        }
                    )
                }
            }
        val previews = CardPreviews()
        var source by mutableStateOf<FfiMessage?>(message("a", "b"))
        var current: FfiLinkCard? = null
        previews.show("message", "b")
        compose.setContent {
            current = previews.currentCard { id -> source.takeIf { id == "message" } }
        }
        val first = compose.runOnIdle { requireNotNull(current) }
        compose.runOnIdle { source = message("b", "a") }
        compose.runOnIdle {
            assertEquals("b", current?.snapshot()?.embedId)
            check(first !== current)
            source = message("a")
        }
        compose.runOnIdle {
            assertEquals(null, previews.open)
            assertEquals(null, current)
            previews.show("message", "a")
        }
        compose.runOnIdle {
            assertEquals("a", current?.snapshot()?.embedId)
            source = null
        }
        compose.runOnIdle { assertEquals(null, previews.open) }
    }

    @Test
    fun clippedFieldsOfferTheReaderAndShowTheTruncationNotice() {
        AppLanguage.update(context)
        val post = post(text = "Short", pictures = 0)
        val card =
            post.copy(
                fields = listOf(FfiCardField("Author", "First\nSecond\nLast line")),
                details = post.details.copy(truncated = true),
            )
        var showing by mutableStateOf(false)
        compose.setContent {
            PapoTheme(ClientPreferences()) {
                if (!showing) FixtureCard(card)
                else
                    QuickPreview(card, copyText = null, media = { null }, lead = {}, onDismiss = {})
            }
        }
        assertEquals(1, compose.onAllNodes(hasText("Read more")).fetchSemanticsNodes().size)
        compose.runOnIdle { showing = true }
        awaitSheetSettled()
        compose.onNode(hasText("Last line", substring = true)).assertExists()
        compose.onNode(hasText("Preview shortened.", substring = true)).assertExists()
    }

    @Test
    fun previewCopiesTextAndLinkAndDismissesOnBack() {
        AppLanguage.update(context)
        var showing by mutableStateOf(true)
        compose.setContent {
            PapoTheme(ClientPreferences()) {
                if (showing) {
                    QuickPreview(
                        pageImage,
                        copyText = pageImage.description,
                        media = { null },
                        lead = {},
                        onDismiss = { showing = false },
                    )
                }
            }
        }
        awaitSheetSettled()
        val clipboard = context.getSystemService(android.content.ClipboardManager::class.java)
        compose.onNodeWithContentDescription("Copy text").performClick()
        compose.runOnIdle {
            assertEquals(
                pageImage.description,
                clipboard.primaryClip?.getItemAt(0)?.text.toString(),
            )
        }
        compose.onNodeWithContentDescription("Copy link").performClick()
        compose.runOnIdle {
            assertEquals(
                pageImage.page?.address,
                clipboard.primaryClip?.getItemAt(0)?.text.toString(),
            )
        }
        androidx.test.espresso.Espresso.pressBack()
        compose.waitUntil(timeoutMillis = 5_000) { !showing }
    }

    @Test
    fun aCardsHeightIsFinalAtItsFirstLayout() {
        AppLanguage.update(context)
        val heights = mutableListOf<Int>()
        compose.setContent {
            PapoTheme(ClientPreferences()) {
                Box(Modifier.onSizeChanged { heights += it.height }) {
                    FixtureCard(post(text = LONG_TEXT, pictures = 3))
                }
            }
        }
        compose.waitForIdle()
        // Long enough for anything that would move it after the first frame.
        compose.mainClock.advanceTimeBy(1_000)
        compose.waitForIdle()
        assertEquals("heights seen: $heights", 1, heights.distinct().size)
    }

    /** Waits until the preview sheet has stopped moving: its top is where it was a frame ago. */
    private fun awaitSheetSettled() {
        var last = Float.NaN
        compose.waitUntil(timeoutMillis = 5_000) {
            val top = compose.onNodeWithTag("quick-preview").fetchSemanticsNode().positionInRoot.y
            (top == last).also { last = top }
        }
    }

    /**
     * Keeps the screen as [name].png. The content alone is drawn from the composition itself; a
     * [sheet] lives in a window of its own, so the screen is taken once the sheet stopped moving.
     */
    private fun save(name: String, sheet: Boolean) {
        val bitmap =
            if (sheet) {
                InstrumentationRegistry.getInstrumentation().waitForIdleSync()
                InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
            } else compose.onRoot().captureToImage().asAndroidBitmap()
        val folder = File(context.getExternalFilesDir(null), "renders").apply { mkdirs() }
        File(folder, "$name.png").outputStream().use {
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)
        }
    }
}
