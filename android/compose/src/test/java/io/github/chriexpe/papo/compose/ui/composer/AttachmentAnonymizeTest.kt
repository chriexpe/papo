package io.github.chriexpe.papo.compose.ui.composer

import com.papo.sdk.generated.FfiAnonymize
import org.junit.Assert.assertEquals
import org.junit.Test

class AttachmentAnonymizeTest {
    @Test
    fun aHiddenSwitchKeepsTheFilesAnonymizationWhateverElseIsApplied() {
        for (current in FfiAnonymize.entries) {
            assertEquals(current, appliedAnonymize(false, false, current))
            assertEquals(current, appliedAnonymize(false, true, current))
        }
    }

    @Test
    fun theShownSwitchTurnsCleaningOffOrOn() {
        assertEquals(
            FfiAnonymize.OFF,
            appliedAnonymize(true, false, FfiAnonymize.WHERE_SUPPORTED),
        )
        assertEquals(
            FfiAnonymize.WHERE_SUPPORTED,
            appliedAnonymize(true, true, FfiAnonymize.OFF),
        )
    }

    @Test
    fun turnedOnAStricterChoiceStays() {
        assertEquals(FfiAnonymize.REQUIRED, appliedAnonymize(true, true, FfiAnonymize.REQUIRED))
    }
}
