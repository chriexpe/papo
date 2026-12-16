package io.github.chriexpe.papo.compose.notifications

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import androidx.core.content.FileProvider
import androidx.core.graphics.drawable.IconCompat
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiMediaSource
import com.papo.sdk.generated.FfiSession
import java.io.File
import java.nio.ByteBuffer
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** How long one picture may take before the card goes up without it. */
private const val LOAD_TIMEOUT_MS = 5_000L

/**
 * The longest side of an avatar or a server picture, in pixels: about the 40 dp Android draws it
 * at, since every line of a card carries its sender's.
 */
private const val ICON_PX = 96

/** The longest side of a message's picture, in pixels. */
private const val PICTURE_PX = 1024

/** The largest encoded picture read for a notification, in bytes. */
private const val MAX_ENCODED_BYTES = 16L * 1024 * 1024

/** One read from the SDK's media store, as the image loader reads. */
private const val READ_CHUNK_BYTES = 256 * 1024

/** A message picture older than this has no card left to show it. */
private const val PICTURE_LIFETIME_MS = 24L * 60 * 60 * 1000

/** Under the cache, shared through the app's file provider (`media_paths.xml`). */
private const val FOLDER = "notification-pictures"

/**
 * The pictures a message notification draws: the sender's avatar, the server's picture and the
 * message's own picture, read through the SDK (which authorizes every read) and cut down to the
 * size a notification shows. A picture that cannot be read in time is left out, never waited on.
 * Owns the files the system reads a message's picture from, and their removal.
 */
internal object NotificationPictures {
    /** [source] as a notification icon (an avatar or a server picture), or null. */
    suspend fun icon(session: FfiSession, source: FfiMediaSource): IconCompat? =
        bitmap(session, source, ICON_PX)?.let(IconCompat::createWithBitmap)

    /**
     * [source] saved where the system can read it, for the message [messageId] of [account]'s
     * [channelId]; null when it cannot be read.
     */
    suspend fun picture(
        context: Context,
        session: FfiSession,
        source: FfiMediaSource,
        account: FfiAccountId,
        channelId: String,
        messageId: String,
    ): Uri? {
        val bitmap = bitmap(session, source, PICTURE_PX) ?: return null
        return withContext(Dispatchers.IO) {
            val folder = folder(context)
            prune(folder)
            val file = File(folder, "${prefix(account, channelId)}${messageId.hashCode()}.png")
            // PNG keeps a sticker's transparency, which JPEG would turn black.
            file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            FileProvider.getUriForFile(context, "${context.packageName}.files", file)
        }
    }

    /** Removes the pictures of [account]'s conversation [channelId], or of every one when null. */
    fun forget(context: Context, account: FfiAccountId, channelId: String? = null) {
        val start = channelId?.let { prefix(account, it) } ?: accountPrefix(account)
        folder(context).listFiles()?.filter { it.name.startsWith(start) }?.forEach { it.delete() }
    }

    private fun folder(context: Context) = File(context.cacheDir, FOLDER).apply { mkdirs() }

    // Hashes, so a file name never carries an account or a channel.
    private fun accountPrefix(account: FfiAccountId) =
        "${"${account.serverId}/${account.userId}".hashCode().toUInt()}-"

    private fun prefix(account: FfiAccountId, channelId: String) =
        "${accountPrefix(account)}${channelId.hashCode().toUInt()}-"

    private fun prune(folder: File) {
        val oldest = System.currentTimeMillis() - PICTURE_LIFETIME_MS
        folder.listFiles()?.filter { it.lastModified() < oldest }?.forEach { it.delete() }
    }

    /** [source] decoded no larger than [longestPx] on its longest side, or null. */
    private suspend fun bitmap(session: FfiSession, source: FfiMediaSource, longestPx: Int) =
        withTimeoutOrNull(LOAD_TIMEOUT_MS) {
            withContext(Dispatchers.IO) {
                try {
                    decode(read(session, source) ?: return@withContext null, longestPx)
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (_: Exception) {
                    // Missing, refused or undecodable: the card goes up without it.
                    null
                }
            }
        }

    private suspend fun read(session: FfiSession, source: FfiMediaSource): ByteArray? {
        val media = session.mediaFetch(source)
        try {
            val length = media.info().lengthBytes
            if (length > MAX_ENCODED_BYTES.toULong()) return null
            val bytes = ByteArray(length.toInt())
            var offset = 0
            while (offset < bytes.size) {
                val wanted = minOf(bytes.size - offset, READ_CHUNK_BYTES)
                val chunk = media.read(offset.toULong(), wanted.toUInt())
                if (chunk.isEmpty()) return null
                chunk.copyInto(bytes, offset)
                offset += chunk.size
            }
            return bytes
        } finally {
            media.release()
            media.close()
        }
    }

    private fun decode(bytes: ByteArray, longestPx: Int): Bitmap =
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(bytes))) {
            decoder,
            info,
            _ ->
            // A notification's bitmaps cross into the system, which can't take hardware ones.
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val longest = maxOf(info.size.width, info.size.height)
            if (longest > longestPx) {
                val scale = longestPx.toFloat() / longest
                decoder.setTargetSize(
                    (info.size.width * scale).toInt().coerceAtLeast(1),
                    (info.size.height * scale).toInt().coerceAtLeast(1),
                )
            }
        }
}
