package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCardKind
import com.papo.sdk.generated.FfiCardState
import com.papo.sdk.generated.FfiLinkCardView
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.LocalAccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

internal fun FfiLinkCardView.headline(): String? =
    when {
        kind == FfiCardKind.POST && (details.authorName != null || details.authorHandle != null) ->
            null
        kind == FfiCardKind.REPOSITORY -> details.repository ?: title
        else -> title
    }

@Composable
internal fun cardBodyStyle(kind: FfiCardKind): TextStyle {
    val type = MaterialTheme.typography
    val colors = PapoTheme.colors
    return when (kind) {
        FfiCardKind.POST -> type.bodyMedium.copy(color = colors.textPrimary)
        FfiCardKind.REPOSITORY ->
            type.bodySmall.copy(fontFamily = FontFamily.Monospace, color = colors.textMuted)
        else -> type.bodySmall.copy(color = colors.textSecondary)
    }
}

@Composable
internal fun statusColor(state: FfiCardState?): Color? =
    when (state) {
        FfiCardState.OPEN -> PapoTheme.colors.success
        FfiCardState.CLOSED -> PapoTheme.colors.danger
        FfiCardState.MERGED -> MaterialTheme.colorScheme.tertiary
        FfiCardState.DRAFT -> PapoTheme.colors.textMuted
        null -> null
    }

private fun FfiCardState.display(): String =
    ui(
        when (this) {
            FfiCardState.OPEN -> R.string.card_open
            FfiCardState.CLOSED -> R.string.card_closed
            FfiCardState.MERGED -> R.string.card_merged
            FfiCardState.DRAFT -> R.string.card_draft
        }
    )

@Composable
internal fun CardAttribution(card: FfiLinkCardView, rule: Color, reader: Boolean = false) {
    val details = card.details
    val colors = PapoTheme.colors
    val name = details.authorName ?: details.community
    val site = if (reader) null else card.provider ?: card.page?.host
    val author = card.author
    val combined = card.kind == FfiCardKind.GENERIC && site != null && author != null
    val provider =
        if (combined) ui(R.string.embed_provider_author, site.orEmpty(), author.orEmpty()) else site
    val byline =
        listOfNotNull(
                details.authorHandle,
                details.repository?.takeIf { card.kind != FfiCardKind.REPOSITORY },
                details.number?.let { "#" + it },
                card.author?.takeIf {
                    !combined &&
                        (reader || card.track == null) &&
                        details.authorName == null &&
                        it != name
                },
                details.readingMinutes?.let { ui(R.string.card_minutes, it.toInt()) },
            )
            .joinToString(" · ")
    if (
        name == null &&
            provider == null &&
            byline.isBlank() &&
            details.state == null &&
            details.avatar == null
    )
        return
    Row(
        Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        details.state?.let {
            Text(
                it.display(),
                Modifier.background(rule.copy(alpha = .14f), RoundedCornerShape(50))
                    .padding(horizontal = 8.dp, vertical = 3.dp),
                style = MaterialTheme.typography.labelMedium,
                color = colors.textPrimary,
            )
        }
        val scope = LocalAccountScope.current
        details.avatar?.let {
            if (scope != null)
                Box(
                    Modifier.size(if (card.kind == FfiCardKind.REPOSITORY) 56.dp else 22.dp)
                        .clip(RoundedCornerShape(if (details.community != null) 50 else 22))
                ) {
                    MediaImage(scope.media(it), name.orEmpty(), viewer = false)
                }
        }
        name?.let {
            Text(
                it,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
        }
        if (byline.isNotEmpty())
            Text(
                byline,
                color = colors.textMuted,
                style = MaterialTheme.typography.bodySmall,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
        if (provider != null) {
            if (name != null || details.state != null) Spacer(Modifier.weight(.1f))
            LetterTile(provider, rule)
            Text(
                provider,
                color = colors.textMuted,
                style = MaterialTheme.typography.bodySmall,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 160.dp),
            )
        }
    }
}

@Composable
internal fun CardQuotation(card: FfiLinkCardView, reader: Boolean) {
    val quote = card.details.quote ?: return
    val colors = PapoTheme.colors
    val shape = RoundedCornerShape(12.dp)
    Column(
        Modifier.fillMaxWidth()
            .background(colors.surfaceSidebar, shape)
            .border(1.dp, colors.lineSubtle, shape)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        val author = listOfNotNull(quote.authorName, quote.authorHandle).joinToString(" ")
        if (author.isNotBlank())
            Text(
                author,
                style = MaterialTheme.typography.labelMedium,
                color = colors.textPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        quote.text?.let {
            if (reader)
                SelectableCardText(
                    it,
                    MaterialTheme.typography.bodyMedium.copy(color = colors.textSecondary),
                )
            else
                Text(
                    it,
                    style = MaterialTheme.typography.bodySmall,
                    color = colors.textSecondary,
                    maxLines = card.quoteLines.toInt(),
                    overflow = TextOverflow.Ellipsis,
                )
        }
    }
}

@Composable
internal fun CardMetadata(card: FfiLinkCardView) {
    val details = card.details
    val date =
        (details.publishedAt ?: details.updatedAt)?.let {
            runCatching {
                DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
                    .withZone(ZoneId.systemDefault())
                    .format(Instant.parse(it))
            }
                .getOrNull()
        }
    val words =
        listOfNotNull(
                details.language,
                details.stars?.let { "★ " + it },
                details.license,
                details.comments?.let { ui(R.string.card_comments, it.toLong()) },
                date,
                card.footer,
            )
            .distinct()
            .joinToString(" · ")
    if (words.isNotEmpty())
        Text(words, style = MaterialTheme.typography.labelSmall, color = PapoTheme.colors.textMuted)
    if (details.labels.isNotEmpty())
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            details.labels.forEach {
                Text(
                    it,
                    Modifier.border(1.dp, PapoTheme.colors.lineSubtle, RoundedCornerShape(10.dp))
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                    style = MaterialTheme.typography.labelSmall,
                )
            }
        }
}
