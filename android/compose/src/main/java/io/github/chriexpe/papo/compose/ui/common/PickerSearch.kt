// The picker's search well, shared by its Emoji and GIF tabs: the search icon, the field, Clear
// while it holds text, and what a tab puts at its end. What a query finds is the tab's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/**
 * The picker's search: a well with the search icon, the field, and Clear while it holds text.
 * [trailing] sits at its end (GIPHY's mark on the GIF tab). [onFocus] runs when it takes focus.
 */
@Composable
internal fun PickerSearch(
    query: String,
    onQuery: (String) -> Unit,
    placeholder: String,
    onFocus: () -> Unit,
    trailing: (@Composable () -> Unit)? = null,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Row(
        Modifier.fillMaxWidth()
            .padding(horizontal = look.spaceMd)
            .padding(top = look.spaceMd)
            .height(44.dp)
            .clip(RoundedCornerShape(look.pillCorner(44.dp)))
            .background(colors.well)
            .padding(start = look.spaceMd),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Outlined.Search, null, Modifier.size(18.dp), tint = colors.textMuted)
        BasicTextField(
            query,
            onQuery,
            Modifier.weight(1f)
                .padding(horizontal = look.spaceSm)
                .onFocusChanged { if (it.isFocused) onFocus() }
                .testTag("picker-search"),
            singleLine = true,
            textStyle = look.type.body.copy(color = colors.textPrimary),
            cursorBrush = SolidColor(colors.accent),
            decorationBox = { inner ->
                Box(contentAlignment = Alignment.CenterStart) {
                    if (query.isEmpty())
                        Text(
                            placeholder,
                            style = look.type.body,
                            color = colors.textMuted,
                            maxLines = 1,
                        )
                    inner()
                }
            },
        )
        if (query.isNotEmpty())
            IconButton(onClick = { onQuery("") }) {
                Icon(
                    Icons.Outlined.Close,
                    ui(R.string.picker_clear),
                    Modifier.size(18.dp),
                    tint = colors.textMuted,
                )
            }
        trailing?.invoke()
    }
}
