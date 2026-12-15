package io.github.chriexpe.papo.compose.ui.call

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ArrowBack
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.call.CallPerson
import io.github.chriexpe.papo.compose.call.spotlightNow
import io.github.chriexpe.papo.compose.call.stagePictures
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.LocalOpenProfile
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SegmentedSize
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.ConversationScreen
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ChatBubbleOutline
import io.github.chriexpe.papo.compose.ui.icons.ExpandMore
import io.github.chriexpe.papo.compose.ui.icons.PeopleOutline
import io.github.chriexpe.papo.compose.ui.icons.VolumeUp
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The call screen's two sides (papo-compose-design §7.4). */
internal enum class CallSide {
    Chat,
    Call,
}

/**
 * A call channel's screen (papo-compose-design §7.4, §7.6): its header with Chat · Call, then the
 * call or the channel's conversation. It opens on the Call side, where joining is an explicit
 * press; a jump to a message opens the Chat side. Back leaves the screen, the call going on.
 */
@Composable
internal fun CallScreen(
    scope: AccountScope,
    channelId: String,
    onBack: () -> Unit,
    onRevealingChannels: (Boolean) -> Unit,
    focusMessage: String? = null,
) {
    val devices = LocalCallDevices.current
    val image by callImageState()
    val joined = image?.takeIf { it.isIn(scope, channelId) }
    val people = joined?.people ?: scope.voice.people(channelId)
    var side by
        rememberSaveable(channelId) {
            mutableStateOf(if (focusMessage != null) CallSide.Chat else CallSide.Call)
        }
    val prefs = LocalClientPreferences.current
    var joinMicrophone by rememberSaveable(channelId) { mutableStateOf(!prefs.joinMicrophoneOff) }
    var joinCamera by rememberSaveable(channelId) { mutableStateOf(false) }
    var peopleSheet by remember { mutableStateOf(false) }
    var personSheet by remember { mutableStateOf<String?>(null) }
    val openProfile = LocalOpenProfile.current
    val navigation = LocalCallNavigation.current
    val calls = appCalls()
    val join = { devices?.join(scope.session, channelId, joinMicrophone, joinCamera) }
    val actions =
        CallStageActions(
            onJoinMicrophone = { joinMicrophone = !joinMicrophone },
            onJoinCamera = { joinCamera = !joinCamera },
            onJoin = { join() },
            onMicrophone = { joined?.let { devices?.microphone(it) } },
            onCamera = { joined?.let { devices?.camera(it) } },
            onSound = { joined?.let { devices?.sound(it) } },
            onLeave = { joined?.let { devices?.leave(it) } },
            onTryAgain = { join() },
            onPerson = { personSheet = it },
            onDismissNotice = { devices?.notice = null },
            onPeople = { peopleSheet = true },
            onFlipCamera = { joined?.let { devices?.flipCamera(it) } },
            onShare = { joined?.let { devices?.share(it) } },
        )

    val channelName = scope.channels.rows.items.firstOrNull { it.id == channelId }?.name.orEmpty()
    val serverName = scope.metadata?.server?.name.orEmpty()
    val header: @Composable BoxScope.((Dp) -> Unit) -> Unit = { onHeight ->
        CallHeader(
            joined = joined != null,
            side = side,
            onSide = { side = it },
            count = people.size,
            onBack = onBack,
            onPeople = { peopleSheet = true },
            onHeight = onHeight,
        )
    }
    when (side) {
        CallSide.Chat ->
            ConversationScreen(
                scope,
                channelId,
                onBack,
                onRevealingChannels,
                focusMessage = focusMessage,
                header = header,
            )
        CallSide.Call -> {
            BackHandler(onBack = onBack)
            HostsCallNotice(devices)
            // Sideways with pictures, the call goes fullscreen (§7.6).
            val pictures = joined?.let(::stagePictures).orEmpty()
            FollowSensor(on = pictures.isNotEmpty())
            var top by remember { mutableStateOf(90.dp) }
            // The call's window is wide too, but it is not the phone turned.
            if (
                joined != null &&
                    pictures.isNotEmpty() &&
                    landscape() &&
                    !LocalCallPicturesHidden.current
            )
                CallFullscreen(joined, spotlightNow(joined), actions)
            else
                Box(Modifier.fillMaxSize().background(PapoTheme.colors.surfaceContent)) {
                    CallStage(
                        place =
                            listOf(channelName, serverName)
                                .filter(String::isNotBlank)
                                .joinToString(" · "),
                        people = people,
                        call = joined,
                        mayJoin = scope.voice.mayJoin(channelId),
                        joinMicrophone = joinMicrophone,
                        joinCamera = joinCamera,
                        notice = devices?.notice,
                        actions = actions,
                        top = top,
                    )
                    header { top = it }
                }
        }
    }

    people
        .firstOrNull { it.userId == personSheet }
        ?.let { person ->
            CallPersonSheet(
                person,
                onVolume =
                    joined?.let { call ->
                        { volume -> calls?.setVolume(call.target, person.userId, volume) }
                    },
                onProfile = {
                    personSheet = null
                    openProfile(person.userId)
                },
                onMessage =
                    navigation?.let { nav ->
                        {
                            personSheet = null
                            nav.message(scope.account.serverId, scope.account.userId, person.userId)
                        }
                    },
                onDismiss = { personSheet = null },
            )
        }
    if (peopleSheet)
        CallPeopleSheet(
            people,
            onPerson = {
                peopleSheet = false
                actions.onPerson(it)
            },
            onDismiss = { peopleSheet = false },
        )
}

/**
 * The call screen's header pill (papo-compose-design §7.4): ⌄ to minimise while you are in the call
 * (← otherwise), Chat · Call in the title's place, then the people count, which lists them.
 */
@Composable
private fun BoxScope.CallHeader(
    joined: Boolean,
    side: CallSide,
    onSide: (CallSide) -> Unit,
    count: Int,
    onBack: () -> Unit,
    onPeople: () -> Unit,
    onHeight: (Dp) -> Unit,
) {
    val dimensions = LocalUiDimensions.current
    val density = LocalDensity.current
    val colors = PapoTheme.colors
    // Status symbols keep a quiet background above the pill, as the conversation's header does.
    Box(
        Modifier.align(Alignment.TopCenter)
            .fillMaxWidth()
            .height(WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 20.dp)
            .background(
                Brush.verticalGradient(
                    listOf(colors.surfaceContent, colors.surfaceContent, Color.Transparent)
                )
            )
    )
    Column(
        Modifier.align(Alignment.TopCenter)
            .statusBarsPadding()
            .padding(horizontal = dimensions.floatingPadding, vertical = 8.dp)
            .onSizeChanged {
                val height = with(density) { it.height.toDp() }
                onHeight(height + dimensions.floatingPadding * 2 + 8.dp)
            }
    ) {
        GlassPill(
            Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(PapoTheme.look.pillCorner(dimensions.headerHeight)),
        ) {
            Column {
                Row(
                    Modifier.fillMaxWidth().padding(dimensions.surfaceInset),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    IconButton(onClick = onBack) {
                        if (joined) Icon(Icons.Outlined.ExpandMore, ui(R.string.call_minimise))
                        else Icon(Icons.Outlined.ArrowBack, ui(R.string.back_to_conversations))
                    }
                    SegmentedControl(
                        CallSide.entries,
                        side,
                        label = {
                            ui(
                                if (it == CallSide.Chat) R.string.call_tab_chat
                                else R.string.call_tab_call
                            )
                        },
                        onSelect = onSide,
                        modifier = Modifier.weight(1f),
                        size = SegmentedSize.InPill,
                        leading = {
                            Icon(
                                if (it == CallSide.Chat) Icons.Outlined.ChatBubbleOutline
                                else Icons.Outlined.VolumeUp,
                                null,
                                Modifier.size(16.dp),
                            )
                        },
                    )
                    CallCapsule()
                    Row(
                        Modifier.heightIn(min = 44.dp)
                            .clip(PapoTheme.look.pillShape)
                            .clickable(role = Role.Button, onClick = onPeople)
                            .semantics(mergeDescendants = true) {
                                contentDescription = ui(R.string.call_people)
                            }
                            .padding(horizontal = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                    ) {
                        Icon(Icons.Outlined.PeopleOutline, null, Modifier.size(20.dp))
                        Text(
                            count.toString(),
                            style = PapoTheme.look.type.smallMedium,
                            color = colors.textPrimary,
                        )
                    }
                }
                // On the Chat side the call's controls are the header's second row (§7.4).
                if (side == CallSide.Chat) CallRowSlot()
            }
        }
    }
}

/** Everyone in the call as rows: the ringed avatar, the name, the marks; a row opens the person. */
@Composable
private fun CallPeopleSheet(
    people: List<CallPerson>,
    onPerson: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    PapoSheet(onDismiss, title = ui(R.string.call_people), rows = true) {
        if (people.isEmpty())
            Text(
                ui(R.string.call_nobody),
                Modifier.padding(16.dp),
                style = PapoTheme.look.type.body,
                color = PapoTheme.colors.textMuted,
            )
        else
            RowGroup {
                people.forEach { person ->
                    row {
                        SettingRow(
                            if (person.you) ui(R.string.call_you) else person.name,
                            leading = { CallAvatar(person, 28.dp) },
                            onClick = { onPerson(person.userId) },
                            trailing = { CallMarks(person) },
                        )
                    }
                }
            }
    }
}
