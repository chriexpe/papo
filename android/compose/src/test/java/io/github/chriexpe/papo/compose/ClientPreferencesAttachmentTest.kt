package io.github.chriexpe.papo.compose

import com.papo.sdk.generated.FfiAnonymize
import org.junit.Assert.assertEquals
import org.junit.Test

class ClientPreferencesAttachmentTest {
    @Test
    fun a_new_attachment_starts_anonymized_only_when_the_device_says_so() {
        assertEquals(FfiAnonymize.OFF, newAttachmentAnonymize(ClientPreferences()))
        val on = ClientPreferences(initial = mapOf("anonymize-new-attachments" to true))
        assertEquals(FfiAnonymize.WHERE_SUPPORTED, newAttachmentAnonymize(on))
    }

    @Test
    fun compact_videos_reads_its_levels_and_falls_back_to_off() {
        assertEquals(CompactVideos.Off, ClientPreferences().compactVideos)
        assertEquals(
            CompactVideos.SmallerFile,
            ClientPreferences(initial = mapOf("compact-videos" to "smaller-file")).compactVideos,
        )
        assertEquals(CompactVideos.Off, CompactVideos.from("something-else"))
    }
}
