// The screens before an account (`docs/design.md` §7): Welcome with the address of a first server,
// and the account steps (server password, sign in or create an account, name a new server). One
// centred column on the app's background: no cards, no step counter, no explanatory paragraphs;
// feedback is one short line in danger, and a busy step keeps its fields and spins in its button.
// What each step does is `AccountShell`'s and the SDK's.

package io.github.chriexpe.papo.compose.ui.onboarding

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.Avatar
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.Forum
import io.github.chriexpe.papo.compose.ui.icons.Language
import io.github.chriexpe.papo.compose.ui.navigation.AuthStep
import io.github.chriexpe.papo.compose.ui.settings.LanguageSheet
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop

/** The column's widest: the screen keeps it in both its hosts (`docs/design.md` §7). */
private val COLUMN_WIDTH = 340.dp

/** The brand mark's side on Welcome, and the server's picture on the account steps. */
private val MARK = 56.dp

/** A link's touch target. */
private val LINK_HEIGHT = 44.dp

/** The headline against the display style: the one large text before an account. */
private const val HEADLINE_RATIO = 1.45f

@Composable
internal fun Welcome(
    opening: Boolean,
    error: String,
    clearError: () -> Unit,
    onRecovery: () -> Unit,
    onConnect: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var choosingLanguage by remember { mutableStateOf(false) }
    OnboardingScreen(Modifier.glassBackdrop(LocalHaze.current)) {
        OnboardingColumn {
            BrandMark()
            Spacer(Modifier.height(look.spaceXl))
            val display = look.type.display
            Text(
                ui(R.string.good_conversations_start_here),
                style =
                    display.copy(
                        fontSize = display.fontSize * HEADLINE_RATIO,
                        lineHeight = display.lineHeight * HEADLINE_RATIO,
                    ),
                color = colors.textPrimary,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(look.spaceMd))
            Text(
                ui(R.string.your_server_your_community),
                style = look.type.body,
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(look.spaceXl * 2))
            AddServerForm(
                opening,
                error,
                showHeading = false,
                onEdit = clearError,
                onConnect = onConnect,
            )
            Spacer(Modifier.height(look.spaceMd))
            OnboardingLink(ui(R.string.use_a_recovery_link), onRecovery)
        }
        // The language comes first: it is chosen before anything else needs reading.
        Row(
            Modifier.align(Alignment.TopEnd)
                .padding(look.spaceMd)
                .clip(look.pillShape)
                .clickable(role = Role.Button) { choosingLanguage = true }
                .heightIn(min = LINK_HEIGHT)
                .padding(horizontal = look.spaceMd),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
        ) {
            Icon(Icons.Outlined.Language, null, Modifier.size(18.dp), tint = colors.textSecondary)
            Text(ui(R.string.language), style = look.type.smallMedium, color = colors.textSecondary)
        }
    }
    if (choosingLanguage) LanguageSheet { choosingLanguage = false }
}

/** Papo's mark: the accent squircle with its line icon. */
@Composable
private fun BrandMark() {
    val colors = PapoTheme.colors
    Box(
        Modifier.size(MARK)
            .clip(RoundedCornerShape(PapoTheme.look.pillCorner(MARK)))
            .background(colors.accent),
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.Outlined.Forum, null, Modifier.size(28.dp), tint = colors.accentOn)
    }
}

/**
 * The server's address and Connect. On Welcome it follows the headline; in the app it fills the Add
 * server sheet under its title. The feedback line sits under the field; [onEdit] lets the host
 * clear it as the address changes.
 */
@Composable
internal fun AddServerForm(
    opening: Boolean,
    error: String,
    modifier: Modifier = Modifier,
    showHeading: Boolean = true,
    onEdit: () -> Unit = {},
    onConnect: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var address by rememberSaveable { mutableStateOf("") }
    val keyboard = LocalSoftwareKeyboardController.current
    val ready = address.isNotBlank() && !opening
    val connect = {
        keyboard?.hide()
        onConnect(address.trim())
    }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(look.spaceMd)) {
        if (showHeading)
            Text(
                ui(R.string.add_a_server),
                style = look.type.sheetTitle,
                color = colors.textPrimary,
            )
        WellField(
            address,
            {
                address = it
                onEdit()
            },
            ui(R.string.server_address),
            enabled = !opening,
            keyboard =
                KeyboardOptions(
                    keyboardType = KeyboardType.Uri,
                    autoCorrectEnabled = false,
                    imeAction = ImeAction.Go,
                ),
            actions = KeyboardActions(onGo = { if (ready) connect() }),
        )
        if (error.isNotBlank()) FeedbackLine(error)
        SheetButton(
            ui(R.string.connect),
            onClick = connect,
            container = colors.accent,
            content = colors.accentOn,
            modifier = Modifier.fillMaxWidth(),
            enabled = ready,
            busy = opening,
        )
    }
}

@Composable
internal fun Authentication(
    name: String,
    address: String,
    step: AuthStep,
    busy: Boolean,
    error: String,
    onBack: () -> Unit,
    onSwitch: () -> Unit,
    onRecovery: () -> Unit,
    onUnlock: (password: String) -> Unit,
    onCreateServer: (name: String) -> Unit,
    onSignIn: (username: String, password: String, register: Boolean) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val locked = step == AuthStep.Locked
    val naming = step == AuthStep.NameServer
    // The server name starts empty rather than keeping the username typed on the step before.
    var username by rememberSaveable(address, naming) { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var revealed by remember { mutableStateOf(false) }
    var register by rememberSaveable(address) { mutableStateOf(false) }
    val ready =
        !busy &&
            when {
                locked -> password.isNotBlank()
                naming -> username.isNotBlank()
                register -> username.isNotBlank() && newPasswordAccepted(password)
                else -> username.isNotBlank() && password.isNotBlank()
            }
    val submit = {
        when {
            locked -> onUnlock(password)
            naming -> onCreateServer(username)
            else -> onSignIn(username, password, register)
        }
        password = ""
    }
    OnboardingScreen {
        OnboardingColumn {
            Avatar(name, Modifier.size(MARK))
            Spacer(Modifier.height(look.spaceMd))
            Text(
                name,
                style = look.type.display,
                color = colors.textPrimary,
                textAlign = TextAlign.Center,
            )
            Text(
                address,
                style = look.type.small,
                color = colors.textMuted,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(look.spaceXl * 2))
            if (step == AuthStep.Starting) {
                CircularProgressIndicator(
                    Modifier.size(24.dp),
                    color = colors.accent,
                    strokeWidth = 2.dp,
                )
                Spacer(Modifier.height(look.spaceMd))
                Text(
                    ui(R.string.connecting_to_your_server),
                    style = look.type.small,
                    color = colors.textSecondary,
                )
            } else
                Column(
                    Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(look.spaceMd),
                ) {
                    if (!locked)
                        WellField(
                            username,
                            { username = it },
                            ui(if (naming) R.string.server_name else R.string.username),
                            enabled = !busy,
                            keyboard =
                                KeyboardOptions(
                                    autoCorrectEnabled = false,
                                    imeAction = if (naming) ImeAction.Done else ImeAction.Next,
                                ),
                            actions = KeyboardActions(onDone = { if (ready) submit() }),
                        )
                    if (!naming)
                        WellField(
                            password,
                            { password = it },
                            ui(if (locked) R.string.server_password else R.string.password),
                            enabled = !busy,
                            password = !revealed,
                            keyboard =
                                KeyboardOptions(
                                    keyboardType = KeyboardType.Password,
                                    imeAction = ImeAction.Done,
                                ),
                            actions = KeyboardActions(onDone = { if (ready) submit() }),
                            trailing = {
                                OnboardingLink(
                                    uiLabel(if (revealed) "Hide" else "Show"),
                                    {
                                        revealed = !revealed
                                    },
                                )
                            },
                        )
                    if (register && !locked && !naming) NewPasswordRule()
                    if (error.isNotBlank()) FeedbackLine(error)
                    SheetButton(
                        when {
                            locked -> ui(R.string.unlock_server)
                            naming -> ui(R.string.create_server)
                            register -> ui(R.string.create_account)
                            else -> ui(R.string.sign_in)
                        },
                        onClick = submit,
                        container = colors.accent,
                        content = colors.accentOn,
                        modifier = Modifier.fillMaxWidth(),
                        enabled = ready,
                        busy = busy,
                    )
                }
            Spacer(Modifier.height(look.spaceMd))
            if (step == AuthStep.Credentials) {
                OnboardingLink(
                    ui(
                        if (register) R.string.already_have_an_account_sign_in
                        else R.string.new_here_create_an_account
                    ),
                    { register = !register },
                )
                OnboardingLink(ui(R.string.use_a_recovery_link), onRecovery)
            }
            Spacer(Modifier.height(look.spaceXl))
            OnboardingLink(ui(R.string.connect_to_another_server), onSwitch, quiet = true)
            OnboardingLink(ui(R.string.your_servers), onBack, quiet = true)
        }
    }
}

/** The whole window on the conversation background, clear of the bars and the keyboard. */
@Composable
private fun OnboardingScreen(
    modifier: Modifier = Modifier,
    content: @Composable androidx.compose.foundation.layout.BoxScope.() -> Unit,
) {
    Box(
        Modifier.fillMaxSize()
            .background(PapoTheme.colors.surfaceContent)
            .then(modifier)
            .imePadding()
            .statusBarsPadding()
            .navigationBarsPadding(),
        content = content,
    )
}

/**
 * The centred column the screens before an account share (Welcome, the account steps, account
 * recovery): its width kept, scrolling when the text is large.
 */
@Composable
internal fun OnboardingColumn(content: @Composable ColumnScope.() -> Unit) {
    Box(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            Modifier.widthIn(max = COLUMN_WIDTH)
                .fillMaxWidth()
                .padding(horizontal = PapoTheme.look.spaceXl, vertical = 64.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            content = content,
        )
    }
}

/** The step's one line of feedback, in danger. */
@Composable
internal fun FeedbackLine(text: String) {
    Text(
        text,
        Modifier.fillMaxWidth(),
        style = PapoTheme.look.type.small,
        color = PapoTheme.colors.danger,
        textAlign = TextAlign.Center,
    )
}

/** A secondary action as a link: in the link colour, or [quiet] in the secondary text. */
@Composable
private fun OnboardingLink(text: String, onClick: () -> Unit, quiet: Boolean = false) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Text(
        text,
        Modifier.clip(look.pillShape)
            .clickable(role = Role.Button, onClick = onClick)
            .heightIn(min = LINK_HEIGHT)
            .padding(horizontal = look.spaceLg)
            .wrapContentHeight(Alignment.CenterVertically),
        style = look.type.smallMedium,
        color = if (quiet) colors.textSecondary else colors.link,
        textAlign = TextAlign.Center,
    )
}
