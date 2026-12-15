// A server emoji's sheet, opened from the picker or a message: the emoji large with its name, and
// its two actions, Favorite (kept in the quick reactions) and Copy name. Favorites are the SDK's.

package io.github.chriexpe.papo.compose.ui.composer

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Star
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ContentCopy
import io.github.chriexpe.papo.compose.ui.icons.StarBorder
import io.github.chriexpe.papo.compose.ui.messages.CustomEmojiGlyph
import io.github.chriexpe.papo.compose.ui.messages.emoji
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

@Composable
internal fun EmojiDetails(scope: AccountScope, id: String, onDismiss: () -> Unit) {
    val emoji = scope.emojis[id]
    // The SDK keeps favourite custom emoji under its older name, stickers.
    val favorite = id in scope.favoriteStickers
    val clipboard = LocalClipboardManager.current
    val coroutines = rememberCoroutineScope()
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    var copied by remember(id) { mutableStateOf(false) }
    var error by remember(id) { mutableStateOf("") }
    var saving by remember(id) { mutableStateOf(false) }
    PapoSheet(onDismiss) {
        Column(
            Modifier.fillMaxWidth().testTag("emoji-details"),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            if (emoji == null) {
                SettingsNote(ui(R.string.this_emoji_is_no_longer_available))
                return@Column
            }
            Box(Modifier.size(112.dp), contentAlignment = Alignment.Center) {
                CustomEmojiGlyph(id, ":${emoji.name}:", 96)
            }
            Text(":${emoji.name}:", style = look.type.title, color = colors.textPrimary)
            RowGroup {
                row {
                    SettingRow(
                        if (favorite) ui(R.string.favorited) else ui(R.string.favorite),
                        Modifier.testTag("emoji-favorite"),
                        summary = ui(R.string.favorite_emoji_stay_in_your_quick_reactions),
                        icon = if (favorite) Icons.Outlined.Star else Icons.Outlined.StarBorder,
                        onClick = {
                            if (!saving)
                                coroutines.launch {
                                    saving = true
                                    error = ""
                                    try {
                                        scope.session.favoriteSticker(id, emoji.name, !favorite)
                                    } catch (e: CancellationException) {
                                        throw e
                                    } catch (_: Exception) {
                                        error = ui(R.string.couldn_t_update_this_favorite_try_again)
                                    } finally {
                                        saving = false
                                    }
                                }
                        },
                    )
                }
                row {
                    SettingRow(
                        if (copied) ui(R.string.copied) else ui(R.string.copy_name),
                        Modifier.testTag("emoji-copy-name"),
                        icon = Icons.Outlined.ContentCopy,
                        onClick = {
                            clipboard.setText(AnnotatedString(emoji.name))
                            copied = true
                        },
                    )
                }
            }
            if (error.isNotBlank()) SettingsNote(error, color = colors.danger)
        }
    }
}
