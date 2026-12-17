// Settings › Conversations (papo-compose-design §2.5; `docs/design.md` §8): the conversation
// switches that sat in Appearance, grouped as the desktop groups them, Message highlights ›, Voice
// messages (§6) and Compact videos (`docs/design.md` §14.10). Every value is this device's, under
// the keys it always had, except Mention when replying: the account's, saved on its server.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiNotificationSwitch
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.CompactVideos
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.VideoStorage
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.rememberAccountSwitches
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.videoStorage
import io.github.chriexpe.papo.compose.ui.common.ChosenCheck
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.server.labelId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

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
                ui(R.string.animate_gifs_and_emoji),
                ui(R.string.turn_off_motion_while_keeping_images_visible),
                default = true,
                ConversationGroup.Media,
            ),
        )

@Composable
internal fun ConversationSettings(scope: AccountScope, serverName: String, onBack: () -> Unit) {
    val prefs = LocalClientPreferences.current
    var highlights by remember { mutableStateOf(false) }
    var compacting by remember { mutableStateOf(false) }
    var storing by remember { mutableStateOf(false) }
    var cardLinks by remember { mutableStateOf(false) }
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
                // Mention when replying ends When writing, as on the desktop: the account's.
                if (group == ConversationGroup.Writing)
                    row { MentionWhenReplyingRow(scope, serverName) }
                // Compact videos ends Media (docs/design.md §14.10): a choice, in its sheet.
                if (group == ConversationGroup.Media)
                    row {
                        SettingRow(
                            ui(R.string.compact_videos),
                            summary = ui(R.string.compact_videos_summary),
                            end = RowEnd.Choice(ui(prefs.compactVideos.labelId)),
                            target = "compact-videos",
                            onClick = { compacting = true },
                        )
                    }
                // Video storage ends Media, as on the desktop.
                if (group == ConversationGroup.Media)
                    row {
                        SettingRow(
                            ui(R.string.video_storage),
                            summary = ui(R.string.video_storage_summary),
                            end = RowEnd.Choice(prefs.videoStorage.label),
                            target = "video-storage",
                            onClick = { storing = true },
                        )
                    }
                // Links that have a card ends Media (papo-link-cards-design §2.1): its sheet shows
                // a message with a card under each choice.
                if (group == ConversationGroup.Media)
                    row {
                        SettingRow(
                            ui(R.string.card_link_setting),
                            summary = ui(R.string.card_link_setting_summary),
                            end = RowEnd.Choice(ui(prefs.cardLinks.labelId)),
                            target = "card-links",
                            onClick = { cardLinks = true },
                        )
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
    if (storing) VideoStorageSheet(onDismiss = { storing = false })
    if (cardLinks) CardLinksSheet(onDismiss = { cardLinks = false })
    if (compacting)
        PapoSheet(
            onDismiss = { compacting = false },
            title = ui(R.string.compact_videos),
            onDone = { compacting = false },
            rows = true,
        ) {
            RowGroup {
                CompactVideos.entries.forEach { choice ->
                    row {
                        SettingRow(
                            ui(choice.labelId),
                            summary = ui(choice.summaryId),
                            selected = prefs.compactVideos == choice,
                            onClick = { prefs.setCompactVideos(choice) },
                        ) {
                            ChosenCheck(prefs.compactVideos == choice)
                        }
                    }
                }
            }
        }
}

/**
 * Mention when replying: where a new reply's @ starts, the account's setting (`notifyReply`) as its
 * server confirmed it. The switch waits while it is unknown and while a change saves.
 */
@Composable
private fun MentionWhenReplyingRow(scope: AccountScope, serverName: String) {
    val switches = rememberAccountSwitches(scope)
    val coroutines = rememberCoroutineScope()
    var saving by remember(scope) { mutableStateOf(false) }
    SettingRow(
        ui(R.string.mention_when_replying),
        summary = ui(R.string.mention_when_replying_summary, serverName),
        end =
            RowEnd.Switch(
                switches?.notifyReply ?: true,
                enabled = switches != null && !saving,
            ) { on ->
                saving = true
                coroutines.launch {
                    try {
                        scope.session
                            .operations()
                            .changeNotificationSwitch(FfiNotificationSwitch.NotifyReply(on))
                    } catch (cancellation: CancellationException) {
                        throw cancellation
                    } catch (_: Exception) {
                        // The row keeps showing what the server confirmed.
                    } finally {
                        saving = false
                    }
                }
            },
        target = "mention-when-replying",
    )
}

/** Video storage's sheet: the four spaces, the chosen one ticked; a choice applies at once. */
@Composable
private fun VideoStorageSheet(onDismiss: () -> Unit) {
    val prefs = LocalClientPreferences.current
    PapoSheet(
        onDismiss = onDismiss,
        title = ui(R.string.video_storage),
        onDone = onDismiss,
        rows = true,
    ) {
        RowGroup {
            VideoStorage.entries.forEach { choice ->
                row {
                    SettingRow(
                        choice.label,
                        Modifier.testTag("video-storage-${choice.value}"),
                        selected = prefs.videoStorage == choice,
                        onClick = { prefs.setVideoStorage(choice) },
                    ) {
                        ChosenCheck(prefs.videoStorage == choice)
                    }
                }
            }
        }
    }
}

/** A Compact videos level's name and what it does. */
private val CompactVideos.labelId: Int
    get() =
        when (this) {
            CompactVideos.Off -> R.string.compact_videos_off
            CompactVideos.KeepQuality -> R.string.compact_videos_keep_quality
            CompactVideos.SmallerFile -> R.string.compact_videos_smaller_file
        }

private val CompactVideos.summaryId: Int
    get() =
        when (this) {
            CompactVideos.Off -> R.string.compact_videos_off_summary
            CompactVideos.KeepQuality -> R.string.compact_videos_keep_quality_summary
            CompactVideos.SmallerFile -> R.string.compact_videos_smaller_file_summary
        }
