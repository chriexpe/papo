@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.settings

import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import io.github.chriexpe.papo.compose.PapoApplication
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.notifications.DeliveryNotifications
import io.github.chriexpe.papo.compose.notifications.PushStatus
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.rememberAccountSwitches
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.NotificationsActive
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/**
 * Settings › Notifications as row groups (papo-compose-design §8.1): Message notifications is this
 * phone's switch for the account (the SDK's phone layer, Christian 2026-12-11), then Android's
 * permission and settings, and how messages reach the phone. Which messages notify is the SDK's
 * policy.
 */
@Composable
internal fun NotificationSettings(scope: AccountScope, onBack: () -> Unit) {
    val context = LocalContext.current
    val push = (context.applicationContext as PapoApplication).notifications.push
    val delivery by push.status.collectAsState()
    val coroutines = rememberCoroutineScope()
    val lifecycle = androidx.lifecycle.compose.LocalLifecycleOwner.current.lifecycle
    val settings = scope.phoneSettings
    val accountEnabled = rememberAccountSwitches(scope)?.enabled
    var saving by remember { mutableStateOf(false) }
    var available by remember { mutableStateOf(DeliveryNotifications.available(context)) }
    val permission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
            available = DeliveryNotifications.available(context)
            push.refreshPermission()
        }
    LaunchedEffect(lifecycle) {
        lifecycle.currentStateFlow.collect {
            if (it.isAtLeast(androidx.lifecycle.Lifecycle.State.RESUMED))
                available = DeliveryNotifications.available(context)
        }
    }
    fun setEnabled(on: Boolean) {
        val current = settings ?: return
        saving = true
        coroutines.launch {
            val notifications = scope.session.notifications()
            try {
                notifications.setSettings(current.copy(enabled = on))
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (_: Exception) {
                // The switch shows what the SDK holds.
            } finally {
                notifications.release()
                saving = false
            }
        }
    }
    val phoneOn = settings?.enabled
    fun openAndroidSettings() {
        context.startActivity(
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        )
    }
    SettingsPage(
        ui(R.string.notifications),
        onBack,
        Modifier.testTag("notification-settings"),
        scope = ui(R.string.scope_device),
    ) {
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.message_notifications),
                    summary = ui(R.string.notifications_description),
                    // Until the SDK says, the switch waits; a change goes one at a time.
                    end =
                        RowEnd.Switch(phoneOn == true, enabled = phoneOn != null && !saving) {
                            setEnabled(it)
                        },
                    target = "notifications-enabled",
                )
            }
        }
        RowGroup(label = ui(R.string.android_group)) {
            row {
                SettingRow(
                    if (available) ui(R.string.android_notifications_allowed)
                    else ui(R.string.allow_android_notifications),
                    summary = ui(R.string.manage_permission_sound_and_notification_channels),
                    icon = Icons.Outlined.NotificationsActive,
                    end = RowEnd.Opens(),
                    target = "notification-permission",
                    onClick = {
                        if (
                            Build.VERSION.SDK_INT >= 33 &&
                                context.checkSelfPermission(
                                    android.Manifest.permission.POST_NOTIFICATIONS
                                ) != android.content.pm.PackageManager.PERMISSION_GRANTED
                        )
                            permission.launch(android.Manifest.permission.POST_NOTIFICATIONS)
                        else openAndroidSettings()
                    },
                )
            }
            row {
                SettingRow(
                    ui(R.string.android_notification_settings),
                    summary = ui(R.string.choose_sound_vibration_and_lock_screen_visibility),
                    icon = Icons.Outlined.Settings,
                    end = RowEnd.Opens(),
                    onClick = ::openAndroidSettings,
                )
            }
        }
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.background_delivery),
                    summary =
                        when {
                            phoneOn == false -> ui(R.string.notifications_are_off_on_this_device)
                            !available -> ui(R.string.allow_android_notifications_to_receive_alerts)
                            accountEnabled == false -> ui(R.string.server_notifications_disabled)
                            else ->
                                when (delivery[scope.account]) {
                                    PushStatus.Retryable -> ui(R.string.push_retryable)
                                    PushStatus.Registered -> ui(R.string.push_registered)
                                    PushStatus.Uncertain -> ui(R.string.push_uncertain)
                                    PushStatus.OtherAccount -> ui(R.string.push_other_account)
                                    else -> ui(R.string.push_unavailable_description)
                                }
                        },
                    target = "notification-delivery",
                    onClick =
                        if (
                            delivery[scope.account] == PushStatus.Retryable &&
                                available &&
                                phoneOn == true &&
                                accountEnabled != false
                        ) {
                            { push.retry(scope.account) }
                        } else null,
                )
            }
        }
        SettingsNote(ui(R.string.notification_preferences_description))
    }
}
