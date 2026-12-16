package io.github.chriexpe.papo.compose.ui.conversation

import com.papo.sdk.generated.FfiTimelineCatchUp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UnreadHalosTest {
    private val ids = (0..59).map { "m-$it" }

    private fun halos(
        oldestVisible: Int?,
        newestVisible: Int?,
        catchUp: FfiTimelineCatchUp? = null,
        catchUpEnabled: Boolean = true,
        olderExhausted: Boolean = false,
        rowIds: List<String?> = ids,
        gapIndices: Set<Int> = emptySet(),
    ): UnreadHaloState =
        computeUnreadHalos(
            rowCount = rowIds.size,
            messageIdAt = { rowIds[it] },
            isGapAt = { it in gapIndices },
            oldestVisibleChrono = oldestVisible,
            newestVisibleChrono = newestVisible,
            catchUp = catchUp,
            catchUpEnabled = catchUpEnabled,
            olderExhausted = olderExhausted,
        )

    @Test
    fun noCatchUpOrDisabledProducesNoHalos() {
        assertEquals(UnreadHaloState(0f, 0f, null), halos(50, 59))
        val catchUp =
            FfiTimelineCatchUp(
                startAfterId = "m-39",
                startTargetId = "m-40",
                endBeforeId = "m-50",
                needsHistory = false,
                seeking = false,
            )
        assertEquals(
            UnreadHaloState(0f, 0f, null),
            halos(
                oldestVisible = 50,
                newestVisible = 57,
                catchUp = catchUp,
                catchUpEnabled = false,
            ),
        )
    }

    @Test
    fun distantCatchUpBlockStaysQuietAndRampsInWhenNear() {
        // Catch-up covers m-10..m-19 (10 messages, endBefore = m-20).
        val catchUp =
            FfiTimelineCatchUp(
                startAfterId = "m-9",
                startTargetId = "m-10",
                endBeforeId = "m-20",
                needsHistory = false,
                seeking = false,
            )
        // Far below (viewing m-45..m-52, 25 rows away from m-19): completely quiet!
        val farBelow = halos(oldestVisible = 45, newestVisible = 52, catchUp = catchUp)
        assertEquals(0f, farBelow.top, 0.0001f)
        assertEquals(0f, farBelow.bottom, 0.0001f)
        assertEquals(10, farBelow.remainingCatchUp)

        // Entering proximity window (viewing m-28..m-35, gapRows = 8 <= 10): soft glow.
        val approaching = halos(oldestVisible = 28, newestVisible = 35, catchUp = catchUp)
        assertTrue("Expected soft top glow when approaching", approaching.top in 0.01f..0.5f)
        assertEquals(0f, approaching.bottom, 0.0001f)

        // Closer (viewing m-23..m-30, gapRows = 3): stronger glow than approaching.
        val closer = halos(oldestVisible = 23, newestVisible = 30, catchUp = catchUp)
        assertTrue("Expected stronger glow closer to boundary", closer.top > approaching.top)
        assertTrue(closer.top < 1f)

        // Immediately adjacent (viewing m-20..m-27, m-19 is right off top edge, gapRows = 0): full
        // glow.
        val adjacent = halos(oldestVisible = 20, newestVisible = 27, catchUp = catchUp)
        assertEquals(1f, adjacent.top, 0.0001f)
        assertEquals(0f, adjacent.bottom, 0.0001f)
    }

    @Test
    fun catchUpBlockSupportsSimultaneousAndIndependentHalos() {
        val catchUp =
            FfiTimelineCatchUp(
                startAfterId = "m-9",
                startTargetId = "m-10",
                endBeforeId = "m-30",
                needsHistory = false,
                seeking = false,
            )
        // Inside middle of catch-up (m-16..m-21): unread immediately above (m-15) and below (m-22).
        val inside = halos(oldestVisible = 16, newestVisible = 21, catchUp = catchUp)
        assertEquals(1f, inside.top, 0.0001f)
        assertEquals(1f, inside.bottom, 0.0001f)
        assertEquals(20, inside.remainingCatchUp)

        // Scrolled to start of catch-up (m-10..m-15): nothing above, unread immediately below.
        val atStart = halos(oldestVisible = 10, newestVisible = 15, catchUp = catchUp)
        assertEquals(0f, atStart.top, 0.0001f)
        assertEquals(1f, atStart.bottom, 0.0001f)

        // Far above catch-up (m-0..m-4, m-10 is 5 rows below -> approaching bottom).
        val aboveNear = halos(oldestVisible = 0, newestVisible = 4, catchUp = catchUp)
        assertEquals(0f, aboveNear.top, 0.0001f)
        assertTrue(
            "Expected bottom glow when approaching from above",
            aboveNear.bottom in 0.05f..0.95f,
        )
    }

    @Test
    fun unloadedHistoryOrInteriorGapDoesNotFabricateRemainingCount() {
        val needsHistoryCatchUp =
            FfiTimelineCatchUp(
                startAfterId = null,
                startTargetId = null,
                endBeforeId = "m-15",
                needsHistory = true,
                seeking = false,
            )
        // Near top edge (viewing m-0..m-7): top halo glows, remainingCatchUp is null (unloaded).
        val nearUnloaded =
            halos(oldestVisible = 0, newestVisible = 7, catchUp = needsHistoryCatchUp)
        assertEquals(1f, nearUnloaded.top, 0.0001f)
        assertNull(nearUnloaded.remainingCatchUp)

        // Far below (viewing m-40..m-47): quiet even when needsHistory is true.
        val farUnloaded =
            halos(oldestVisible = 40, newestVisible = 47, catchUp = needsHistoryCatchUp)
        assertEquals(0f, farUnloaded.top, 0.0001f)
        assertNull(farUnloaded.remainingCatchUp)

        // Contiguous boundaries but an interior Gap exists at index 14: remainingCatchUp must be
        // null.
        val rowIds = ids.mapIndexed { idx, id -> if (idx == 14) null else id }
        val gappedCatchUp =
            FfiTimelineCatchUp(
                startAfterId = "m-9",
                startTargetId = "m-10",
                endBeforeId = "m-20",
                needsHistory = false,
                seeking = false,
            )
        val gapped =
            halos(
                oldestVisible = 10,
                newestVisible = 13,
                catchUp = gappedCatchUp,
                rowIds = rowIds,
                gapIndices = setOf(14),
            )
        assertEquals(1f, gapped.bottom, 0.0001f)
        assertNull(gapped.remainingCatchUp)
    }

    @Test
    fun dateSeparatorAloneDoesNotTriggerFalseHalo() {
        val rowIds = ids.mapIndexed { idx, id -> if (idx == 19) null else id }
        val catchUp =
            FfiTimelineCatchUp(
                startAfterId = "m-9",
                startTargetId = "m-10",
                endBeforeId = "m-20",
                needsHistory = false,
                seeking = false,
            )
        // Visible m-10..m-18: row 19 is only a date header, so bottom halo should be 0f.
        val state =
            halos(oldestVisible = 10, newestVisible = 18, catchUp = catchUp, rowIds = rowIds)
        assertEquals(0f, state.top, 0.0001f)
        assertEquals(0f, state.bottom, 0.0001f)
        assertEquals(9, state.remainingCatchUp)
    }
}
