// Settings › Conversations (papo-compose-design §2.5; `docs/design.md` §8): the conversation
// switches that sat in Appearance, grouped as the desktop groups them, Message highlights › and
// Voice messages (§6). Every value is this device's, under the keys it always had.

package io.github.chriexpe.papo.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag

/** Where a conversation switch sits on the page, in the desktop's order. */
internal enum class ConversationGroup(val labelId: Int) {
    Writing(R.string.when_writing),
    Conversation(R.string.in_the_conversation),
    Media(R.string.media),
}

/** One switch: its device key, what it says, its default and its group. */
internal data class ConversationSwitch(
    val key: String,
    val title: String,
    val summary: String,
    val default: Boolean,
    val group: ConversationGroup,
)

internal val conversationSwitches: List<ConversationSwitch>
    get() =
        listOf(
            ConversationSwitch(
                "enter-to-send",
                ui(R.string.enter_to_send),
                ui(R.string.enter_to_send_description),
                default = false,
                ConversationGroup.Writing,
            ),
            ConversationSwitch(
                "voice-messages",
                ui(R.string.voice_messages),
                ui(R.string.voice_messages_description),
                default = true,
                ConversationGroup.Writing,
            ),
            ConversationSwitch(
                "timestamps",
                ui(R.string.show_timestamps),
                ui(R.string.display_the_time_beside_each_author),
                default = true,
                ConversationGroup.Conversation,
            ),
            ConversationSwitch(
                "avatars",
                ui(R.string.show_avatars),
                ui(R.string.keep_profile_pictures_beside_messages),
                default = true,
                ConversationGroup.Conversation,
            ),
            ConversationSwitch(
                "open-newest",
                ui(R.string.open_at_newest_message),
                ui(R.string.turn_off_to_return_to_where_you_left_off),
                default = true,
                ConversationGroup.Conversation,
            ),
            ConversationSwitch(
                "catch-up-hourglass",
                ui(R.string.catch_up_hourglass),
                ui(R.string.show_skipped_unread_blocks_and_their_navigation_controls),
                default = true,
                ConversationGroup.Conversation,
            ),
            ConversationSwitch(
                "description",
                ui(R.string.show_channel_description_on_open),
                ui(R.string.expand_it_for_six_seconds_tap_to_keep_it_open),
                default = false,
                ConversationGroup.Conversation,
            ),
            ConversationSwitch(
                "animations",
                ui(R.string.animate_gifs_and_stickers),
                ui(R.string.turn_off_motion_while_keeping_images_visible),
                default = true,
                ConversationGroup.Media,
            ),
        )

@Composable
internal fun ConversationSettings(onBack: () -> Unit) {
    val prefs = LocalClientPreferences.current
    var highlights by remember { mutableStateOf(false) }
    val switches = conversationSwitches.groupBy { it.group }
    SettingsPage(
        ui(R.string.conversations),
        onBack,
        Modifier.testTag("conversation-settings"),
        scope = ui(R.string.scope_device),
    ) {
        ConversationGroup.entries.forEach { group ->
            RowGroup(label = ui(group.labelId)) {
                switches[group].orEmpty().forEach { entry ->
                    row {
                        val on = prefs.boolean(entry.key, entry.default)
                        SettingRow(
                            entry.title,
                            summary = entry.summary,
                            end = RowEnd.Switch(on) { prefs.set(entry.key, it) },
                            target = entry.key,
                        )
                    }
                }
                // The highlights follow the conversation's own switches (desktop §8's order).
                if (group == ConversationGroup.Conversation)
                    row {
                        SettingRow(
                            ui(R.string.message_highlighting),
                            summary = ui(R.string.highlight_settings_description),
                            end = RowEnd.Opens(),
                            target = "highlight-colors",
                            onClick = { highlights = true },
                        )
                    }
            }
        }
    }
    if (highlights) HighlightSettingsSheet(onDismiss = { highlights = false })
}
