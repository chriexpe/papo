package io.github.chriexpe.papo.compose.notifications

import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiPushRegistration
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PushMessagingTest {
    private val owner = FfiAccountId("server-a", "one")

    @Test
    fun wakeRequiresBothTheServerAndTheRecipientAndStillExistsAfterScheduling() {
        val others = listOf(FfiAccountId("server-b", "one"), FfiAccountId("server-a", "two"))
        val hint = accountHint(owner)
        assertEquals(owner, matchingAccount(others + owner, hint))
        assertNull(matchingAccount(others, hint))
        assertNull(matchingAccount(listOf(owner), byteArrayOf()))
    }

    @Test
    fun malformedPayloadIdsNeverReachTheWorkerAsMessageHints() {
        assertNull(pushId(null))
        assertNull(pushId("1-2-3-4-5"))
        assertNull(pushId("not-a-uuid"))
        val id = "00000000-0000-0000-0000-000000000001"
        assertEquals(id, pushId(id))
    }

    @Test
    fun switchingBackWaitsForAnAlreadyAdmittedTransferOnTheSameServer() = runBlocking {
        val transfers = PushTransfers()
        val started = CompletableDeferred<Unit>()
        val finish = CompletableDeferred<Unit>()
        val events = mutableListOf<String>()
        val switch = launch {
            transfers.serial(owner.serverId) {
                started.complete(Unit)
                finish.await()
                events += "second"
            }
        }
        started.await()
        val back = launch { transfers.serial(owner.serverId) { events += "first" } }
        transfers.serial("another-server") { events += "independent" }
        finish.complete(Unit)
        switch.join()
        back.join()
        assertEquals(listOf("independent", "second", "first"), events)
    }

    @Test
    fun onlyAnAcknowledgedRegistrationShowsPushAsActive() {
        assertEquals(PushStatus.Registered, registrationStatus(FfiPushRegistration.REGISTERED))
        assertEquals(PushStatus.Periodic, registrationStatus(FfiPushRegistration.APP_UNSUPPORTED))
        for (status in
            listOf(
                FfiPushRegistration.UNKNOWN,
                FfiPushRegistration.CLEANUP_PENDING,
                FfiPushRegistration.TOKEN_FENCED,
            )) {
            assertEquals(PushStatus.Uncertain, registrationStatus(status))
        }
    }
}
