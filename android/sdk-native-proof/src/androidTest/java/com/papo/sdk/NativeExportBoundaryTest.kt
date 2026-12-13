package com.papo.sdk

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.papo.sdk.generated.FfiAttachmentEdit
import com.papo.sdk.generated.FfiAttachmentInspection
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiFrameRateChoice
import com.papo.sdk.generated.FfiPreparationState
import com.papo.sdk.generated.FfiProductionProof
import com.papo.sdk.generated.FfiProofConfig
import com.papo.sdk.generated.FfiProofServer
import com.papo.sdk.generated.FfiSession
import com.papo.sdk.generated.FfiSizeChoice
import com.papo.sdk.generated.FfiStagedAttachment
import com.papo.sdk.generated.FfiTrimCut
import com.papo.sdk.generated.FfiTrimRange
import com.papo.sdk.generated.defaultAttachmentEdit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * The SDK's attachment preparation on this image's own `GStreamer` exporter: probe, lossless copy,
 * exact re-encode with a frame cap, an M4A trim, and a stop that leaves no work running. Sources
 * are six seconds of H.264 with B-frames and AAC, and of AAC alone, in the test assets.
 */
@RunWith(AndroidJUnit4::class)
class NativeExportBoundaryTest {
    @Test(timeout = 300000)
    fun theImagesExporterProbesCopiesEncodesAndStops() = runBlocking {
        withNativeExportProof { session ->
            val video = stage(session, "export-source.mp4")
            val inspection = session.inspectExport(video)
            val capabilities = inspection.capabilities()
            assertTrue("copy", capabilities.remux)
            assertTrue("encode", capabilities.encode)
            val facts = inspection.facts()
            assertTrue(facts.durationUs in 5_900_000uL..6_100_000uL)
            assertEquals(6, facts.keyframesUs.size)
            assertEquals(1, facts.audio.size)
            inspection.close()

            // A lossless trim starts at the keyframe at or before 2.2 s (2.0 s); what it kept
            // begins a B-frame delay earlier, where the copy's audio starts.
            val lossless =
                prepare(
                    session,
                    video,
                    edit(FfiTrimRange(2_200_000uL, 4_000_000uL), FfiTrimCut.LOSSLESS),
                )
            val kept = checkNotNull(lossless.range)
            assertTrue("kept from ${kept.startUs}", kept.startUs in 1_850_000uL..2_000_000uL)
            assertTrue(lossless.durationUs!! in 1_800_000uL..2_300_000uL)
            assertTrue(!lossless.reencoded)

            // An exact trim re-encodes once, at most 30 frames a second.
            val exact =
                prepare(
                    session,
                    video,
                    edit(FfiTrimRange(1_500_000uL, 3_500_000uL), FfiTrimCut.EXACT)
                        .copy(frameRate = FfiFrameRateChoice.AT_MOST30),
                )
            assertTrue(exact.reencoded)
            assertTrue(exact.durationUs!! in 1_900_000uL..2_100_000uL)

            // M4A is cut by the exporter's copy on the SDK's codec grid.
            val audio = stage(session, "export-source.m4a")
            val grid =
                (session.inspectAttachment(audio) as FfiAttachmentInspection.Media).info.trimming
            assertNotNull("an M4A trim grid", grid)
            val snapped = checkNotNull(grid!!.snap(FfiTrimRange(1_000_000uL, 3_000_000uL)))
            val trimmed = prepare(session, audio, edit(snapped, FfiTrimCut.LOSSLESS))
            assertTrue(trimmed.durationUs!! in 1_900_000uL..2_100_000uL)

            // Released mid-encode, the exporter stops: the client's one export slot is free
            // again for the next preparation.
            val running =
                session.prepareAttachment(
                    video,
                    edit(FfiTrimRange(0uL, 6_000_000uL), FfiTrimCut.EXACT)
                        .copy(size = FfiSizeChoice.FitTo(400_000uL)),
                )
            val updates = running.subscribe()
            withTimeout(60000) {
                while (true) {
                    val state = updates.next()
                    if (state is FfiPreparationState.Preparing && state.progressPermille > 0u) break
                    check(state is FfiPreparationState.Preparing) { "ended before it ran: $state" }
                }
            }
            updates.cancel()
            updates.close()
            running.release()
            running.close()
            val after =
                withTimeout(30000) {
                    prepare(
                        session,
                        video,
                        edit(FfiTrimRange(0uL, 1_000_000uL), FfiTrimCut.LOSSLESS),
                    )
                }
            assertTrue(!after.reencoded)
        }
    }

    private fun edit(range: FfiTrimRange, cut: FfiTrimCut): FfiAttachmentEdit =
        defaultAttachmentEdit().copy(trim = range, cut = cut)

    private suspend fun prepare(
        session: FfiSession,
        source: FfiStagedAttachment,
        edit: FfiAttachmentEdit,
    ) =
        session.prepareAttachment(source, edit).use { prepared ->
            val staged = withTimeout(120000) { prepared.wait() }
            staged.close()
            val ready = prepared.state() as FfiPreparationState.Ready
            ready.staged.close()
            checkNotNull(ready.report)
        }

    private suspend fun stage(session: FfiSession, asset: String): FfiStagedAttachment {
        val bytes =
            InstrumentationRegistry.getInstrumentation().context.assets.open(asset).use {
                it.readBytes()
            }
        val input = session.beginAttachmentInput()
        val pending = input.pending()
        val chunk = input.maxWriteBytes().toInt()
        var offset = 0
        while (offset < bytes.size) {
            val end = minOf(bytes.size, offset + chunk)
            input.write(bytes.copyOfRange(offset, end))
            offset = end
        }
        input.finish()
        return withTimeout(30000) { pending.wait() }
            .also {
                pending.close()
                input.close()
            }
    }

    /** A loopback proof whose client prepares attachments with this image's exporter. */
    private suspend fun withNativeExportProof(block: suspend (FfiSession) -> Unit) {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val services = NativeExportProof.services()
        val proof =
            withContext(Dispatchers.IO) {
                FfiProductionProof.openWithNativeExporter(
                    context.cacheDir.absolutePath,
                    FfiProofConfig(messagesPerChannel = 8u, members = 4u, channels = 2u),
                    ProofSecrets(),
                    services,
                )
            }
        services.close()
        var client: FfiClient? = null
        try {
            client = proof.client()
            val session = proof.login(FfiProofServer.PRIMARY)
            proof.waitOnline(session)
            block(session)
            session.close()
        } finally {
            withContext(NonCancellable + Dispatchers.IO) {
                client?.close()
                proof.shutdown()
                proof.close()
            }
        }
    }
}
