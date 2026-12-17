package io.github.chriexpe.papo.compose.session

import com.papo.sdk.generated.FfiLinkDisplay
import org.junit.Assert.assertEquals
import org.junit.Test

class CardLinksTest {
    @Test
    fun missingAndUnrecognizedModesUseTheCard() {
        assertEquals(FfiLinkDisplay.IN_CARD, ClientPreferences().cardLinks)
        val prefs = ClientPreferences(initial = mapOf("card-links" to "unknown"))
        assertEquals(FfiLinkDisplay.IN_CARD, prefs.cardLinks)
    }

    @Test
    fun eachChoiceIsAppliedAndRestoredOnThisDevice() {
        val prefs = ClientPreferences()
        FfiLinkDisplay.entries.forEach { mode ->
            prefs.cardLinks = mode
            assertEquals(mode, prefs.cardLinks)
            val restored = ClientPreferences(initial = mapOf("card-links" to mode.name))
            assertEquals(mode, restored.cardLinks)
        }
    }
}
