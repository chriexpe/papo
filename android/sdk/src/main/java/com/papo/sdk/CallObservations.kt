package com.papo.sdk

import com.papo.sdk.generated.FfiCall
import com.papo.sdk.generated.FfiCallSnapshot
import com.papo.sdk.generated.FfiCallView
import com.papo.sdk.generated.FfiClient
import com.papo.sdk.generated.FfiClientCallView
import com.papo.sdk.generated.FfiSession
import kotlinx.coroutines.flow.Flow

/**
 * The client's one call lease across accounts: idle, the active attempt's image, or the last
 * attempt's typed end. The foreground service, its notification and the call pill follow this; the
 * SDK owns the lease, its switch and its leave barrier.
 */
fun FfiClient.clientCalls(): Flow<FfiClientCallView> =
    sdkObservation(
        open = { subscribeClientCall() },
        next = { it.next() },
        cancel = { it.cancel() },
    )

/** One session's call, rooms and voice permissions as one atomic image per change. */
fun FfiSession.callViews(): Flow<FfiCallView> =
    sdkObservation(
        open = { subscribeCalls() },
        next = { it.next() },
        cancel = { it.cancel() },
    )

/** One attempt's own snapshots; it ends when the attempt does. Collecting never leaves the call. */
fun FfiCall.snapshots(): Flow<FfiCallSnapshot> =
    sdkObservation(
        open = { subscribe() },
        next = { it.next() },
        cancel = { it.cancel() },
        initial = { snapshot() },
    )
