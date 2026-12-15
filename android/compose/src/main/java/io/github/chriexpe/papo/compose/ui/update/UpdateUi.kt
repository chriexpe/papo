@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.update

import android.os.Build
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.work.*
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.icons.Download
import io.github.chriexpe.papo.compose.ui.icons.SystemUpdateAlt
import io.github.chriexpe.papo.compose.ui.media.activity
import io.github.chriexpe.papo.compose.update.AppUpdates

internal val LocalAppUpdates = staticCompositionLocalOf<AppUpdates?> { null }

/** Leaves the original header layout untouched when there is no update. */
@Composable
internal fun UpdateIndicator(modifier: Modifier = Modifier, fallback: @Composable () -> Unit = {}) {
    val updates = LocalAppUpdates.current
    if (updates == null) {
        fallback()
        return
    }
    val status by updates.status.collectAsStateWithLifecycle()
    if (status.release == null) {
        fallback()
        return
    }
    IconButton(
        onClick = { updates.sheetOpen = true },
        modifier = modifier.testTag("available-update"),
    ) {
        if (status.downloading) CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp)
        else
            Icon(
                if (status.ready) Icons.Outlined.SystemUpdateAlt else Icons.Outlined.Download,
                ui(R.string.update_available),
                tint = MaterialTheme.colorScheme.primary,
            )
    }
}

@Composable
internal fun UpdateSheet(updates: AppUpdates) {
    val status by updates.status.collectAsStateWithLifecycle()
    val release = status.release ?: return
    if (!updates.sheetOpen) return
    val activity = LocalActivity.current
    val height = LocalConfiguration.current.screenHeightDp.dp * 0.8f
    ModalBottomSheet(
        onDismissRequest = { updates.sheetOpen = false },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            Modifier.fillMaxWidth()
                .heightIn(max = height)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp)
                .navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Text(ui(R.string.update_available), style = MaterialTheme.typography.titleLarge)
            Text(
                "Papo v${release.version}",
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.SemiBold,
            )
            Text(
                release.notes.ifBlank { ui(R.string.update_no_notes) },
                style = MaterialTheme.typography.bodyMedium,
            )
            if (status.downloading) {
                val total = status.total
                if (total != null && total > 0)
                    LinearProgressIndicator(
                        progress = { (status.downloaded.toFloat() / total).coerceIn(0f, 1f) },
                        modifier = Modifier.fillMaxWidth(),
                    )
                else LinearProgressIndicator(Modifier.fillMaxWidth())
                Text(ui(R.string.update_downloading))
            }
            if (status.ready) Text(ui(R.string.update_ready))
            status.error?.let {
                Text(it, color = MaterialTheme.colorScheme.error)
            }
            Button(
                onClick = {
                    if (status.ready) activity?.let(updates::install) else updates.download()
                },
                enabled = !status.downloading && activity != null,
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("update-primary"),
            ) {
                Icon(
                    if (status.ready) Icons.Outlined.SystemUpdateAlt else Icons.Outlined.Download,
                    null,
                )
                Spacer(Modifier.width(8.dp))
                Text(
                    if (status.ready) ui(R.string.update_install) else ui(R.string.update_download)
                )
            }
            if (
                status.ready &&
                    activity != null &&
                    Build.VERSION.SDK_INT >= 26 &&
                    !activity.packageManager.canRequestPackageInstalls()
            ) {
                Text(
                    ui(R.string.update_permission),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            TextButton(
                onClick = updates::ignoreVersion,
                enabled = !status.downloading,
                modifier = Modifier.align(Alignment.CenterHorizontally).testTag("ignore-update"),
            ) {
                Text(ui(R.string.update_ignore_version))
            }
            Spacer(Modifier.height(12.dp))
        }
    }
}
