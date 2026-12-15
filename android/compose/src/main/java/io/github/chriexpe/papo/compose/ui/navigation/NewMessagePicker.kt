// New message (papo-compose-design §2.2, Christian 2026-12-13): Direct's header pill grows into a
// "Find someone" well and the people the SDK finds across every signed-in account
// (`directCandidates`), over a scrim on the conversations. A row opens or reopens the conversation
// with that person from that row's account; Back, ✕ or a tap on the scrim closes it. Owns the
// grown pill and its query; the people and their order are the SDK's, and opening the
// conversation is the shell's.

package io.github.chriexpe.papo.compose.ui.navigation

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAccountId
import com.papo.sdk.generated.FfiDirectCandidate
import com.papo.sdk.generated.directCandidates
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.SearchWell
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.userNameColor
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** The scrim over the conversations while the pill is grown (the sheets' veil). */
private val SCRIM = Color.Black.copy(alpha = 0.45f)

/**
 * The grown pill, drawn over Direct's header in the same place, with the scrim under it. [open]
 * shows it; [onPick] receives the chosen person's account and id after it closes.
 */
@Composable
internal fun NewMessagePicker(
    open: Boolean,
    scopes: Map<FfiAccountId, AccountScope>,
    serverNames: Map<FfiAccountId, String>,
    showServers: Boolean,
    onClose: () -> Unit,
    onPick: (FfiAccountId, String) -> Unit,
) {
    BackHandler(open, onClose)
    AnimatedVisibility(
        open,
        enter = fadeIn(PapoTheme.motion.fade()),
        exit = fadeOut(PapoTheme.motion.exit()),
    ) {
        Box(
            Modifier.fillMaxSize()
                .background(SCRIM)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClickLabel = ui(R.string.close),
                    onClick = onClose,
                )
                .testTag("new-message-scrim")
        )
    }
    AnimatedVisibility(
        open,
        enter =
            expandVertically(PapoTheme.motion.grow(), expandFrom = Alignment.Top) +
                fadeIn(PapoTheme.motion.fade()),
        exit =
            shrinkVertically(PapoTheme.motion.exit(), shrinkTowards = Alignment.Top) +
                fadeOut(PapoTheme.motion.exit()),
    ) {
        // Above the keyboard, so every person the list holds can be scrolled to.
        Box(Modifier.fillMaxSize().imePadding()) {
            NewMessagePill(scopes, serverNames, showServers, onClose) { account, user ->
                onClose()
                onPick(account, user)
            }
        }
    }
}

@Composable
private fun NewMessagePill(
    scopes: Map<FfiAccountId, AccountScope>,
    serverNames: Map<FfiAccountId, String>,
    showServers: Boolean,
    onClose: () -> Unit,
    onPick: (FfiAccountId, String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var query by rememberSaveable { mutableStateOf("") }
    var found by remember { mutableStateOf<List<FfiDirectCandidate>>(emptyList()) }
    val sessions = scopes.values.map { it.session }
    LaunchedEffect(query, sessions) {
        // The SDK reads every account's roster; off the main thread, newest query wins.
        found = withContext(Dispatchers.Default) { directCandidates(sessions, query) }
    }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    val listHeight = LocalConfiguration.current.screenHeightDp.dp * 0.55f
    GlassPill(
        Modifier.fillMaxWidth()
            .statusBarsPadding()
            .padding(horizontal = look.spaceLg, vertical = look.spaceMd)
            .testTag("new-message"),
        shape = RoundedCornerShape(look.pillCorner(54.dp)),
    ) {
        Column(
            Modifier.padding(look.spaceSm),
            verticalArrangement = Arrangement.spacedBy(look.spaceXs),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    ui(R.string.new_message),
                    Modifier.weight(1f)
                        .padding(start = look.spaceMd, top = look.spaceSm, bottom = look.spaceXs)
                        .semantics { heading() },
                    style = look.type.title,
                    color = colors.textPrimary,
                )
                IconButton(onClose, Modifier.testTag("new-message-close")) {
                    Icon(Icons.Outlined.Close, ui(R.string.close), tint = colors.textSecondary)
                }
            }
            SearchWell(
                query,
                { query = it },
                ui(R.string.find_someone),
                ui(R.string.clear_search),
                fieldModifier = Modifier.focusRequester(focus).testTag("new-message-find"),
                height = 44.dp,
            )
            Text(
                ui(if (found.isEmpty()) R.string.no_one_found else R.string.people),
                Modifier.padding(start = look.spaceMd, top = look.spaceSm),
                style = look.type.small,
                color = colors.textMuted,
            )
            LazyColumn(
                Modifier.weight(1f, fill = false)
                    .heightIn(max = listHeight)
                    .testTag("new-message-people")
            ) {
                items(
                    found,
                    key = { "${it.account.serverId}/${it.account.userId}/${it.userId}" },
                ) { person ->
                    val scope = scopes[person.account] ?: return@items
                    CandidateRow(
                        scope,
                        person,
                        if (showServers) serverNames[person.account] else null,
                    ) {
                        onPick(person.account, person.userId)
                    }
                }
            }
        }
    }
}

/** One person: avatar, name, then "@username · server" (the server only when several are saved). */
@Composable
private fun CandidateRow(
    scope: AccountScope,
    person: FfiDirectCandidate,
    serverName: String?,
    onPick: () -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val detail =
        listOfNotNull(person.username?.let { "@$it" }, serverName?.takeIf { it.isNotEmpty() })
    Row(
        Modifier.fillMaxWidth()
            .heightIn(min = 56.dp)
            .clip(RoundedCornerShape(14.dp))
            .clickable(onClick = onPick)
            .padding(horizontal = look.spaceMd)
            .testTag("new-message-${person.account.serverId}-${person.userId}"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
    ) {
        CompositionLocalProvider(LocalAccountScope provides scope) {
            UserAvatar(person.userId, person.name, Modifier.size(36.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(
                person.name,
                color = userNameColor(person.userId),
                style = look.type.body,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (detail.isNotEmpty())
                Text(
                    detail.joinToString(" · "),
                    style = look.type.small,
                    color = colors.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
        }
    }
}
