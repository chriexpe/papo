// A channel's long-press sheet: notifications, mute, mark as read. What each writes is the SDK's.

@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiChannelItem
import com.papo.sdk.generated.FfiChannelKind
import com.papo.sdk.generated.FfiChannelMute
import com.papo.sdk.generated.FfiChannelNotificationMode
import com.papo.sdk.generated.FfiUpdateChannelUserSettingRequest
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.notifications.DeliveryNotifications
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.icons.DoneAll
import io.github.chriexpe.papo.compose.ui.icons.NotificationsActive
import io.github.chriexpe.papo.compose.ui.navigation.nowMicros
import io.github.chriexpe.papo.compose.ui.server.NOTIFY_MODES
import io.github.chriexpe.papo.compose.ui.server.labelId
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.labelId
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** Mute for's lengths (papo-compose-design §3); Always mutes until turned back on. */
private enum class MuteLength(val labelId: Int, val ms: Long?) {
    Quarter(R.string.mute_15_min, 15L * 60_000),
    Hour(R.string.mute_1_h, 60L * 60_000),
    Eight(R.string.mute_8_h, 8L * 60 * 60_000),
    Day(R.string.mute_24_h, 24L * 60 * 60_000),
    Always(R.string.mute_always, null),
}

/** The backend's spelling of a mode, for `updateChannelSettings` (desktop's `NotifyMode`). */
internal fun FfiChannelNotificationMode.backend(): String =
    when (this) {
        FfiChannelNotificationMode.ALL -> "all"
        FfiChannelNotificationMode.MENTIONS -> "only_mentions"
        FfiChannelNotificationMode.OFF -> "off"
    }

/**
 * A channel's long-press sheet (papo-compose-design §3): its notification mode on the server
 * (desktop's server card writes it the same way) and a timed mute on this phone, both the SDK's, as
 * segmented controls, then Unmute and Mark as read as rows.
 */
@Composable
internal fun ChannelActionsSheet(
    scope: AccountScope,
    channel: FfiChannelItem,
    onDismiss: () -> Unit,
) {
    val coroutines = rememberCoroutineScope()
    val context = LocalContext.current
    val current = scope.channels.rows.items.firstOrNull { it.id == channel.id } ?: channel
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val mute = scope.channelMute(channel.id)
    fun setMode(value: FfiChannelNotificationMode) {
        if (busy) return
        busy = true
        error = ""
        coroutines.launch {
            try {
                scope.session
                    .operations()
                    .updateChannelSettings(
                        channel.id,
                        FfiUpdateChannelUserSettingRequest(value.backend()),
                    )
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                error = ui(R.string.notification_policy_failed)
            } finally {
                busy = false
            }
        }
    }
    fun setMute(value: FfiChannelMute?) {
        coroutines.launch {
            val notifications = scope.session.notifications()
            try {
                notifications.setChannelMute(channel.id, value)
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                // The control keeps showing what the SDK holds.
            } finally {
                notifications.release()
            }
        }
    }

    // The sheet closes at once, as before; the mark outlives it on the account's scope.
    fun markRead() {
        scope.work.launch {
            try {
                scope.session.markChannelRead(channel.id)
                DeliveryNotifications.clear(context, scope.account, channel.id)
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                // The badge keeps showing what the SDK holds.
            }
        }
    }

    var picked by remember(channel.id) { mutableStateOf<MuteLength?>(null) }
    val title =
        if (channel.kind == FfiChannelKind.VOICE) channel.name.orEmpty()
        else "#${channel.name.orEmpty()}"
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    PapoSheet(onDismiss = onDismiss, title = title, rows = true) {
        Column(
            Modifier.testTag("channel-actions"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            SheetLabel(ui(R.string.notifications))
            SegmentedControl(
                NOTIFY_MODES,
                current.notify,
                label = { ui(it.labelId) },
                onSelect = ::setMode,
                enabled = !busy,
                modifier = Modifier.testTag("channel-policy-menu"),
            )
            if (error.isNotBlank()) Text(error, style = look.type.small, color = colors.danger)
            SheetLabel(ui(R.string.mute_for))
            SegmentedControl(
                MuteLength.entries,
                // The SDK keeps when a mute ends, not the length picked: the pick stays shown
                // while the sheet is open, and the note says when it ends either way.
                when (mute) {
                    is FfiChannelMute.Indefinite -> MuteLength.Always
                    is FfiChannelMute.Until -> picked
                    else -> null
                },
                label = { ui(it.labelId) },
                onSelect = { length ->
                    picked = length
                    setMute(
                        length.ms?.let { FfiChannelMute.Until(nowMicros() + it * 1000) }
                            ?: FfiChannelMute.Indefinite
                    )
                },
                modifier = Modifier.testTag("channel-mute"),
            )
            when (mute) {
                is FfiChannelMute.Until -> MuteNote(muteEnds(mute.expiresAtUs / 1000))
                null -> {}
                else -> MuteNote(ui(R.string.mute_stays))
            }
            RowGroup {
                if (mute != null)
                    row {
                        SettingRow(
                            ui(R.string.unmute_channel),
                            icon = Icons.Outlined.NotificationsActive,
                            onClick = { setMute(null) },
                            modifier = Modifier.testTag("channel-unmute"),
                        )
                    }
                row {
                    SettingRow(
                        ui(R.string.mark_as_read),
                        icon = Icons.Outlined.DoneAll,
                        onClick = {
                            markRead()
                            onDismiss()
                        },
                        modifier = Modifier.testTag("channel-mark-read"),
                    )
                }
            }
        }
    }
}

/** A small label over a control in a sheet. */
@Composable
internal fun SheetLabel(text: String) {
    Text(
        text,
        Modifier.padding(start = PapoTheme.look.spaceXs, top = PapoTheme.look.spaceXs),
        style = PapoTheme.look.type.captionMedium,
        color = PapoTheme.colors.textMuted,
    )
}

/** When a timed mute ends: its time today, tomorrow's, or the day and time after that. */
private fun muteEnds(atMillis: Long): String {
    val day =
        java.time.Instant.ofEpochMilli(atMillis)
            .atZone(java.time.ZoneId.systemDefault())
            .toLocalDate()
    val today = java.time.LocalDate.now()
    val time = timeLabel(atMillis)
    return when (day) {
        today -> ui(R.string.mute_until, time)
        today.plusDays(1) -> ui(R.string.mute_until_tomorrow, time)
        else -> ui(R.string.mute_until_day, dayLabel(day), time)
    }
}

/** What a mute does: when it ends, or that it stays (§13 `mute.until`, `mute.stays`). */
@Composable
private fun MuteNote(text: String) {
    Text(
        text,
        Modifier.padding(horizontal = PapoTheme.look.spaceXs),
        style = PapoTheme.look.type.small,
        color = PapoTheme.colors.textMuted,
    )
}
