package io.github.chriexpe.papo.compose

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.SentimentSatisfiedAlt
import androidx.compose.material3.Icon
import androidx.compose.material3.SmallFloatingActionButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp

/** Insert at the editor's saved cursor, replacing any selected text. */
internal fun insertAdministrationEmoji(value: TextFieldValue, choice: EmojiChoice): TextFieldValue {
    val start = value.selection.min.coerceIn(0, value.text.length)
    val end = value.selection.max.coerceIn(start, value.text.length)
    val token = choice.token
    return TextFieldValue(
        value.text.replaceRange(start, end, token),
        TextRange(start + token.length),
    )
}

/**
 * The editor's emoji button and floating picker for [scope]'s server: a pick is inserted where the
 * active field's cursor is. The editor root already applies IME insets, so the picker sits directly
 * above the keyboard; neither opening it nor picking clears the active field's focus.
 */
@Composable
internal fun AdministrationEmojiPicker(
    scope: AccountScope,
    enabled: Boolean,
    onPick: (EmojiChoice) -> Unit,
    modifier: Modifier = Modifier,
) {
    var open by remember(scope) { mutableStateOf(false) }
    var detail by remember(scope) { mutableStateOf<String?>(null) }
    // Back or the emoji button closes it, as the composer's picker.
    androidx.activity.compose.BackHandler(open && enabled) { open = false }
    Box(modifier) {
        if (open && enabled)
            ExpressionPicker(
                scope,
                PickerTab.Emoji,
                onPickEmoji = { picked ->
                    when (picked) {
                        is com.papo.sdk.generated.FfiReactionEmoji.Custom ->
                            scope.emojis[picked.emojiId]?.let {
                                onPick(EmojiChoice(it.id, true, it.name))
                            }
                        is com.papo.sdk.generated.FfiReactionEmoji.Unicode ->
                            onPick(EmojiChoice(picked.glyph))
                    }
                },
                onPickGif = {},
                onDetail = { detail = it },
                modifier =
                    Modifier.align(Alignment.BottomCenter)
                        .fillMaxSize()
                        .padding(start = 8.dp, end = 8.dp, bottom = 80.dp)
                        .testTag("admin-floating-emoji-picker"),
            )
        if (enabled)
            SmallFloatingActionButton(
                onClick = { open = !open },
                modifier =
                    Modifier.align(Alignment.BottomEnd)
                        .padding(end = 20.dp, bottom = 20.dp)
                        .testTag("admin-emoji-button"),
            ) {
                Icon(Icons.Outlined.SentimentSatisfiedAlt, ui(R.string.picker_emoji))
            }
    }
    detail?.let { id -> StickerDetails(scope, id, onDismiss = { detail = null }) }
}
