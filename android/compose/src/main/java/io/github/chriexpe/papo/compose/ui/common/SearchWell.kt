// A search field on the well colour (papo-compose-design §3: the well behind search fields), as
// the Chats tab, the settings pages and Direct's header draw it: a search icon, the text, and a
// clear button once there is text. Owns the drawing; what the query finds is the caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Search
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/** A search field's height on a page (§2.2: the Chats search is 48 tall). */
internal val SEARCH_HEIGHT = 48.dp

/**
 * A search field showing [placeholder] while empty; [clearLabel] names its clear button. [modifier]
 * places the well, [fieldModifier] goes on the text field itself (its test tag, its focus).
 * [keyboard] and [actions] set the keyboard's action key and answer it; [styling] draws the text (a
 * message search's filters, `SearchFieldStyling`).
 */
@Composable
internal fun SearchWell(
    value: TextFieldValue,
    onChange: (TextFieldValue) -> Unit,
    placeholder: String,
    clearLabel: String,
    modifier: Modifier = Modifier,
    fieldModifier: Modifier = Modifier,
    height: Dp = SEARCH_HEIGHT,
    keyboard: KeyboardOptions = KeyboardOptions.Default,
    actions: KeyboardActions = KeyboardActions.Default,
    styling: VisualTransformation = VisualTransformation.None,
) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    Row(
        modifier
            .fillMaxWidth()
            .heightIn(min = height)
            .clip(look.pillShape)
            .background(colors.well)
            .padding(horizontal = look.spaceLg),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
    ) {
        Icon(Icons.Outlined.Search, null, Modifier.size(20.dp), tint = colors.textMuted)
        Box(Modifier.weight(1f)) {
            // The placeholder is the field's spoken name (below), so it isn't read twice.
            if (value.text.isEmpty())
                Text(
                    placeholder,
                    Modifier.clearAndSetSemantics {},
                    style = look.type.body,
                    color = colors.textMuted,
                )
            BasicTextField(
                value,
                onChange,
                fieldModifier.fillMaxWidth().semantics { contentDescription = placeholder },
                singleLine = true,
                textStyle = look.type.body.copy(color = colors.textPrimary),
                cursorBrush = SolidColor(colors.accent),
                keyboardOptions = keyboard,
                keyboardActions = actions,
                visualTransformation = styling,
            )
        }
        if (value.text.isNotEmpty())
            IconButton(onClick = { onChange(TextFieldValue()) }) {
                Icon(Icons.Outlined.Close, clearLabel, tint = colors.textMuted)
            }
    }
}

/** [SearchWell] for a caller that keeps only the text; the cursor stays where it was typed. */
@Composable
internal fun SearchWell(
    value: String,
    onChange: (String) -> Unit,
    placeholder: String,
    clearLabel: String,
    modifier: Modifier = Modifier,
    fieldModifier: Modifier = Modifier,
    height: Dp = SEARCH_HEIGHT,
) {
    var field by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    if (field.text != value) field = TextFieldValue(value, TextRange(value.length))
    SearchWell(
        field,
        {
            field = it
            if (it.text != value) onChange(it.text)
        },
        placeholder,
        clearLabel,
        modifier,
        fieldModifier,
        height,
    )
}
