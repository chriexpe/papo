package io.github.chriexpe.papo.compose.media

import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.PlaybackException
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSourceException
import androidx.media3.datasource.DataSpec
import com.papo.sdk.generated.FfiSession
import com.papo.sdk.generated.FfiStagedAttachment
import com.papo.sdk.generated.FfiStagedReader
import java.io.IOException
import kotlinx.coroutines.runBlocking

/*
 * A file still in the tray, read through the SDK's staged reader (`openStaged`): the same bytes
 * Send takes, whether picked, recorded or restored from a draft, with no other copy. The platform
 * extractor (waveforms) and Media3 (the trim preview) read it as they read sent media through
 * `SdkMedia`. Reads are blocking and bounded; callers run them off the main thread.
 */

/** The largest single read asked of the staged reader (its own limit). */
private const val STAGED_CHUNK_BYTES = 256 * 1024

/** The platform extractor over a staged file. */
internal class StagedExtractorSource
private constructor(private val reader: FfiStagedReader, private val sizeBytes: Long) :
    android.media.MediaDataSource() {
    override fun getSize(): Long = sizeBytes

    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
        if (size == 0) return 0
        if (position < 0 || position >= sizeBytes) return -1
        val bytes = reader.read(position.toULong(), minOf(size, STAGED_CHUNK_BYTES).toUInt())
        if (bytes.isEmpty()) return -1
        bytes.copyInto(buffer, offset)
        return bytes.size
    }

    private val closed = java.util.concurrent.atomic.AtomicBoolean(false)

    // The platform extractor closes its source itself, and callers close it again.
    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        reader.release()
        reader.close()
    }

    companion object {
        suspend fun open(session: FfiSession, staged: FfiStagedAttachment) =
            StagedExtractorSource(session.openStaged(staged), staged.sizeBytes().toLong())
    }
}

/** Media3 over a staged file: each open opens the staged reader at the asked position. */
@OptIn(UnstableApi::class)
internal class StagedMediaDataSource(
    private val session: FfiSession,
    private val staged: FfiStagedAttachment,
) : BaseDataSource(false) {
    private var reader: FfiStagedReader? = null
    private var uri: Uri? = null
    private var position = 0L
    private var end = 0L

    override fun open(dataSpec: DataSpec): Long {
        transferInitializing(dataSpec)
        val size = staged.sizeBytes().toLong()
        if (dataSpec.position > size)
            throw DataSourceException(PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE)
        reader =
            try {
                runBlocking { session.openStaged(staged) }
            } catch (failure: Exception) {
                throw DataSourceException(failure, PlaybackException.ERROR_CODE_IO_UNSPECIFIED)
            }
        uri = dataSpec.uri
        position = dataSpec.position
        end =
            if (dataSpec.length != C.LENGTH_UNSET.toLong()) minOf(size, position + dataSpec.length)
            else size
        transferStarted(dataSpec)
        return end - position
    }

    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        val open = reader ?: throw IOException("closed")
        if (position >= end) return C.RESULT_END_OF_INPUT
        val wanted = minOf(length.toLong(), STAGED_CHUNK_BYTES.toLong(), end - position)
        val bytes =
            try {
                open.read(position.toULong(), wanted.toUInt())
            } catch (failure: Exception) {
                throw DataSourceException(failure, PlaybackException.ERROR_CODE_IO_UNSPECIFIED)
            }
        if (bytes.isEmpty()) return C.RESULT_END_OF_INPUT
        bytes.copyInto(buffer, offset)
        position += bytes.size
        bytesTransferred(bytes.size)
        return bytes.size
    }

    override fun getUri(): Uri? = uri

    override fun close() {
        val open = reader ?: return
        reader = null
        uri = null
        open.release()
        open.close()
        transferEnded()
    }

    class Factory(private val session: FfiSession, private val staged: FfiStagedAttachment) :
        DataSource.Factory {
        override fun createDataSource(): DataSource = StagedMediaDataSource(session, staged)
    }
}
