package io.github.chriexpe.papo.compose.ui.media

import android.content.ClipData
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.papo.sdk.generated.FfiLinkCard
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.SheetActionCell
import io.github.chriexpe.papo.compose.ui.icons.ContentCopy
import io.github.chriexpe.papo.compose.ui.icons.DoneAll
import io.github.chriexpe.papo.compose.ui.icons.Link
import io.github.chriexpe.papo.compose.ui.icons.automirrored.OpenInNew
import io.github.chriexpe.papo.compose.ui.messages.markdownHref
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** A sheet never inherits the source row's viewport or owns its playback. */
@Composable
internal fun QuickPreview(
    scope: AccountScope,
    source: FfiLinkCard,
    card: FfiLinkCardView,
    dismiss: () -> Unit,
) {
    // Action sheets also live outside the timeline media host. Keep the viewer above
    // this sheet, so Back returns to the same scroll position.
    var viewed by remember(card.embedId) { mutableStateOf<ViewerMedia?>(null) }
    val colors = PapoTheme.colors
    val name = card.provider ?: card.page?.host ?: ui(R.string.card_quick_preview)
    val subject = card.details.authorName ?: card.title
    val label =
        if (subject == null) ui(R.string.link_preview_label_untitled, name)
        else ui(R.string.link_preview_label, name, subject)
    var player by remember(card.embedId) { mutableStateOf<String?>(null) }
    CompositionLocalProvider(
        LocalMediaRowId provides null,
        LocalMediaViewport provides null,
        LocalTimelineMediaVisible provides true,
        LocalViewedMedia provides viewed,
        LocalInlinePlayer provides player,
        LocalMediaOverlayBlocking provides (viewed != null),
        LocalMediaViewer provides { media -> viewed = media },
    ) {
        QuickPreviewSheet(
            name = name,
            host = card.page?.host,
            label = label,
            copyText = remember(source) { source.copyText() },
            address = card.page?.address,
            dismiss = dismiss,
        ) {
            CardAttribution(card, colors.lineStrong, true)
            card.headline()?.let {
                SelectableCardText(it, MaterialTheme.typography.titleMedium)
            }
            card.description?.let {
                SelectableCardText(
                    it,
                    MaterialTheme.typography.bodyLarge.copy(
                        fontSize = 16.sp,
                        lineHeight = 24.sp,
                    ),
                )
            }
            if (card.details.quote == null && card.fields.isNotEmpty())
                SelectionContainer { CardFields(card, true) }
            if (card.details.mediaFromQuote) CardQuotation(card, true)
            if (card.pictures.isEmpty() || card.video != null)
                CardMedia(scope, card, colors.lineStrong, player, { player = it }, {})
            if (card.pictures.isNotEmpty()) CardGallery(scope, card, true, { player = it }, {})
            if (!card.details.mediaFromQuote) CardQuotation(card, true)
            CardMetadata(card)
        }
        viewed?.let { media -> MediaViewer(media) { viewed = null } }
    }
}

/** The fixed provider and actions sit on the same panel as the message sheet's cells. */
@Composable
internal fun QuickPreviewSheet(
    name: String,
    host: String?,
    label: String,
    copyText: String?,
    address: String?,
    dismiss: () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = PapoTheme.colors
    PapoSheet(onDismiss = dismiss, rows = true) {
        Row(
            Modifier.fillMaxWidth().semantics { paneTitle = label }.testTag("quick-preview"),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            LetterTile(name, colors.lineStrong, 32)
            Column(Modifier.weight(1f).padding(horizontal = 4.dp)) {
                Text(
                    name,
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                host
                    ?.takeUnless { it.equals(name, ignoreCase = true) }
                    ?.let {
                        Text(
                            it,
                            style = MaterialTheme.typography.labelSmall,
                            fontFamily = FontFamily.Monospace,
                            color = colors.textMuted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(PapoTheme.look.spaceLg)) {
                val handler = LocalUriHandler.current
                copyText?.let {
                    ClipboardButton(
                        it,
                        Icons.Outlined.ContentCopy,
                        R.string.copy_text,
                        R.string.card_text_copied,
                    )
                }
                if (address != null) {
                    ClipboardButton(
                        address,
                        Icons.Outlined.Link,
                        R.string.copy_link,
                        R.string.card_link_copied,
                    )
                    markdownHref("", address)?.let { url ->
                        HeaderButton(
                            Icons.AutoMirrored.Outlined.OpenInNew,
                            ui(R.string.open_in_browser),
                        ) {
                            dismiss()
                            runCatching { handler.openUri(url) }
                        }
                    }
                }
            }
        }
        HorizontalDivider(color = colors.lineSubtle)
        Column(
            Modifier.weight(1f, fill = false).fillMaxWidth().verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            content()
        }
    }
}

@Composable
private fun ClipboardButton(value: String, icon: ImageVector, action: Int, confirmation: Int) {
    val clipboard = LocalClipboard.current
    val work = rememberCoroutineScope()
    var copied by remember(value) { mutableIntStateOf(0) }
    LaunchedEffect(copied) {
        if (copied != 0) {
            delay(1500)
            copied = 0
        }
    }
    HeaderButton(
        if (copied == 0) icon else Icons.Outlined.DoneAll,
        ui(if (copied == 0) action else confirmation),
    ) {
        work.launch {
            clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(ui(action), value)))
            copied++
        }
    }
}

@Composable
private fun HeaderButton(icon: ImageVector, label: String, press: () -> Unit) {
    val colors = PapoTheme.colors
    SheetActionCell(
        label,
        Modifier.size(44.dp).semantics { liveRegion = LiveRegionMode.Polite },
        onClick = press,
    ) {
        Icon(icon, null, Modifier.size(20.dp), tint = colors.textSecondary)
    }
}

private val webLink = Regex("""https?://[^\s<>"']+""", RegexOption.IGNORE_CASE)

/** Preserve server prose verbatim. Only validated web URLs are interactive. */
@Composable
internal fun SelectableCardText(value: String, style: TextStyle) {
    val color = PapoTheme.colors.link
    val annotated =
        remember(value, color) {
            buildAnnotatedString {
                append(value)
                webLink.findAll(value).forEach { match ->
                    val raw = match.value.trimEnd('.', ',', ';', ':', ')', '!', '?')
                    markdownHref("", raw)?.let {
                        addLink(
                            LinkAnnotation.Url(
                                it,
                                TextLinkStyles(style = SpanStyle(color = color)),
                            ),
                            match.range.first,
                            match.range.first + raw.length,
                        )
                    }
                }
            }
        }
    SelectionContainer { Text(annotated, style = style) }
}
