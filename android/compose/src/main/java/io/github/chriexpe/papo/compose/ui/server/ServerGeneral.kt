@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.server

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.SecretBytes
import com.papo.sdk.generated.FfiPatchServerRequest
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.LocalHaze
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.TextSettingSheet
import io.github.chriexpe.papo.compose.ui.conversation.SheetLabel
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.media.EditorPicture
import io.github.chriexpe.papo.compose.ui.media.ImageEditor
import io.github.chriexpe.papo.compose.ui.media.ImageUse
import io.github.chriexpe.papo.compose.ui.media.stagePicture
import io.github.chriexpe.papo.compose.ui.settings.SettingsColumn
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.settingTarget
import io.github.chriexpe.papo.compose.ui.theme.glassBackdrop
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** A server name's longest length, in characters (the backend's). */
private const val SERVER_NAME_MOST = 32

/** A server password's shortest length, in characters. */
private const val SERVER_PASSWORD_LEAST = 8

/** Which of the General page's sheets is open. */
private enum class GeneralSheet {
    Name,
    /** Going private: the password the server will then ask for. */
    MakePrivate,
    Password,
}

/**
 * Server settings › General: the server's picture, name and access, each saved on its own
 * (`patchServer` sends only what changed, so a new name never touches the picture, access or
 * password). Text opens a sheet with its own Save (papo-compose-design §8.1); Access is Public ·
 * Private, and going private asks for the password the server will need. The picture is framed in
 * the image editor and cut and uploaded by the SDK.
 */
@Composable
internal fun GeneralServerSettings(
    scope: AccountScope,
    identity: ServerIdentity,
    calls: AdminCalls,
) {
    val server = scope.metadata?.server
    val savedName = server?.name ?: identity.name
    val savedPublic = server?.public != false
    var sheet by remember { mutableStateOf<GeneralSheet?>(null) }
    var picture by remember { mutableStateOf<EditorPicture?>(null) }
    val context = LocalContext.current
    val coroutines = rememberCoroutineScope()
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            if (uri == null) return@rememberLauncherForActivityResult
            coroutines.launch {
                try {
                    picture = scope.stagePicture(context, uri)
                } catch (cancellation: CancellationException) {
                    throw cancellation
                } catch (_: Exception) {
                    calls.error = ui(R.string.couldn_t_open_this_picture)
                }
            }
        }
    suspend fun patch(name: String? = null, password: String? = null, public: Boolean? = null) {
        scope.session
            .operations()
            .patchServer(
                FfiPatchServerRequest(
                    name = name,
                    iconBlob = null,
                    iconFormat = null,
                    password = password?.let { SecretBytes(it.toByteArray()) },
                    public = public,
                )
            )
    }
    SettingsColumn(Modifier.glassBackdrop(LocalHaze.current).testTag("server-general-settings")) {
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.server_picture),
                    summary = ui(R.string.crop_and_preview_before_saving),
                    leading = { ServerIcon(identity.name, identity.icon, Modifier.size(36.dp)) },
                    end = RowEnd.Opens(),
                    target = "server-icon",
                    onClick = {
                        picker.launch(arrayOf("image/png", "image/jpeg", "image/gif", "image/webp"))
                    },
                )
            }
            row {
                SettingRow(
                    ui(R.string.server_name),
                    summary = savedName,
                    end = RowEnd.Edit,
                    target = "server-name",
                    onClick = { sheet = GeneralSheet.Name },
                )
            }
        }
        SheetLabel(ui(R.string.server_access))
        SegmentedControl(
            listOf(true, false),
            savedPublic,
            label = {
                if (it) ui(R.string.public_server_label) else ui(R.string.private_server_label)
            },
            onSelect = { public ->
                if (public == savedPublic) return@SegmentedControl
                // Going private needs the password at once; going public needs nothing.
                if (!public) sheet = GeneralSheet.MakePrivate
                else calls.run(ui(R.string.server_saved)) { patch(public = true) }
            },
            enabled = !calls.busy,
            modifier = Modifier.then(settingTarget("server-access")),
        )
        SettingsNote(ui(R.string.private_servers_require_a_server_password))
        if (!savedPublic)
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.server_password),
                        summary = "••••••••",
                        end = RowEnd.Edit,
                        target = "server-password",
                        onClick = { sheet = GeneralSheet.Password },
                    )
                }
            }
    }
    val close = { sheet = null }
    val passwordRule = { text: String ->
        ui(R.string.use_at_least_eight_characters).takeIf {
            text.codePointCount(0, text.length) < SERVER_PASSWORD_LEAST
        }
    }
    when (sheet) {
        GeneralSheet.Name ->
            TextSettingSheet(
                title = ui(R.string.server_name),
                initial = savedName,
                placeholder = ui(R.string.server_name),
                onSave = {
                    patch(name = it.trim())
                    calls.note(ui(R.string.server_saved))
                },
                onDismiss = close,
                validate = { text ->
                    val trimmed = text.trim()
                    ui(R.string.server_name_rule, SERVER_NAME_MOST).takeIf {
                        trimmed.isEmpty() ||
                            trimmed.codePointCount(0, trimmed.length) > SERVER_NAME_MOST
                    }
                },
            )
        GeneralSheet.MakePrivate ->
            TextSettingSheet(
                title = ui(R.string.server_password),
                initial = "",
                placeholder = ui(R.string.server_password),
                note = ui(R.string.private_servers_require_a_server_password),
                secret = true,
                onSave = {
                    patch(password = it, public = false)
                    calls.note(ui(R.string.server_saved))
                },
                onDismiss = close,
                validate = passwordRule,
            )
        GeneralSheet.Password ->
            TextSettingSheet(
                title = ui(R.string.server_password),
                initial = "",
                placeholder = ui(R.string.server_password),
                secret = true,
                onSave = {
                    patch(password = it)
                    calls.note(ui(R.string.server_saved))
                },
                onDismiss = close,
                validate = passwordRule,
            )
        null -> {}
    }
    picture?.let { chosen ->
        ImageEditor(
            chosen,
            ImageUse.ServerImage,
            onDismiss = {
                picture = null
                chosen.staged.release()
            },
        ) { edit ->
            scope.session
                .operations()
                .updateServerImage(chosen.staged, edit.turns.toUByte(), edit.crop)
            calls.note(ui(R.string.server_picture_updated))
        }
    }
}
