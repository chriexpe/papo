package io.github.chriexpe.papo.compose

import androidx.media3.common.PlaybackException
import androidx.media3.datasource.DataSourceException
import com.papo.sdk.generated.FfiMediaException
import com.papo.sdk.generated.FfiRequestFailure
import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Test

class VideoFailureTest {
    /** The data source's error, as the player receives it: the SDK's failure inside. */
    private fun played(cause: Throwable) =
        DataSourceException(cause, PlaybackException.ERROR_CODE_IO_UNSPECIFIED)

    @Test
    fun a_refused_missing_or_gone_video_cannot_be_retried() {
        listOf<UShort>(403u, 404u, 410u).forEach { status ->
            val http = FfiMediaException.Request(FfiRequestFailure.Http(status))
            assertEquals(VideoFailure.Gone, played(http).videoFailure())
        }
    }

    @Test
    fun a_video_past_the_stream_limit_cannot_be_retried() {
        assertEquals(VideoFailure.Gone, played(FfiMediaException.TooLarge()).videoFailure())
    }

    @Test
    fun other_failures_offer_retry() {
        val serverError = FfiMediaException.Request(FfiRequestFailure.Http(500u))
        assertEquals(VideoFailure.Retry, played(serverError).videoFailure())
        assertEquals(VideoFailure.Retry, played(FfiMediaException.Unavailable()).videoFailure())
        assertEquals(VideoFailure.Retry, played(IOException("network")).videoFailure())
    }
}
