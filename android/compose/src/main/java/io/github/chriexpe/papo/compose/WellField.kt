// A text field on the well colour (papo-compose-design §3: the well behind search fields, sliders
// and segmented controls), for the forms that live in sheets and on settings pages: the password,
// a domain, the profile's texts. Owns the drawing; what the text means is the caller's.

package io.github.chriexpe.papo.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp

/** A field's least height: the touch target with room around one line. */
private val FIELD_HEIGHT = 48.dp

/**
 * A field showing [placeholder] while empty, which is also its spoken name. [password] hides what
 * is typed. A field of one line is a squircle; a taller one keeps the one-line corner.
 */
@Composable
internal fun WellField(
    value: String,
    onChange: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    password: Boolean = false,
    singleLine: Boolean = true,
    minLines: Int = 1,
    maxLines: Int = if (singleLine) 1 else 6,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    // A field that opens with text puts the cursor after it, ready to add or delete; the
    // selection is kept as the text comes back from [onChange].
    var field by remember { mutableStateOf(TextFieldValue(value, TextRange(value.length))) }
    if (field.text != value) field = TextFieldValue(value, TextRange(value.length))
    BasicTextField(
        field,
        {
            field = it
            if (it.text != value) onChange(it.text)
        },
        modifier
            .fillMaxWidth()
            .heightIn(min = FIELD_HEIGHT)
            .clip(RoundedCornerShape(look.pillCorner(FIELD_HEIGHT)))
            .background(colors.well)
            .semantics { contentDescription = placeholder },
        enabled = enabled,
        singleLine = singleLine,
        minLines = minLines,
        maxLines = maxLines,
        textStyle = look.type.body.copy(color = colors.textPrimary),
        cursorBrush = SolidColor(colors.accent),
        visualTransformation =
            if (password) PasswordVisualTransformation() else VisualTransformation.None,
        keyboardOptions =
            if (password) KeyboardOptions(keyboardType = KeyboardType.Password)
            else KeyboardOptions.Default,
        decorationBox = { inner ->
            Box(
                Modifier.padding(horizontal = look.spaceLg, vertical = look.spaceMd),
                contentAlignment = Alignment.CenterStart,
            ) {
                if (value.isEmpty())
                    Text(placeholder, style = look.type.body, color = colors.textMuted)
                inner()
            }
        },
    )
}
