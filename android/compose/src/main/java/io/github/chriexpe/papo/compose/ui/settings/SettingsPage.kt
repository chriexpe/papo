// A settings page (papo-compose-design §8.1): a header pill with ←, the page's name and its scope,
// an optional pinned preview, then groups of rows that scroll under it, on the settings panel's
// surface. Owns the frame, and the scrim under the preview while one of the page's sheets is open
// (§1: the preview stays clear so you watch the change). The rows and the sheets are the page's.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.common.SheetScrim
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The header pill's height at Spacing ×1 (§2.1's top pill). */
private val HEADER_HEIGHT = 54.dp

/**
 * A settings page titled [title], with [scope] ("On this device", "Account on Lumen") at the
 * header's end. [preview] is pinned under the header; [content] gets the preview's bottom from the
 * window's top, for a [PapoSheet]'s `stopAt`, and scrolls under it. While [sheetOpen] the rows dim
 * and the preview stays clear. ← and Back run [onBack].
 */
@Composable
internal fun SettingsPage(
    title: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    scope: String? = null,
    preview: (@Composable () -> Unit)? = null,
    sheetOpen: Boolean = false,
    content: @Composable ColumnScope.(previewBottom: Dp?) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val density = LocalDensity.current
    var previewBottom by remember { mutableStateOf<Dp?>(null) }
    Column(modifier.fillMaxSize().background(colors.surfacePanel)) {
        SettingsPageHeader(title, scope, onBack)
        if (preview != null)
            Box(
                Modifier.padding(horizontal = look.spaceLg)
                    .padding(bottom = look.spaceMd)
                    .onGloballyPositioned {
                        val bottom = it.positionInWindow().y + it.size.height
                        previewBottom = with(density) { bottom.toDp() }
                    }
            ) {
                preview()
            }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            SettingsColumn { content(if (preview != null) previewBottom else null) }
            // Without a preview the sheet draws its own scrim over the whole window.
            if (preview != null) SheetScrim(sheetOpen)
        }
    }
}

/**
 * A page's body that scrolls under its header: row groups apart enough that two without a label
 * still read as two blocks, clear of the keyboard and the navigation bar.
 */
@Composable
internal fun SettingsColumn(
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    val look = PapoTheme.look
    Column(
        modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .imePadding()
            .navigationBarsPadding()
            .padding(horizontal = look.spaceLg)
            .padding(bottom = look.spaceXl),
        verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        content = content,
    )
}

/** [SettingsColumn] for a long list (people, the audit log), laid out lazily. */
@Composable
internal fun SettingsLazyColumn(
    modifier: Modifier = Modifier,
    state: LazyListState = rememberLazyListState(),
    content: LazyListScope.() -> Unit,
) {
    val look = PapoTheme.look
    LazyColumn(
        modifier.fillMaxSize().imePadding(),
        state = state,
        contentPadding =
            PaddingValues(
                start = look.spaceLg,
                end = look.spaceLg,
                bottom =
                    look.spaceXl +
                        WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding(),
            ),
        verticalArrangement = Arrangement.spacedBy(look.spaceXs),
        content = content,
    )
}

/**
 * A page's header pill: ← (✕ when [close], for a panel's first page), the name left-aligned, the
 * scope at the end, and [trailing] (a call's progress) after it.
 */
@Composable
internal fun SettingsPageHeader(
    title: String,
    scope: String?,
    onBack: () -> Unit,
    close: Boolean = false,
    closeLabel: String? = null,
    trailing: @Composable () -> Unit = {},
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    GlassPill(
        Modifier.fillMaxWidth()
            .statusBarsPadding()
            .padding(horizontal = look.spaceLg, vertical = look.spaceMd)
            .testTag("settings-page-header"),
        shape = RoundedCornerShape(look.pillCorner(HEADER_HEIGHT)),
    ) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = HEADER_HEIGHT).padding(look.spaceXs),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            IconButton(onClick = onBack) {
                Icon(
                    if (close) Icons.Outlined.Close else Icons.AutoMirrored.Outlined.ArrowBack,
                    if (close) closeLabel ?: ui(R.string.close_server_settings)
                    else ui(R.string.back_from_1_s, title),
                    tint = colors.textPrimary,
                )
            }
            // The name is measured first; the scope takes what is left, at the end, and is the
            // one cut short when both do not fit.
            Text(
                title,
                Modifier.semantics { heading() },
                style = look.type.title,
                color = colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                scope.orEmpty(),
                Modifier.weight(1f).padding(horizontal = look.spaceMd),
                style = look.type.small,
                color = colors.textMuted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.End,
            )
            trailing()
        }
    }
}

/** A note under the rows it concerns, as the desktop's pages say what follows the account. */
@Composable
internal fun SettingsNote(
    text: String,
    modifier: Modifier = Modifier,
    color: androidx.compose.ui.graphics.Color = PapoTheme.colors.textMuted,
    mono: Boolean = false,
) {
    val look = PapoTheme.look
    Text(
        text,
        modifier.padding(horizontal = look.spaceMd, vertical = look.spaceXs),
        style = if (mono) look.type.mono else look.type.small,
        color = color,
    )
}
