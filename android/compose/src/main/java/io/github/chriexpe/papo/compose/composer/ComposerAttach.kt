package io.github.chriexpe.papo.compose.composer

import android.content.Context
import android.net.Uri
import com.papo.sdk.generated.FfiAnonymize
import com.papo.sdk.generated.FfiAttachmentEdit
import com.papo.sdk.generated.FfiAttachmentPayload
import com.papo.sdk.generated.compactVideosSize
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ClientPreferences
import io.github.chriexpe.papo.compose.session.CompactVideos
import io.github.chriexpe.papo.compose.session.input
import io.github.chriexpe.papo.compose.session.storedClientPreferences
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.key
import java.util.UUID
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch

/**
 * Adds picked files to the tray. Each is copied into the SDK's staging as it arrives; the tile
 * shows at once, and a file that cannot be read leaves the tray with a note. A new tile starts with
 * Anonymize on when "Anonymize new attachments" is (the SDK cleans what it can and refuses at Send
 * a picture it recognises but cannot clean, as on desktop).
 */
internal fun ConversationComposer.attach(
    context: Context,
    uris: List<Uri>,
    name: String? = null,
    ownedFile: java.io.File? = null,
) {
    val preferences = storedClientPreferences(context)
    val edit = newAttachmentEdit(preferences)
    uris.forEach { uri ->
        val picked = context.describe(uri).let { if (name != null) it.copy(name = name) else it }
        val input = runCatching { session.beginAttachmentInput() }.getOrNull() ?: return@forEach
        val key = UUID.randomUUID().toString()
        val room = roomFor(key)
        // The capture is also the tile's preview (and the image editor's source), so it stays
        // until the tile leaves the tray.
        ownedFile?.let { ownedFiles[key] = it }
        add(
            ComposerTile(
                key,
                picked.name,
                picked.mime,
                picked.sizeBytes,
                uri,
                FfiAttachmentPayload.Pending(input.pending()),
                edit = compactedEdit(edit, preferences.compactVideos, picked, room),
                copying = true,
            )
        )
        // Registered before it starts: a copy that fails at once still finds itself to remove.
        val copy =
            work.launch(start = CoroutineStart.LAZY) {
                try {
                    input.copyFrom(context, uri)
                    input.finish()
                    // From here the tile holds the staged file itself, which is what a draft saves
                    // and a send takes; the unfinished copy's handle is done with.
                    val staged = input.pending().wait()
                    change(key) {
                        it.copy(copying = false, payload = FfiAttachmentPayload.Staged(staged))
                    }
                    // Staging succeeded; an inspection that cannot run leaves the file unread.
                    val reading = runCatching {
                        session.inspect(staged)
                    }
                        .getOrDefault(TileReading(TileInspection.Unknown))
                    change(key) {
                        it.copy(
                            inspection = reading.inspection,
                            picture = reading.picture,
                            trimming = reading.trimming,
                        )
                    }
                } catch (cancellation: CancellationException) {
                    input.cancel()
                    throw cancellation
                } catch (_: Exception) {
                    input.cancel()
                    // A tile removed (or sent) while it copied is no failure.
                    if (tiles.any { it.key == key }) {
                        copies.remove(key)
                        remove(key)
                        note(ui(R.string.couldn_t_attach_this_file))
                    }
                } finally {
                    copies.remove(key)
                    sweepOwnedFiles()
                }
            }
        copies[key] = copy
        copy.start()
    }
}

/** The edit a newly attached file starts with, from the device's preferences. */
internal fun newAttachmentEdit(preferences: ClientPreferences): FfiAttachmentEdit =
    unchangedEdit().copy(anonymize = newAttachmentAnonymize(preferences))

/**
 * A new tile's [edit] with the size Compact videos gives a video (`docs` §14.10; desktop's
 * `new_tile_edit`): the SDK's, held to the [roomBytes] its message has left and the attachment
 * limit. Anything else, or Off, keeps the edit as it is.
 */
internal fun compactedEdit(
    edit: FfiAttachmentEdit,
    level: CompactVideos,
    picked: PickedFile,
    roomBytes: Long,
): FfiAttachmentEdit {
    if (!picked.mime.startsWith("video/") || picked.sizeBytes < 0) return edit
    val size =
        compactVideosSize(
            level.sdk,
            picked.sizeBytes.toULong(),
            roomBytes.coerceAtLeast(0).toULong(),
        ) ?: return edit
    return edit.copy(size = size)
}

/** Whether a newly attached file starts anonymized: "Anonymize new attachments". */
internal fun newAttachmentAnonymize(preferences: ClientPreferences): FfiAnonymize =
    if (preferences.anonymizeNewAttachments) FfiAnonymize.WHERE_SUPPORTED else FfiAnonymize.OFF
