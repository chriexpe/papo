package io.github.chriexpe.papo.compose

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.material.icons.outlined.ChatBubbleOutline
import androidx.compose.material.icons.outlined.ExpandMore
import androidx.compose.material.icons.outlined.PeopleOutline
import androidx.compose.material.icons.outlined.VolumeUp
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

/** The call screen's two sides (papo-compose-design §7.4). */
internal enum class CallSide {
    Chat,
    Call,
}

/** How long a notice stays (docs/design.md §17.6). */
private const val NOTICE_MS = 4_000L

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
    val calls = appCalls()
    val context = LocalContext.current
    val image by callImageState()
    val joined = image?.takeIf { it.isIn(scope, channelId) }
    val people = joined?.people ?: scope.voice.people(channelId)
    var side by
        rememberSaveable(channelId) {
            mutableStateOf(if (focusMessage != null) CallSide.Chat else CallSide.Call)
        }
    var joinMicrophone by rememberSaveable(channelId) { mutableStateOf(true) }
    var joinCamera by rememberSaveable(channelId) { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    var soundSheet by remember { mutableStateOf(false) }
    var peopleSheet by remember { mutableStateOf(false) }
    val openProfile = LocalOpenProfile.current
    // A device problem the call reports comes up once, as a notice (docs/design.md §17.6).
    val notices = joined?.notices.orEmpty()
    var told by remember { mutableStateOf(emptySet<CallNotice>()) }
    LaunchedEffect(notices) {
        (notices - told).firstOrNull()?.let { notice = ui(it.text) }
        told = notices
    }
    LaunchedEffect(notice) {
        if (notice != null) {
            delay(NOTICE_MS)
            notice = null
        }
    }

    val current by rememberUpdatedState(joined)
    fun join() {
        val microphone = joinMicrophone && context.holds(Manifest.permission.RECORD_AUDIO)
        val camera = joinCamera && context.holds(Manifest.permission.CAMERA)
        if (calls?.join(scope.session, channelId, microphone, camera) == false)
            notice = ui(R.string.call_failed)
    }
    val joinPermissions =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
            // Joining never waits for a device: what was refused stays off (§17.6).
            if (joinMicrophone && !context.holds(Manifest.permission.RECORD_AUDIO))
                notice = ui(R.string.microphone_permission_description)
            else if (joinCamera && !context.holds(Manifest.permission.CAMERA))
                notice = ui(R.string.call_camera_permission)
            join()
        }
    val microphonePermission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
            val call = current ?: return@rememberLauncherForActivityResult
            if (allowed) calls?.setMicrophone(call.target, true)
            else notice = ui(R.string.microphone_permission_description)
        }
    val cameraPermission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
            val call = current ?: return@rememberLauncherForActivityResult
            if (allowed) calls?.setCamera(call.target, true)
            else notice = ui(R.string.call_camera_permission)
        }
    val actions =
        CallStageActions(
            onJoinMicrophone = { joinMicrophone = !joinMicrophone },
            onJoinCamera = { joinCamera = !joinCamera },
            onJoin = {
                val missing = buildList {
                    if (joinMicrophone && !context.holds(Manifest.permission.RECORD_AUDIO))
                        add(Manifest.permission.RECORD_AUDIO)
                    if (joinCamera && !context.holds(Manifest.permission.CAMERA))
                        add(Manifest.permission.CAMERA)
                }
                if (missing.isEmpty()) join() else joinPermissions.launch(missing.toTypedArray())
            },
            onMicrophone = {
                joined?.let { call ->
                    val on = !call.microphoneOn
                    if (on && !context.holds(Manifest.permission.RECORD_AUDIO))
                        microphonePermission.launch(Manifest.permission.RECORD_AUDIO)
                    else calls?.setMicrophone(call.target, on)
                }
            },
            onCamera = {
                joined?.let { call ->
                    val on = !call.cameraOn
                    if (on && !context.holds(Manifest.permission.CAMERA))
                        cameraPermission.launch(Manifest.permission.CAMERA)
                    else calls?.setCamera(call.target, on)
                }
            },
            onSound = { soundSheet = true },
            onLeave = { joined?.let { calls?.leave(it.target) } },
            onTryAgain = ::join,
            onPerson = openProfile,
            onDismissNotice = { notice = null },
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
            var top by remember { mutableStateOf(90.dp) }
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
                    notice = notice,
                    actions = actions,
                    top = top,
                )
                header { top = it }
            }
        }
    }

    if (soundSheet && joined != null) {
        val outputs by
            (calls?.outputs ?: remember { kotlinx.coroutines.flow.MutableStateFlow(emptyList()) })
                .collectAsState()
        val output by
            (calls?.output ?: remember { kotlinx.coroutines.flow.MutableStateFlow(null) })
                .collectAsState()
        CallSoundSheet(
            soundOff = joined.soundOff,
            outputs = outputs,
            current = output,
            onSoundOff = { off -> calls?.setSoundOff(joined.target, off) },
            onOutput = { calls?.route(it) },
            onDismiss = { soundSheet = false },
        )
    } else soundSheet = false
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

private fun Context.holds(permission: String): Boolean =
    checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

private val CallNotice.text: Int
    get() =
        when (this) {
            CallNotice.NoMicrophone -> R.string.call_no_mic
            CallNotice.CameraBusy -> R.string.call_camera_busy
            CallNotice.CameraFailed -> R.string.call_camera_failed
        }
