package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.settings.label
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Match egui's local-calendar boundaries; an idle gap within one day needs no date heading. */
@Composable
internal fun ConversationDateHeader(date: LocalDate) {
    val label = dayLabel(date)
    Text(
        label,
        modifier =
            Modifier.fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 16.dp)
                .testTag("conversation-date-$date")
                .semantics { heading() },
        textAlign = TextAlign.Center,
        style = MaterialTheme.typography.labelMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

/** A day as date separators write it: Today, Yesterday, then the long local date. */
internal fun dayLabel(date: LocalDate): String {
    val today = LocalDate.now()
    return when (date) {
        today -> ui(R.string.today)
        today.minusDays(1) -> ui(R.string.yesterday)
        else ->
            date.format(
                DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(AppLanguage.locale)
            )
    }
}

/** A time as the timeline writes it: 24-hour, the one format everywhere (§9). */
internal fun timeLabel(atMillis: Long): String =
    TIME_OF_DAY.format(
        java.time.Instant.ofEpochMilli(atMillis).atZone(java.time.ZoneId.systemDefault())
    )

/** Hours and minutes in digits, the same in every language Papo speaks. */
private val TIME_OF_DAY: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")
