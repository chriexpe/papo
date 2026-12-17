package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiLinkCard
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.ChevronRight
import io.github.chriexpe.papo.compose.ui.messages.markdownHref
import io.github.chriexpe.papo.compose.ui.settings.label

@Composable
private fun InlineSelection(enabled: Boolean, content: @Composable () -> Unit) {
    if (enabled) SelectionContainer { content() } else content()
}

@Composable
internal fun LinkCard(
    scope: AccountScope,
    source: FfiLinkCard,
    card: FfiLinkCardView,
    activePlayer: String?,
    onPlayer: (String?) -> Unit,
    onActions: () -> Unit,
) {
    var reading by remember(card.embedId) { mutableStateOf(false) }
    val open = if (card.opensPreview) ({ reading = true }) else null
    LinkCardLayout(card, onActions, source, open) { rule ->
        CardMedia(scope, card, rule, activePlayer, onPlayer, onActions)
    }
    if (reading && card.opensPreview) QuickPreview(scope, source, card) { reading = false }
}

/** The editor supplies placeholder media and no actions. The timeline uses the SDK card. */
@Composable
internal fun LinkCardLayout(
    card: FfiLinkCardView,
    onActions: () -> Unit = {},
    source: FfiLinkCard? = null,
    open: (() -> Unit)? = null,
    media: @Composable (rule: Color) -> Unit,
) {
    val uriHandler = LocalUriHandler.current
    val page = card.page?.address?.let { markdownHref("", it) }
    val surface = MaterialTheme.colorScheme.background
    val strong = MaterialTheme.colorScheme.outline
    val status = statusColor(card.details.state)
    val rule =
        remember(card.colour, surface, strong, status) {
            (status
                    ?: card.colour?.let {
                        Color(it.red.toInt(), it.green.toInt(), it.blue.toInt())
                    })
                ?.let { cardRule(it, surface) } ?: strong
        }
    val provider = card.provider ?: card.page?.host
    val title = card.headline()
    val subject = title ?: card.details.authorName
    val label =
        if (subject == null) ui(R.string.link_preview_label_untitled, provider.orEmpty())
        else ui(R.string.link_preview_label, provider.orEmpty(), subject)
    val inline = source != null && open == null
    val video = card.kind == FfiCardKind.VIDEO
    val track = card.track != null
    val bodyStyle = cardBodyStyle(card.kind)
    Row(
        Modifier.fillMaxWidth()
            .drawBehind { drawRect(rule, size = Size(2.dp.toPx(), size.height)) }
            .testTag("link-card-" + card.embedId)
            .semantics(mergeDescendants = false) { contentDescription = label }
            .then(
                if (source != null)
                    Modifier.combinedClickable(onClick = open ?: {}, onLongClick = onActions)
                else Modifier
            )
    ) {
        Column(
            Modifier.padding(start = 12.dp).weight(1f),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (video || track) media(rule)
            CardAttribution(card, rule)
            if (title != null && !track)
                InlineSelection(inline) {
                    Text(
                        title,
                        style =
                            if (
                                card.kind == FfiCardKind.ARTICLE ||
                                    card.kind == FfiCardKind.COMMUNITY_POST
                            )
                                MaterialTheme.typography.bodyLarge
                            else MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.onSurface,
                        modifier =
                            if (page != null)
                                Modifier.clickable(onClickLabel = ui(R.string.open_original)) {
                                    runCatching { uriHandler.openUri(page) }
                                }
                            else Modifier,
                    )
                }
            val quote = card.details.quote
            if (card.description != null || quote != null || card.pictures.isNotEmpty()) {
                BoxWithConstraints(Modifier.fillMaxWidth()) {
                    // Measure at the text's actual width before placing the row, never after paint.
                    val measurer = rememberTextMeasurer()
                    fun clipped(value: String?, style: TextStyle, lines: Int, width: Int): Boolean =
                        value != null &&
                            measurer
                                .measure(
                                    value,
                                    style = style,
                                    overflow = TextOverflow.Ellipsis,
                                    maxLines = lines,
                                    constraints = Constraints(maxWidth = width.coerceAtLeast(1)),
                                )
                                .hasVisualOverflow
                    val quoteStyle = MaterialTheme.typography.bodySmall
                    val more =
                        open != null &&
                            source?.canPreview(
                                clipped(
                                    card.description,
                                    bodyStyle,
                                    card.bodyLines.toInt(),
                                    constraints.maxWidth,
                                ),
                                clipped(
                                    quote?.text,
                                    quoteStyle,
                                    card.quoteLines.toInt(),
                                    constraints.maxWidth -
                                        with(androidx.compose.ui.platform.LocalDensity.current) {
                                            20.dp.roundToPx()
                                        },
                                ),
                            ) == true
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        card.description?.let {
                            if (inline) SelectableCardText(it, bodyStyle)
                            else
                                Text(
                                    it,
                                    style = bodyStyle,
                                    maxLines = card.bodyLines.toInt(),
                                    overflow = TextOverflow.Ellipsis,
                                )
                        }
                        if (more && open != null) {
                            Row(
                                Modifier.heightIn(min = 44.dp)
                                    .clickable(
                                        onClickLabel =
                                            card.details.authorName?.let {
                                                ui(R.string.card_read_by, it)
                                            } ?: label,
                                        onClick = open,
                                    )
                                    .testTag("read-more-" + card.embedId),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    ui(R.string.card_read_more),
                                    color = MaterialTheme.colorScheme.primary,
                                    style = MaterialTheme.typography.bodySmall,
                                    fontWeight = FontWeight.Medium,
                                )
                                Icon(
                                    Icons.Outlined.ChevronRight,
                                    null,
                                    Modifier.size(16.dp),
                                    tint = MaterialTheme.colorScheme.primary,
                                )
                            }
                        }
                    }
                }
            }
            if (!video && !track && !card.details.mediaFromQuote) media(rule)
            if (card.details.quote != null) CardQuotation(card, false)
            else if (card.fields.isNotEmpty()) InlineSelection(inline) { CardFields(card, inline) }
            if (!video && !track && card.details.mediaFromQuote) media(rule)
            CardMetadata(card)
        }
    }
}

@Composable
internal fun CardFields(card: FfiLinkCardView, full: Boolean) {
    val columns = if (full) 1 else FIELDS_PER_ROW
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        card.fields.take(MAX_FIELDS).chunked(columns).forEach { line ->
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                line.forEach { field ->
                    Column(Modifier.weight(1f)) {
                        Text(
                            field.label,
                            style = MaterialTheme.typography.labelSmall,
                            fontWeight = FontWeight.Medium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = if (full) Int.MAX_VALUE else 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            field.value,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurface,
                            maxLines = if (full) Int.MAX_VALUE else 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                // A short last row keeps its columns where the full rows have them.
                repeat(columns - line.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

private const val MAX_FIELDS = 6
private const val FIELDS_PER_ROW = 3
