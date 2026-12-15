// The bottom sheet (papo-compose-design §4): what you pick or adjust opens here. Owns the anatomy
// (grabber, title with Done or ←, padding), the surface it sits on, its height limit under a pinned
// preview, and the scrim. What the sheet holds, and the step it shows, are the caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.SecureFlagPolicy
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The grabber's height with its padding (10 + 4 + 6). */
private val GRABBER_HEIGHT = 20.dp

/** The highest a sheet reaches: under the top pill (12 + 54 + 12 below the status bar, §2.1). */
private val TOP_PILL_CLEARANCE = 78.dp

/**
 * A bottom sheet. [title] is 18/600 on the left; [onDone] adds Done on the right for a sheet that
 * holds controls; [onBack] adds ← for a step a row turned the sheet into (§4, one thing at a time).
 * System Back closes the whole sheet: Material's sheet window takes it first (§1, Back closes what
 * is on top). [rows] puts it on the settings panel's surface, so row blocks on it show (§4).
 * [stopAt], the bottom of a pinned preview from the window's top, keeps the sheet and its scrim
 * under it (§1); the page then draws [SheetScrim] over what lies under the preview. While
 * [dismissible] is false (work in flight) the scrim, a drag down and Back leave it open. A [secure]
 * sheet (a secret shown once) is kept out of screenshots and the recent apps.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PapoSheet(
    onDismiss: () -> Unit,
    title: String? = null,
    onDone: (() -> Unit)? = null,
    onBack: (() -> Unit)? = null,
    rows: Boolean = false,
    stopAt: Dp? = null,
    dismissible: Boolean = true,
    secure: Boolean = false,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val canDismiss by rememberUpdatedState(dismissible)
    // A dismissal refused only in the callback would leave the sheet slid away but still open.
    val state =
        rememberModalBottomSheetState(
            skipPartiallyExpanded = true,
            confirmValueChange = { it != SheetValue.Hidden || canDismiss },
        )
    // The whole window, bars included, in the same coordinates as `stopAt`; the grabber sits above
    // the content, so the content's room leaves it out too.
    val density = LocalDensity.current
    val window = with(density) { LocalWindowInfo.current.containerSize.height.toDp() }
    val statusBar = with(density) { WindowInsets.statusBars.getTop(this).toDp() }
    val top = maxOf(stopAt ?: 0.dp, statusBar + TOP_PILL_CLEARANCE) + GRABBER_HEIGHT
    ModalBottomSheet(
        onDismissRequest = { if (canDismiss) onDismiss() },
        sheetState = state,
        shape = RoundedCornerShape(topStart = look.sheetCorner, topEnd = look.sheetCorner),
        containerColor = if (rows) colors.surfacePanel else colors.surfacePill,
        contentColor = colors.textPrimary,
        tonalElevation = 0.dp,
        // Under a pinned preview the page draws the scrim itself, below the preview.
        scrimColor = if (stopAt != null) Color.Transparent else colors.scrim,
        dragHandle = { Grabber() },
        // The sheet's own bar and keyboard padding would sit outside the height limit below and
        // push
        // the sheet over the top pill; the content pads for both inside the limit instead.
        contentWindowInsets = { WindowInsets(0, 0, 0, 0) },
        properties =
            ModalBottomSheetProperties(
                securePolicy = if (secure) SecureFlagPolicy.SecureOn else SecureFlagPolicy.Inherit
            ),
    ) {
        Column(
            Modifier.fillMaxWidth()
                .heightIn(max = window - top)
                // Inside the limit: with the keyboard up the content gives way, the sheet stays
                // put.
                .windowInsetsPadding(
                    WindowInsets.navigationBars
                        .union(WindowInsets.ime)
                        .only(WindowInsetsSides.Bottom)
                )
                .padding(horizontal = look.spaceLg)
                .padding(bottom = look.spaceLg),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            if (title != null || onDone != null || onBack != null) SheetTitle(title, onDone, onBack)
            content()
        }
    }
}

@Composable
private fun Grabber() {
    val colors = PapoTheme.colors
    Box(Modifier.fillMaxWidth().padding(top = 10.dp, bottom = 6.dp), Alignment.Center) {
        Box(
            Modifier.size(width = 36.dp, height = 4.dp)
                .clip(RoundedCornerShape(50))
                .background(colors.lineStrong)
        )
    }
}

@Composable
private fun SheetTitle(title: String?, onDone: (() -> Unit)?, onBack: (() -> Unit)?) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Row(
        Modifier.fillMaxWidth().heightIn(min = 44.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (onBack != null)
            IconButton(onClick = onBack) {
                Icon(
                    Icons.AutoMirrored.Outlined.ArrowBack,
                    ui(R.string.back),
                    tint = colors.textPrimary,
                )
            }
        else Spacer(Modifier.width(look.spaceXs))
        Text(
            title.orEmpty(),
            Modifier.weight(1f).semantics { heading() },
            style = look.type.sheetTitle,
            color = colors.textPrimary,
        )
        if (onDone != null)
            TextButton(onClick = onDone) {
                Text(ui(R.string.done), style = look.type.bodyStrong, color = colors.link)
            }
    }
}

/**
 * The scrim a page draws under its pinned preview while a [PapoSheet] with `stopAt` is open: the
 * preview stays clear, everything below dims (§1).
 */
@Composable
internal fun SheetScrim(visible: Boolean, modifier: Modifier = Modifier) {
    val colors = PapoTheme.colors
    val alpha by
        animateFloatAsState(if (visible) 1f else 0f, PapoTheme.motion.fade(), label = "scrim")
    if (alpha > 0f)
        Box(modifier.fillMaxSize().graphicsLayer { this.alpha = alpha }.background(colors.scrim))
}
