// The Appearance page's pinned preview (papo-compose-design §8.2): a few messages drawn with this
// device's text size, spacing, grouping, avatars and times, by the same rules as the timeline, so
// a change in a sheet shows as it happens.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.Avatar
import io.github.chriexpe.papo.compose.ui.messages.CompactMessageTime
import io.github.chriexpe.papo.compose.ui.theme.MessageAppearance
import io.github.chriexpe.papo.compose.ui.theme.messageTypography

/**
 * A chat-message sample, without a fake composer pill. Uses the same text sizing, spacing and
 * continuation-author rules as ConversationMessage.
 */
@Composable
internal fun AccountMessagePreview(
    appearance: MessageAppearance,
    showAvatars: Boolean,
    showTimestamps: Boolean,
    modifier: Modifier = Modifier,
) {
    val family = io.github.chriexpe.papo.compose.design.LocalLook.current.type.family
    val typography =
        remember(appearance.textScale, family) { messageTypography(appearance.textScale, family) }
    val content =
        listOf(
            ui(R.string.a_little_more_like_you),
            ui(R.string.appearance_preview_second),
            ui(R.string.appearance_preview_third),
        )
    Column(
        modifier.fillMaxWidth().padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(appearance.contentGap),
    ) {
        Text(
            "# design-ui",
            style = typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        if (appearance.extraCompact) {
            Column(verticalArrangement = Arrangement.spacedBy(appearance.continuationGap)) {
                content.forEachIndexed { index, body ->
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.Top,
                    ) {
                        if (showTimestamps)
                            CompactMessageTime("14:02", index == 0, false, "appearance-$index")
                        if (appearance.inlineAuthor) {
                            Row {
                                if (index == 0 || !appearance.grouped)
                                    Text(
                                        "Ana  ",
                                        style = typography.bodyLarge,
                                        fontWeight = FontWeight.SemiBold,
                                    )
                                Text(
                                    body,
                                    style = typography.bodyLarge,
                                    lineHeight = appearance.lineHeight,
                                )
                            }
                        } else
                            Column(
                                verticalArrangement = Arrangement.spacedBy(appearance.headingGap)
                            ) {
                                if (index == 0 || !appearance.grouped)
                                    Text(
                                        "Ana",
                                        style = typography.bodyLarge,
                                        fontWeight = FontWeight.SemiBold,
                                    )
                                Text(
                                    body,
                                    style = typography.bodyLarge,
                                    lineHeight = appearance.lineHeight,
                                )
                            }
                    }
                }
            }
        } else {
            // Use the same author/continuation rules as the real chat. With
            // grouping off, every message starts a fresh author row and avatar.
            Column(verticalArrangement = Arrangement.spacedBy(appearance.contentGap)) {
                if (appearance.grouped) {
                    AppearancePreviewStandardRow(
                        appearance,
                        content,
                        typography,
                        showAvatars,
                        showTimestamps,
                    )
                } else {
                    content.forEach { body ->
                        AppearancePreviewStandardRow(
                            appearance,
                            listOf(body),
                            typography,
                            showAvatars,
                            showTimestamps,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun AppearancePreviewStandardRow(
    appearance: MessageAppearance,
    messages: List<String>,
    typography: androidx.compose.material3.Typography,
    showAvatars: Boolean,
    showTimestamps: Boolean,
) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.Top,
    ) {
        if (showAvatars) Avatar("Ana")
        Column(verticalArrangement = Arrangement.spacedBy(appearance.headingGap)) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("Ana", style = typography.bodyLarge, fontWeight = FontWeight.SemiBold)
                if (showTimestamps)
                    Text(
                        "14:02",
                        style = typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
            }
            Column(verticalArrangement = Arrangement.spacedBy(appearance.continuationGap)) {
                messages.forEach { body ->
                    Text(
                        body,
                        style = typography.bodyLarge,
                        lineHeight = appearance.lineHeight,
                    )
                }
            }
        }
    }
}
