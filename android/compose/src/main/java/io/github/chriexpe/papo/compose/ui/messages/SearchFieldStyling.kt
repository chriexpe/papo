// How a message search's field draws its filters (docs/design.md §10, Search, as desktop's): each
// keyword muted, each value the SDK settled on (a person, a channel, a kind, a date) in the link
// colour on the accent's soft tint, like a chip. The ranges are the SDK's (`FfiSearchDraftView`);
// the field and its text are the caller's.

package io.github.chriexpe.papo.compose.ui.messages

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.input.OffsetMapping
import androidx.compose.ui.text.input.TransformedText
import androidx.compose.ui.text.input.VisualTransformation
import com.papo.sdk.generated.FfiSearchDraftView
import com.papo.sdk.generated.FfiSearchValue
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.background

/** The styling for [search]'s field: none until its draft was read from the shown text. */
@Composable
internal fun searchFieldStyling(search: MessageSearch): VisualTransformation {
    val colors = PapoTheme.colors
    val view = search.view ?: return VisualTransformation.None
    return SearchFieldStyling(
        search.draftText,
        view,
        colors.textMuted,
        colors.link,
        colors.accentSoft,
    )
}

/**
 * Styles [read]'s filters as [view] found them. The text keeps its length, so offsets map one to
 * one; a field whose text is no longer [read] (typed since) is drawn plain until the next read.
 */
private class SearchFieldStyling(
    private val read: String,
    private val view: FfiSearchDraftView,
    private val keyword: Color,
    private val value: Color,
    private val chip: Color,
) : VisualTransformation {
    override fun filter(text: AnnotatedString): TransformedText {
        if (text.text != read) return TransformedText(text, OffsetMapping.Identity)
        val styled = AnnotatedString.Builder(text)
        val length = text.length
        for (filter in view.filters) {
            styled.style(SpanStyle(color = keyword), filter.keywordRange, length)
            if (filter.resolved.isSettled())
                styled.style(SpanStyle(color = value, background = chip), filter.valueRange, length)
        }
        return TransformedText(styled.toAnnotatedString(), OffsetMapping.Identity)
    }

    override fun equals(other: Any?) =
        other is SearchFieldStyling && other.read == read && other.view == view

    override fun hashCode() = read.hashCode() * 31 + view.hashCode()
}

private fun AnnotatedString.Builder.style(
    style: SpanStyle,
    range: com.papo.sdk.generated.FfiTextRange,
    length: Int,
) {
    val start = range.start.toInt().coerceIn(0, length)
    val end = range.end.toInt().coerceIn(start, length)
    if (start < end) addStyle(style, start, end)
}

/** Whether the filter's value is one the SDK settled on, which draws as a chip. */
private fun FfiSearchValue.isSettled(): Boolean =
    this is FfiSearchValue.Person ||
        this is FfiSearchValue.Channel ||
        this == FfiSearchValue.Link ||
        this == FfiSearchValue.File ||
        this is FfiSearchValue.Date
