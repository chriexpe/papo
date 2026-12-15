@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.settings

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiConnectionState
import com.papo.sdk.generated.FfiDiskReport
import io.github.chriexpe.papo.compose.BuildConfig
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.MediaImages
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.ConfirmSheet
import io.github.chriexpe.papo.compose.ui.common.Confirmation
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.Android
import io.github.chriexpe.papo.compose.ui.icons.Cloud
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.icons.Forum
import io.github.chriexpe.papo.compose.ui.icons.Storage
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** How a connection state reads under the server's name. */
private fun FfiConnectionState?.label(): String =
    when (this) {
        is FfiConnectionState.Online -> uiLabel("Online")
        is FfiConnectionState.Connecting,
        is FfiConnectionState.Backoff -> ui(R.string.reconnecting)
        else -> uiLabel("Offline")
    }

/**
 * Settings › Diagnostics as row groups: the account's connection (with Reconnect), the SDK's media
 * cache on this device (its measured size, and Clear for every signed-in account, as desktop does,
 * which asks first), and the app and Android versions.
 */
@Composable
internal fun DiagnosticSettings(
    account: AccountScope,
    serverName: String,
    measure: suspend () -> FfiDiskReport,
    clearMedia: suspend () -> Unit,
    onBack: () -> Unit,
    feedback: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val coroutines = rememberCoroutineScope()
    var bytes by remember { mutableStateOf<Long?>(null) }
    var clearing by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf(false) }
    val context = LocalContext.current
    suspend fun remeasure() {
        bytes = runCatching { measure().mediaBytes.toLong() }.getOrNull()
    }
    LaunchedEffect(Unit) { remeasure() }
    SettingsPage(
        ui(R.string.diagnostics),
        onBack,
        Modifier.testTag("diagnostic-settings"),
        scope = ui(R.string.scope_device),
    ) {
        RowGroup(label = ui(R.string.connection)) {
            row {
                SettingRow(
                    serverName,
                    summary = account.connection.label(),
                    icon = Icons.Outlined.Cloud,
                )
            }
            row {
                SettingRow(
                    ui(R.string.reconnect),
                    summary = ui(R.string.refresh_the_connection_and_server_state),
                    icon = Icons.Outlined.Refresh,
                    target = "reconnect",
                    onClick = { account.session.reconnect() },
                )
            }
        }
        RowGroup(label = ui(R.string.media_cache)) {
            row {
                SettingRow(
                    ui(R.string.media_cache),
                    summary =
                        bytes?.let {
                            ui(
                                R.string.media_cache_used,
                                android.text.format.Formatter.formatFileSize(context, it),
                            )
                        },
                    icon = Icons.Outlined.Storage,
                )
            }
            row {
                SettingRow(
                    ui(R.string.clear_media_cache),
                    summary =
                        ui(R.string.images_avatars_emoji_audio_and_video_can_be_fetched_again),
                    icon = Icons.Outlined.DeleteOutline,
                    target = "cache",
                    onClick = { if (!clearing) confirm = true },
                ) {
                    if (clearing)
                        CircularProgressIndicator(
                            Modifier.size(20.dp),
                            color = colors.textSecondary,
                            strokeWidth = 2.dp,
                        )
                }
            }
        }
        SettingsNote(ui(R.string.clear_cache_keeps_account_data))
        RowGroup(label = ui(R.string.about)) {
            row {
                SettingRow(
                    ui(R.string.papo_for_android),
                    summary =
                        ui(R.string.label_1_s_native_compose_papo_core, BuildConfig.VERSION_NAME),
                    icon = Icons.Outlined.Forum,
                    target = "version",
                )
            }
            row {
                SettingRow(
                    "Android ${Build.VERSION.RELEASE}",
                    summary = "API ${Build.VERSION.SDK_INT}",
                    icon = Icons.Outlined.Android,
                )
            }
            row {
                SettingRow(
                    ui(R.string.android_app_settings),
                    summary = ui(R.string.permissions_storage_and_system_preferences),
                    icon = Icons.Outlined.Settings,
                    end = RowEnd.Opens(),
                    target = "android",
                    onClick = {
                        try {
                            context.startActivity(
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.parse("package:${context.packageName}"),
                                )
                            )
                        } catch (_: Exception) {
                            feedback(ui(R.string.couldn_t_open_android_settings))
                        }
                    },
                )
            }
        }
    }
    if (confirm)
        ConfirmSheet(
            Confirmation(
                question = ui(R.string.clear_cached_media),
                message = ui(R.string.clear_cache_confirmation),
                action = ui(R.string.clear_cache),
            ),
            onConfirm = {
                confirm = false
                clearing = true
                coroutines.launch {
                    try {
                        clearMedia()
                        MediaImages.loader(context).memoryCache?.clear()
                        feedback(ui(R.string.media_cache_cleared))
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        feedback(ui(R.string.couldn_t_clear_cache))
                    } finally {
                        clearing = false
                        remeasure()
                    }
                }
            },
            onCancel = { confirm = false },
        )
}
