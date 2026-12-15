package io.github.chriexpe.papo.compose.ui.call

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.PapoApplication
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.AppCalls
import io.github.chriexpe.papo.compose.call.CallImage
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.flow.MutableStateFlow

/** Rows shown under a call channel before "{n} more" (docs/design.md §17.1). */
private const val SHOWN_PEOPLE = 5

/** A person row's height: the 44 touch target (papo-compose-design §3). */
private val PERSON_ROW = 44.dp

/** The app's call owner, from any screen. */
@Composable
internal fun appCalls(): AppCalls? =
    (LocalContext.current.applicationContext as? PapoApplication)?.calls

/** The running call's image, or null; a preview without the app has none. */
@Composable
internal fun callImageState(): State<CallImage?> {
    val calls = appCalls()
    val fallback = remember { MutableStateFlow<CallImage?>(null) }
    return (calls?.image ?: fallback).collectAsState()
}

/** Whether this image is [scope]'s account's call in [channelId]. */
internal fun CallImage.isIn(scope: AccountScope, channelId: String): Boolean =
    this.channelId == channelId &&
        target.serverId == scope.account.serverId &&
        target.userId == scope.account.userId

/**
 * Who is in a call channel, under its row (papo-compose-design §7.5, docs/design.md §17.1): a
 * ringed avatar, the name and the marks, up to five, then "{n} more", which opens the channel.
 * [indent] puts the avatars on the channel name's column.
 */
@Composable
internal fun CallChannelPeople(
    people: List<CallPerson>,
    indent: Dp,
    onPerson: (String) -> Unit,
    onMore: () -> Unit,
) {
    val colors = PapoTheme.colors
    val type = PapoTheme.look.type
    Column(Modifier.fillMaxWidth().padding(start = indent)) {
        people.take(SHOWN_PEOPLE).forEach { person ->
            val spoken = spokenPerson(person)
            Row(
                Modifier.fillMaxWidth()
                    .heightIn(min = PERSON_ROW)
                    .clip(RoundedCornerShape(PapoTheme.look.radiusControl))
                    .clickable { onPerson(person.userId) }
                    .semantics(mergeDescendants = true) { contentDescription = spoken }
                    .padding(end = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                CallAvatar(person, 22.dp)
                Text(
                    if (person.you) ui(R.string.call_you) else person.name,
                    Modifier.weight(1f),
                    style = type.body,
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                CallMarks(person)
            }
        }
        val hidden = people.size - SHOWN_PEOPLE
        if (hidden > 0)
            Text(
                ui(R.string.call_more, hidden),
                Modifier.fillMaxWidth()
                    .heightIn(min = PERSON_ROW)
                    .clip(RoundedCornerShape(PapoTheme.look.radiusControl))
                    .clickable(onClick = onMore)
                    .padding(start = 34.dp, top = 12.dp),
                style = type.small,
                color = colors.textMuted,
            )
    }
}
