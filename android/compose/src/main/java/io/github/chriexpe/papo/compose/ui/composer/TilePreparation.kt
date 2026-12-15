package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiPreparationState
import com.papo.sdk.generated.formatTrimTime
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui

/*
 * What a tray tile shows of its preparation (`docs` §14.10): a ring while its trim or size is
 * written (Send doesn't wait for it), then the kept length and the size it came to, or that it
 * couldn't be prepared. Self-contained pieces; where they sit is the tile's.
 */

/** The ring while [state] is being written; nothing otherwise. */
@Composable
internal fun PreparationRing(state: FfiPreparationState?, modifier: Modifier = Modifier) {
    if (state !is FfiPreparationState.Preparing) return
    val permille = state.progressPermille.toInt()
    CircularProgressIndicator(
        progress = { permille / 1000f },
        modifier = modifier.size(20.dp),
        strokeWidth = 2.dp,
    )
}

/**
 * The line under a tile's name: once ready, "0:06.6 · 27 KB", as measured; failed, "Couldn't
 * prepare"; else what [fallback] says (its original size).
 */
@Composable
internal fun PreparationLine(
    state: FfiPreparationState?,
    fallback: String,
    trimmed: Boolean,
    modifier: Modifier = Modifier,
) {
    val text =
        when (state) {
            is FfiPreparationState.Ready -> {
                val size = attachmentSize(state.staged.sizeBytes().toLong())
                state.report?.durationUs?.let { "${formatTrimTime(it)} · $size" } ?: size
            }
            is FfiPreparationState.Failed -> ui(R.string.couldn_t_prepare)
            else -> fallback
        }
    val cut = trimmed && state is FfiPreparationState.Ready
    Text(
        text,
        modifier.semantics {
            if (cut) contentDescription = ui(R.string.attachment_trimmed_named, text)
        },
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        style = MaterialTheme.typography.labelSmall,
        color =
            if (state is FfiPreparationState.Failed) MaterialTheme.colorScheme.error
            else MaterialTheme.colorScheme.onSurfaceVariant,
    )
}
