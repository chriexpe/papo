package io.github.chriexpe.papo.compose.ui.conversation

import com.papo.sdk.generated.FfiHistoryCursor
import com.papo.sdk.generated.FfiTimelineArrivals
import com.papo.sdk.generated.FfiTimelineCatchUp
import org.junit.Assert.assertEquals
import org.junit.Test

class UnreadHalosTest {
    private val ids = (0..19).map { "m-$it" }

    private fun halos(
        oldestVisible: Int?,
        newestVisible: Int?,
        unreadStartId: String? = null,
        catchUp: FfiTimelineCatchUp? = null,
        catchUpEnabled: Boolean = true,
        arrivals: FfiTimelineArrivals? = null,
        live: Boolean = true,
        olderExhausted: Boolean = false,
        newerExhausted: Boolean = true,
        rowIds: List<String?> = ids,
        gapIndices: Set<Int> = emptySet(),
    ): UnreadHaloState =
        computeUnreadHalos(
            rowCount = rowIds.size,
            messageIdAt = { rowIds[it] },
            isGapAt = { it in gapIndices },
            oldestVisibleChrono = oldestVisible,
            newestVisibleChrono = newestVisible,
            unreadStartId = unreadStartId,
            catchUp = catchUp,
            catchUpEnabled = catchUpEnabled,
            arrivals = arrivals,
            live = live,
            olderExhausted = olderExhausted,
            newerExhausted = newerExhausted,
        )

    @Test
    fun noUnreadStateProducesNoHalos() {
        assertEquals(UnreadHaloState(top = false, bottom = false), halos(10, 19))
    }

    @Test
    fun arrivalsBelowViewportShowOnlyBottomHalo() {
        val arrivals =
            FfiTimelineArrivals(
                count = 3uL,
                oldestUnseen = FfiHistoryCursor(createdAt = "2026-12-15T00:00:17Z", id = "m-17"),
                liveHead = FfiHistoryCursor(createdAt = "2026-12-15T00:00:19Z", id = "m-19"),
            )
        assertEquals(
            UnreadHaloState(top = false, bottom = true),
            halos(oldestVisible = 5, newestVisible = 14, arrivals = arrivals),
        )
        // Once scrolled down to expose liveHead, bottom halo clears.
        assertEquals(
            UnreadHaloState(top = false, bottom = false),
            halos(oldestVisible = 12, newestVisible = 19, arrivals = arrivals),
        )
    }

    @Test
    fun unreadStartAboveOrBelowViewportTriggersCorrespondingHalos() {
        // Unread begins at m-10; viewing m-0..m-8 -> unread below.
        assertEquals(
            UnreadHaloState(top = false, bottom = true),
            halos(oldestVisible = 0, newestVisible = 8, unreadStartId = "m-10"),
        )
        // Viewing m-12..m-15 -> unread both above (m-10..m-11) and below (m-16..m-19).
        assertEquals(
            UnreadHaloState(top = true, bottom = true),
            halos(oldestVisible = 12, newestVisible = 15, unreadStartId = "m-10"),
        )
        // Viewing m-12..m-19 -> unread only above.
        assertEquals(
            UnreadHaloState(top = true, bottom = false),
            halos(oldestVisible = 12, newestVisible = 19, unreadStartId = "m-10"),
        )
    }

    @Test
    fun catchUpBlockSupportsSimultaneousAndIndependentHalos() {
        val catchUp =
            FfiTimelineCatchUp(
                startAfterId = "m-3",
                startTargetId = "m-4",
                endBeforeId = "m-15",
                needsHistory = false,
                seeking = false,
            )
        // At bottom (m-15..m-19): catch-up is strictly above -> top only.
        assertEquals(
            UnreadHaloState(top = true, bottom = false),
            halos(oldestVisible = 15, newestVisible = 19, catchUp = catchUp),
        )
        // Inside middle of catch-up (m-8..m-11): unread catch-up both above and below -> both!
        assertEquals(
            UnreadHaloState(top = true, bottom = true),
            halos(oldestVisible = 8, newestVisible = 11, catchUp = catchUp),
        )
        // Scrolled to start of catch-up (m-4..m-9): nothing above, unread below -> bottom only.
        assertEquals(
            UnreadHaloState(top = false, bottom = true),
            halos(oldestVisible = 4, newestVisible = 9, catchUp = catchUp),
        )
        // Entire catch-up visible (m-4..m-14): both clear.
        assertEquals(
            UnreadHaloState(top = false, bottom = false),
            halos(oldestVisible = 4, newestVisible = 14, catchUp = catchUp),
        )
    }

    @Test
    fun catchUpDisabledSuppressesCatchUpHalosWhileKeepingArrivals() {
        val catchUp =
            FfiTimelineCatchUp(
                startAfterId = "m-3",
                startTargetId = "m-4",
                endBeforeId = "m-15",
                needsHistory = false,
                seeking = false,
            )
        assertEquals(
            UnreadHaloState(top = false, bottom = false),
            halos(
                oldestVisible = 15,
                newestVisible = 19,
                catchUp = catchUp,
                catchUpEnabled = false,
            ),
        )
    }

    @Test
    fun unloadedCatchUpHistoryKeepsTopHaloActive() {
        val catchUp =
            FfiTimelineCatchUp(
                startAfterId = null,
                startTargetId = null,
                endBeforeId = "m-15",
                needsHistory = true,
                seeking = false,
            )
        assertEquals(
            UnreadHaloState(top = true, bottom = false),
            halos(oldestVisible = 0, newestVisible = 19, catchUp = catchUp),
        )
    }

    @Test
    fun dateSeparatorAloneDoesNotTriggerFalseHalo() {
        // Row 14 is a date separator (null messageId, not a gap) right before endBeforeId (m-15).
        val rowIds = (0..19).map { if (it == 14) null else "m-$it" }
        val catchUp =
            FfiTimelineCatchUp(
                startAfterId = "m-3",
                startTargetId = "m-4",
                endBeforeId = "m-15",
                needsHistory = false,
                seeking = false,
            )
        // Visible m-4..m-13: row 14 is only a date header, so bottom halo should be false.
        assertEquals(
            UnreadHaloState(top = false, bottom = false),
            halos(oldestVisible = 4, newestVisible = 13, catchUp = catchUp, rowIds = rowIds),
        )
        // If row 14 is an unknown Gap instead of a date separator, unknown history MUST keep halo
        // on.
        assertEquals(
            UnreadHaloState(top = false, bottom = true),
            halos(
                oldestVisible = 4,
                newestVisible = 13,
                catchUp = catchUp,
                rowIds = rowIds,
                gapIndices = setOf(14),
            ),
        )
    }
}
