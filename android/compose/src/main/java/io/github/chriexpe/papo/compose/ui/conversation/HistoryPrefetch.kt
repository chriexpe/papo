package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import kotlinx.coroutines.flow.distinctUntilChanged

/** Observe list geometry without putting scroll offsets into message composition. */
@Composable
internal fun HistoryPrefetch(
    list: LazyListState,
    channelKey: String,
    ready: Boolean,
    canLoadOlder: Boolean,
    canLoadNewer: Boolean,
    loading: Boolean,
    loadOlder: () -> Unit,
    loadNewer: () -> Unit,
) {
    val enabled by rememberUpdatedState(ready)
    val older by rememberUpdatedState(canLoadOlder)
    val newer by rememberUpdatedState(canLoadNewer)
    val busy by rememberUpdatedState(loading)
    val requestOlder by rememberUpdatedState(loadOlder)
    val requestNewer by rememberUpdatedState(loadNewer)
    LaunchedEffect(list, channelKey) {
        snapshotFlow {
            val layout = list.layoutInfo
            val items = layout.visibleItemsInfo
            if (!enabled || busy || items.isEmpty()) null
            else {
                // The list is reversed: index zero is the newer end. Scale prefetch thresholds with
                // viewport row count so disk reads and server refreshes overlap normal scrolling
                // well before reaching an edge.
                val visibleCount = items.size
                val olderThreshold = maxOf(MIN_OLDER_PREFETCH_ROWS, visibleCount * 2)
                val newerThreshold = maxOf(MIN_NEWER_PREFETCH_ROWS, visibleCount)
                if (older && items.last().index >= layout.totalItemsCount - olderThreshold) true
                else if (newer && items.first().index <= newerThreshold) false else null
            }
        }
            .distinctUntilChanged()
            .collect { direction ->
                when (direction) {
                    true -> requestOlder()
                    false -> requestNewer()
                    null -> Unit
                }
            }
    }
}

private const val MIN_OLDER_PREFETCH_ROWS = 16
private const val MIN_NEWER_PREFETCH_ROWS = 12
