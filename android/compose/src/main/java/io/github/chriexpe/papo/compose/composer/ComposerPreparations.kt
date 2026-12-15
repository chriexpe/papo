package io.github.chriexpe.papo.compose.composer

import androidx.compose.runtime.mutableStateMapOf
import com.papo.sdk.generated.FfiAttachmentEdit
import com.papo.sdk.generated.FfiAttachmentPayload
import com.papo.sdk.generated.FfiPreparationState
import com.papo.sdk.generated.FfiPreparedAttachment
import com.papo.sdk.generated.FfiSession
import com.papo.sdk.generated.FfiSizeChoice
import com.papo.sdk.generated.FfiStagedAttachment
import com.papo.sdk.generated.attachmentEditsWriteSameBytes
import io.github.chriexpe.papo.compose.ui.messages.key
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * The tray's preparations (`docs` §14.10, "Save prepares, Send never waits"; desktop's
 * `composer/tray/prepared.rs`): a tile whose edit trims or sizes it gets its bytes written by the
 * SDK (`prepareAttachment`) as soon as it is saved, so the tile can show the result. Each belongs
 * to one tile's staged original and the bytes its edit writes (a new name keeps it); a tile that
 * leaves, or whose edit changes those bytes, lets its preparation go, which stops it. A message
 * already sent keeps its own hold on it. A preparation that can't be started is not asked again for
 * the same edit.
 *
 * Owns the handles, keyed by tile, and their states for the tiles to show. The tiles stay plain
 * values; the draft keeps the original and its edit (the SDK prepares again after a restart). Main
 * thread only.
 */
internal class ComposerPreparations(
    private val session: FfiSession,
    private val work: CoroutineScope,
    /** The tray as it is now. */
    private val tiles: () -> List<ComposerTile>,
) {
    /** A tile's preparation, of the edit it was asked for (a tile's file never changes). */
    private class Held(
        val edit: FfiAttachmentEdit,
        val prepared: FfiPreparedAttachment,
        val job: Job,
    )

    private val held = mutableMapOf<String, Held>()

    /** Tiles whose preparation is being asked for, by key: not asked twice. */
    private val asking = mutableSetOf<String>()

    /** The edit each tile's preparation couldn't be started for: not asked again for it. */
    private val unstarted = mutableMapOf<String, FfiAttachmentEdit>()

    /** Where each tile's preparation stands, by tile key; absent while it has none. */
    val states = mutableStateMapOf<String, FfiPreparationState>()

    /**
     * The preparation a send takes for [tile]: one for the bytes its edit writes that has not
     * failed, as it stands now (a failed one is never sent; the SDK writes the edit at Send then,
     * as desktop).
     */
    fun sendable(tile: ComposerTile): FfiPreparedAttachment? {
        val current = held[tile.key]?.takeIf { sameBytes(it.edit, tile.edit) } ?: return null
        val state = runCatching { current.prepared.state() }.getOrNull()
        (state as? FfiPreparationState.Ready)?.staged?.close()
        return current.prepared.takeIf { state != null && state !is FfiPreparationState.Failed }
    }

    /**
     * Follows the tray as it now is: preparations of tiles gone or changed go, and a tile that
     * needs one and has none gets it once its file is staged.
     */
    fun follow() {
        val byKey = tiles().associateBy { it.key }
        held.keys
            .filter { key ->
                val tile = byKey[key]
                tile == null || !sameBytes(held.getValue(key).edit, tile.edit)
            }
            .forEach { release(it) }
        unstarted.keys.retainAll { key -> byKey[key]?.edit == unstarted[key] }
        byKey.values
            .filter { tile ->
                tile.prepares && tile.key !in held && tile.key !in asking && tile.key !in unstarted
            }
            .forEach { start(it) }
    }

    /** Prepares [key]'s tile again (its Try again): what failed or couldn't start goes first. */
    fun retry(key: String) {
        release(key)
        unstarted.remove(key)
        follow()
    }

    /** Every preparation goes: the conversation's composer closed. */
    fun releaseAll() {
        held.keys.toList().forEach { release(it) }
    }

    private fun start(tile: ComposerTile) {
        asking += tile.key
        work.launch {
            var stale = false
            try {
                val prepared = tile.withStagedOriginal { staged ->
                    runCatching { session.prepareAttachment(staged, tile.edit) }.getOrNull()
                }
                if (prepared == null) {
                    unstarted[tile.key] = tile.edit
                    return@launch
                }
                // The tray may have moved on while the file was read.
                val now = tiles().firstOrNull { it.key == tile.key }
                if (now == null || !sameBytes(now.edit, tile.edit) || tile.key in held) {
                    stale = true
                    prepared.release()
                    prepared.close()
                    return@launch
                }
                held[tile.key] = Held(tile.edit, prepared, watch(tile.key, prepared))
            } finally {
                asking -= tile.key
                // An edit made while the file was read is followed now.
                if (stale) follow()
            }
        }
    }

    /** Publishes [prepared]'s progress and outcome under [key] until it ends or is let go. */
    private fun watch(key: String, prepared: FfiPreparedAttachment): Job = work.launch {
        val updates = runCatching { prepared.subscribe() }.getOrNull() ?: return@launch
        try {
            runCatching { prepared.state() }.getOrNull()?.let { show(key, it) }
            while (true) {
                val state = runCatching { updates.next() }.getOrNull() ?: break
                if (state is FfiPreparationState.Released) break
                show(key, state)
            }
        } finally {
            updates.cancel()
            updates.close()
        }
    }

    /** Shows [state] for [key]; a ready file shown before is let go. */
    private fun show(key: String, state: FfiPreparationState) {
        val before = states.put(key, state)
        if (before is FfiPreparationState.Ready && before !== state) before.staged.close()
    }

    private fun release(key: String) {
        val gone = held.remove(key) ?: return
        gone.job.cancel()
        (states.remove(key) as? FfiPreparationState.Ready)?.staged?.close()
        gone.prepared.release()
        gone.prepared.close()
    }
}

/** Whether edits [a] and [b] write the same bytes, by the SDK's rule. */
private fun sameBytes(a: FfiAttachmentEdit, b: FfiAttachmentEdit): Boolean =
    a == b || runCatching { attachmentEditsWriteSameBytes(a, b) }.getOrDefault(false)

/** Whether its edit has bytes written ahead of Send: a trim or a size. */
internal val ComposerTile.prepares: Boolean
    get() = edit.trim != null || edit.size !is FfiSizeChoice.Original

/**
 * Runs [use] with its original as staged (the copy finished, or a restored draft's file); null
 * without one. A handle made for this (from a finished copy or a draft) is closed after; the tile's
 * own is not.
 */
internal suspend fun <T> ComposerTile.withStagedOriginal(
    use: suspend (FfiStagedAttachment) -> T
): T? {
    val (staged, made) = stagedOriginal() ?: return null
    return if (made) staged.use { use(it) } else use(staged)
}

/**
 * Its original as staged, and whether the handle was made for the caller (from a finished copy or a
 * draft), who then closes it; the tile's own is not. Null without one.
 */
internal suspend fun ComposerTile.stagedOriginal(): Pair<FfiStagedAttachment, Boolean>? =
    when (val bytes = payload) {
        is FfiAttachmentPayload.Staged -> bytes.file to false
        is FfiAttachmentPayload.Pending -> runCatching { bytes.file.wait() }.getOrNull()?.to(true)
        is FfiAttachmentPayload.Snapshot ->
            runCatching { bytes.file.staged() }.getOrNull()?.to(true)
        else -> null
    }
