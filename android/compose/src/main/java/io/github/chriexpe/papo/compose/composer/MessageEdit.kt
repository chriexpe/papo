// Editing a message in the composer (papo-compose-design §6): its own draft, bound to the message,
// which never replaces the unsent chat draft. The text is decoded with its mentions named; Save
// queues the edit in the SDK's outbox, which applies it even if the app closes. Embeds are left as
// they are. The composer bar draws it; this owns the draft and the calls.

package io.github.chriexpe.papo.compose.composer

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.papo.sdk.generated.FfiMessageTarget
import com.papo.sdk.generated.FfiOperationKind
import com.papo.sdk.generated.encodeComposerMentions
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.messages.MessageItem
import io.github.chriexpe.papo.compose.ui.navigation.nowMicros
import java.util.UUID
import kotlinx.coroutines.launch

@Stable
internal class MessageEdit(
    private val scope: AccountScope,
    private val channelId: String,
    val message: MessageItem,
) {
    var draft by mutableStateOf(ComposerDraft())

    /** The message's text is in the draft. */
    var loaded by mutableStateOf(false)
        private set

    var busy by mutableStateOf(false)
        private set

    var error by mutableStateOf("")
        private set

    /** Whether Save can run: loaded, idle, and text left (or media that keeps the message). */
    val canSave: Boolean
        get() = loaded && !busy && (draft.text.isNotBlank() || message.hasMedia)

    /** Reads the message's text into the draft, its mentions named. */
    suspend fun load() {
        if (loaded) return
        try {
            draft = ComposerDraft.fromDecoded(scope.session.decodeComposerMentions(message.source))
            loaded = true
        } catch (cancellation: kotlin.coroutines.cancellation.CancellationException) {
            throw cancellation
        } catch (_: Exception) {
            error = ui(R.string.edit_message_load_failed)
        }
    }

    /** Queues the edit; [onSaved] runs once the outbox took it. */
    fun save(onSaved: () -> Unit) {
        if (!canSave) return
        busy = true
        error = ""
        scope.work.launch {
            try {
                val bindings =
                    draft.mentions.filter { it.valid(draft.text) }.map { it.binding(draft.text) }
                val content = encodeComposerMentions(draft.text, bindings)
                scope.session
                    .outgoing()
                    .enqueue(
                        channelId,
                        UUID.randomUUID().toString(),
                        FfiOperationKind.Edit(FfiMessageTarget.Remote(message.id), content, null),
                        nowMicros(),
                    )
                onSaved()
            } catch (cancellation: kotlin.coroutines.cancellation.CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                error = ui(R.string.edit_message_save_failed)
            } finally {
                busy = false
            }
        }
    }
}
