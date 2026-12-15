package io.github.chriexpe.papo.compose.ui.media

import androidx.media3.common.PlaybackException
import androidx.media3.datasource.DataSourceException
import com.papo.sdk.generated.FfiMediaException
import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Test

/** Which failures are permanent is the SDK's rule, tested there; this is finding its error. */
class VideoFailureTest {
    /** The data source's error, as the player receives it: the SDK's failure inside. */
    private fun played(cause: Throwable) =
        DataSourceException(cause, PlaybackException.ERROR_CODE_IO_UNSPECIFIED)

    /** Stands in for the SDK's native answer: only "too large" is permanent here. */
    private val sdk: (FfiMediaException) -> Boolean = { it is FfiMediaException.TooLarge }

    @Test
    fun the_sdks_failure_inside_the_players_error_decides() {
        assertEquals(VideoFailure.Gone, played(FfiMediaException.TooLarge()).videoFailure(sdk))
        assertEquals(VideoFailure.Retry, played(FfiMediaException.Unavailable()).videoFailure(sdk))
    }

    @Test
    fun a_failure_without_the_sdks_error_offers_retry() {
        assertEquals(VideoFailure.Retry, played(IOException("network")).videoFailure(sdk))
    }
}
