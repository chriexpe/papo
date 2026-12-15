package io.github.chriexpe.papo.compose.ui.conversation

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.GlassPill
import io.github.chriexpe.papo.compose.ui.icons.ArrowDownward
import io.github.chriexpe.papo.compose.ui.icons.DoneAll
import io.github.chriexpe.papo.compose.ui.icons.HourglassEmpty
import io.github.chriexpe.papo.compose.ui.theme.LocalUiDimensions

/**
 * The pills above the composer: the catch-up hourglass and the bottom action (first new arrival /
 * latest messages when away from the bottom, or an explicit clear-catch-up checkmark once settled
 * at the latest message with an active catch-up block).
 */
@Composable
internal fun BoxScope.ConversationShortcuts(
    composerHeight: Dp,
    hourglass: Boolean,
    latest: Boolean,
    clearsCatchUp: Boolean,
    arrivals: Int,
    latestLabel: String,
    onHourglass: () -> Unit,
    onLatest: () -> Unit,
) {
    val dimensions = LocalUiDimensions.current
    Column(
        Modifier.align(Alignment.BottomEnd)
            .padding(
                end = dimensions.composerPadding + dimensions.surfaceInset,
                bottom = composerHeight + 8.dp,
            ),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        horizontalAlignment = Alignment.End,
    ) {
        if (hourglass)
            GlassPill(radius = 18) {
                IconButton(
                    onClick = onHourglass,
                    modifier = Modifier.size(48.dp).testTag("hourglass-shortcut"),
                ) {
                    Icon(
                        Icons.Outlined.HourglassEmpty,
                        ui(R.string.go_to_oldest_unread_message_in_catch_up_block),
                    )
                }
            }
        if (latest)
            BadgedBox(
                badge = {
                    if (!clearsCatchUp && arrivals > 0)
                        Badge(Modifier.testTag("latest-count")) { Text(shortcutCount(arrivals)) }
                }
            ) {
                GlassPill(
                    Modifier.testTag(if (clearsCatchUp) "clear-catch-up" else "latest-messages"),
                    radius = 18,
                ) {
                    IconButton(onClick = onLatest, modifier = Modifier.size(48.dp)) {
                        if (clearsCatchUp)
                            Icon(
                                Icons.Outlined.DoneAll,
                                latestLabel,
                                tint = MaterialTheme.colorScheme.primary,
                            )
                        else Icon(Icons.Outlined.ArrowDownward, latestLabel)
                    }
                }
            }
    }
}

private fun shortcutCount(count: Int) = if (count > 99) "99+" else count.toString()

/** The step back to "following" after a jump: first unread arrival, then the latest. */
internal enum class LatestPhase {
    FirstNew,
    Latest,
}
