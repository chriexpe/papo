@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

internal val LocalSettingTarget = compositionLocalOf { "" }

/** A slider as a row of its block, as the rows around it; [target] is its search target. */
@Composable
internal fun sliderRow(target: String): Modifier {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    return Modifier.clip(rowShape())
        .background(colors.surfaceTile)
        .then(settingTarget(target))
        .padding(horizontal = look.spaceLg, vertical = look.spaceMd)
        .testTag(target)
}

@Composable
internal fun settingTarget(id: String): Modifier {
    val selected = id.isNotBlank() && LocalSettingTarget.current == id
    val requester = remember { BringIntoViewRequester() }
    var highlighted by remember { mutableStateOf(false) }
    LaunchedEffect(selected) {
        if (selected) {
            withFrameNanos {}
            requester.bringIntoView()
            highlighted = true
            kotlinx.coroutines.delay(2200)
            highlighted = false
        }
    }
    // The row a search led to is lit on `surface.selected` for a moment; its row clips the shape.
    val lit by
        androidx.compose.animation.animateColorAsState(
            if (highlighted) PapoTheme.colors.surfaceSelected else Color.Transparent,
            PapoTheme.motion.fade(),
            label = "setting target",
        )
    return Modifier.bringIntoViewRequester(requester).background(lit, RoundedCornerShape(14.dp))
}

@Composable
internal fun SettingsHeader(
    title: String,
    onBack: () -> Unit,
    close: Boolean = false,
    enabled: Boolean = true,
    actions: @Composable RowScope.() -> Unit = {},
) {
    Row(
        Modifier.fillMaxWidth()
            .statusBarsPadding()
            .padding(
                horizontal = LocalUiDimensions.current.floatingPadding,
                vertical = LocalUiDimensions.current.rowVerticalPadding,
            ),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        GlassPill {
            IconButton(enabled = enabled, onClick = onBack) {
                Icon(
                    if (close) Icons.Outlined.Close else Icons.Outlined.ArrowBack,
                    if (close) ui(R.string.close_server_settings)
                    else ui(R.string.back_from_1_s, title),
                )
            }
        }
        Text(
            title,
            Modifier.weight(1f).padding(horizontal = 16.dp),
            style = MaterialTheme.typography.headlineSmall,
            fontWeight = FontWeight.SemiBold,
        )
        actions()
    }
}

/** A failure as one line in danger, with Try again when [retry] can repeat it. */
@Composable
internal fun SettingsError(message: String, retry: (() -> Unit)? = null) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Row(
        Modifier.fillMaxWidth().padding(horizontal = look.spaceMd).semantics {
            liveRegion = LiveRegionMode.Polite
        },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(message, Modifier.weight(1f), style = look.type.small, color = colors.danger)
        if (retry != null)
            TextButton(onClick = retry) {
                Text(ui(R.string.try_again), style = look.type.smallMedium, color = colors.link)
            }
    }
}
