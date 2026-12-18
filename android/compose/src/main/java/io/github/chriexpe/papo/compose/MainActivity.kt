package io.github.chriexpe.papo.compose

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.lifecycle.lifecycleScope
import com.papo.sdk.holdInteractiveWhileActive
import io.github.chriexpe.papo.compose.notifications.NotifiedMessage
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.SdkOpening
import io.github.chriexpe.papo.compose.ui.PapoApp
import io.github.chriexpe.papo.compose.ui.onboarding.isRecoveryIntent
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val application: PapoApplication
        get() = getApplication() as PapoApplication

    override fun attachBaseContext(base: android.content.Context) {
        super.attachBaseContext(AppLanguage.context(base))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        AppLanguage.update(this)
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        consumeRecovery(intent)
        consumeNotified(intent)
        holdInteractive()
        setContent { PapoApp() }
    }

    override fun onStart() {
        super.onStart()
        // Returning to the app is a reconnect hint, as on desktop after a resume.
        application.sdk.reconnectAll()
        application.updates.check()
    }

    override fun onResume() {
        super.onResume()
        application.notifications.push.refreshPermission()
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        consumeRecovery(intent)
        consumeNotified(intent)
    }

    /**
     * While the app is visible it owns the accounts' connections: the SDK's interactive guard keeps
     * background runs out of the way, released whenever the app leaves the screen.
     */
    private fun holdInteractive() {
        lifecycleScope.launch {
            val ready = application.sdk.opening.first { it is SdkOpening.Ready } as SdkOpening.Ready
            ready.client.holdInteractiveWhileActive(this@MainActivity) {
                android.util.Log.i("Papo", "interactive guard ended: ${it::class.simpleName}")
            }
        }
    }

    private fun consumeNotified(intent: android.content.Intent?) {
        val message = NotifiedMessage.of(intent) ?: return
        application.offerNotified(message)
        // Handled once: a recreated activity must not open it again.
        intent?.replaceExtras(null as Bundle?)
    }

    private fun consumeRecovery(intent: android.content.Intent?) {
        val raw = intent?.dataString ?: return
        if (isRecoveryIntent(raw)) {
            application.offerRecovery(raw)
            intent.data = null
        }
    }
}
