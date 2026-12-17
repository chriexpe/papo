// Links that have a card's sheet (papo-link-cards-design §2.1; papo-compose-design §4 and §8): a
// live example pinned at its top, one message with a comment, a long link and its card, drawn
// as the chosen position draws it, then the three positions in a segmented control. A choice
// applies at once; rows are measured again keeping the reading position, as a density change.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCardAddress
import com.papo.sdk.generated.FfiCardLinkSetting
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.media.CardAddressLine
import io.github.chriexpe.papo.compose.ui.media.CardAddressRow
import io.github.chriexpe.papo.compose.ui.media.ProviderMark
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The example's link: long enough to take more than a line on a phone. */
private const val EXAMPLE_LINK =
    "https://example.com/articles/2026/how-a-link-card-says-where-it-leads?from=papo"
private const val EXAMPLE_HOST = "example.com"

/** The positions, in the control's order. */
private val POSITIONS =
    listOf(FfiCardLinkSetting.WHOLE, FfiCardLinkSetting.ONE_LINE, FfiCardLinkSetting.IN_CARD)

/** A position's name. */
internal val FfiCardLinkSetting.labelId: Int
    get() =
        when (this) {
            FfiCardLinkSetting.WHOLE -> R.string.card_link_whole
            FfiCardLinkSetting.ONE_LINE -> R.string.card_link_one_line
            FfiCardLinkSetting.IN_CARD -> R.string.card_link_in_card
        }

@Composable
internal fun CardLinksSheet(onDismiss: () -> Unit) {
    val prefs = LocalClientPreferences.current
    val look = PapoTheme.look
    PapoSheet(onDismiss = onDismiss, title = ui(R.string.card_link_setting), onDone = onDismiss) {
        Column(
            Modifier.testTag("card-links-sheet"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            CardLinksExample(prefs.cardLinks)
            SegmentedControl(
                POSITIONS,
                prefs.cardLinks,
                label = { ui(it.labelId) },
                onSelect = prefs::setCardLinks,
            )
        }
    }
}

/** The example message under [setting]: its comment, its link as drawn, its card. */
@Composable
internal fun CardLinksExample(setting: FfiCardLinkSetting) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Column(
        Modifier.fillMaxWidth().testTag("card-links-example"),
        verticalArrangement = Arrangement.spacedBy(look.spaceSm),
    ) {
        Text(
            ui(R.string.card_link_example_comment),
            style = look.type.body,
            color = colors.textPrimary,
        )
        when (setting) {
            FfiCardLinkSetting.WHOLE ->
                Text(EXAMPLE_LINK, style = look.type.body, color = colors.accent)
            FfiCardLinkSetting.ONE_LINE ->
                Text(
                    EXAMPLE_LINK,
                    style = look.type.body,
                    color = colors.accent,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            FfiCardLinkSetting.IN_CARD -> {}
        }
        // The card as the timeline frames it: its rule, the provider, the title, and under In
        // the card its address.
        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
            Column(Modifier.width(2.dp).fillMaxHeight().background(colors.lineStrong)) {}
            Column(
                Modifier.padding(start = 12.dp).weight(1f),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                ProviderMark(EXAMPLE_HOST, colors.lineStrong)
                Text(
                    ui(R.string.card_link_example_title),
                    style = look.type.bodyStrong,
                    color = colors.textPrimary,
                    fontWeight = FontWeight.SemiBold,
                )
                if (setting == FfiCardLinkSetting.IN_CARD)
                    CardAddressRow(
                        CardAddressLine(
                            FfiCardAddress(
                                host = EXAMPLE_HOST,
                                rest = EXAMPLE_LINK.removePrefix("https://$EXAMPLE_HOST"),
                                address = EXAMPLE_LINK,
                            ),
                            onActions = {},
                        )
                    )
            }
        }
    }
}
