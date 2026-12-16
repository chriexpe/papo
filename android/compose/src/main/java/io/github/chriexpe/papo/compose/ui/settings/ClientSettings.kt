// The settings pages (papo-compose-design §2.5, §8): which pages there are, and the navigation
// from the You sheet into a page and its sub-pages. Each page draws itself on a [SettingsPage];
// the stored values are the pages'. What search finds on them is SettingsSearchEntries'.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import kotlinx.coroutines.launch

/** The pages, by the id the You sheet, settings search and navigation use. */
internal object SettingsPages {
    const val PROFILE = "Account"
    const val PRIVACY = "Privacy"
    const val BLOCKED = "Blocked"
    const val SESSIONS = "Sessions"
    const val APPEARANCE = "Appearance"
    const val CONVERSATIONS = "Conversations"
    const val NOTIFICATIONS = "Notifications"
    const val VOICE = "Voice"
    const val GENERAL = "General"
    const val TRUSTED_DOMAINS = "TrustedDomains"
    const val DIAGNOSTICS = "Diagnostics"

    /** The page a sub-page is opened from, which Back returns to. */
    fun parent(page: String): String? =
        when (page) {
            BLOCKED,
            SESSIONS -> PRIVACY
            TRUSTED_DOMAINS -> GENERAL
            else -> null
        }
}

/**
 * A settings page, opened from the You sheet at [page], with [target] the row a search led to: the
 * row is brought into view and briefly lit. A sub-page opens over its page, and Back returns to it;
 * Back from the first page leaves settings ([onBack]).
 */
@Composable
internal fun ClientSettings(
    scope: AccountScope,
    serverName: String,
    page: String,
    target: String,
    measure: suspend () -> com.papo.sdk.generated.FfiDiskReport,
    clearMedia: suspend () -> Unit,
    onBack: () -> Unit,
    onLogout: () -> Unit,
) {
    val snackbar = remember { SnackbarHostState() }
    val coroutines = rememberCoroutineScope()
    val feedback: (String) -> Unit = { message ->
        coroutines.launch { snackbar.showSnackbar(message) }
    }
    // A search hit on a sub-page opens it over its page, so Back lands where a tap would have.
    // Saved as the ids joined by "/", which a saved state holds as it is.
    var saved by
        rememberSaveable(page) {
            mutableStateOf(listOfNotNull(SettingsPages.parent(page), page).joinToString("/"))
        }
    val stack = saved.split("/")
    val current = stack.last()
    val back: () -> Unit = {
        if (stack.size > 1) saved = stack.dropLast(1).joinToString("/") else onBack()
    }
    // A search hit lights its row once: after a step away, the page comes back unlit.
    var targetShown by rememberSaveable(page, target) { mutableStateOf(false) }
    val open: (String) -> Unit = {
        targetShown = true
        saved = "$saved/$it"
    }
    val accountScope = ui(R.string.you_account_on, serverName)
    BackHandler { back() }
    CompositionLocalProvider(
        LocalSettingTarget provides if (current == page && !targetShown) target else ""
    ) {
        Box(Modifier.fillMaxSize().testTag("client-settings")) {
            when (current) {
                SettingsPages.PROFILE -> ProfileSettings(scope, accountScope, back, feedback)
                SettingsPages.PRIVACY ->
                    PrivacySettings(scope, serverName, accountScope, back, open, onLogout, feedback)
                SettingsPages.BLOCKED -> BlockedPeopleSettings(scope, accountScope, back)
                SettingsPages.SESSIONS -> SessionSettings(scope, accountScope, back, feedback)
                SettingsPages.APPEARANCE -> AppearanceSettings(back)
                SettingsPages.CONVERSATIONS -> ConversationSettings(scope, serverName, back)
                SettingsPages.NOTIFICATIONS -> NotificationSettings(scope, back)
                SettingsPages.VOICE -> VoiceVideoSettings(back, feedback)
                SettingsPages.GENERAL -> GeneralSettings(back, open, feedback)
                SettingsPages.TRUSTED_DOMAINS -> TrustedDomainSettings(back)
                SettingsPages.DIAGNOSTICS ->
                    DiagnosticSettings(scope, serverName, measure, clearMedia, back, feedback)
            }
            SnackbarHost(
                snackbar,
                Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(12.dp),
            )
        }
    }
}
