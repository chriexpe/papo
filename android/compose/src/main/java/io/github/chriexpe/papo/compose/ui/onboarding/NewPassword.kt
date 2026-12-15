// The backend's rule for a new password, as the SDK states it, and the line under a new-password
// field that says it. Change password, Create account and recovery all wait for the rule, so the
// server never refuses a password the form let through. Each form keeps its own fields and errors.

package io.github.chriexpe.papo.compose.ui.onboarding

import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.papo.sdk.generated.newPasswordRulesMet
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** Whether [password] meets the backend's rule (8+ characters, an uppercase letter, a symbol). */
internal fun newPasswordAccepted(password: String): Boolean = newPasswordRulesMet(password)

/** The rule, muted, under a new-password field (desktop's hint); always shown. */
@Composable
internal fun NewPasswordRule() {
    Text(
        ui(R.string.new_password_rule),
        Modifier.padding(horizontal = PapoTheme.look.spaceXs),
        style = PapoTheme.look.type.small,
        color = PapoTheme.colors.textMuted,
    )
}
