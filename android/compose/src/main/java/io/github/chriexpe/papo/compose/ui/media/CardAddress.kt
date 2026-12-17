// The address line that ends a card under Links that have a card › In the card
// (papo-link-cards-design §2.1): the card is the link now, so it says where it leads. The `link`
// icon, then the address without its scheme in mono: the host at 500 in `text.secondary`, never
// cut, the rest in `text.muted`, cut at its end. Neither underlined nor in the accent. Which cards
// have one, and its parts, are the SDK's (`FfiLinkCard.address`).

package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiCardAddress
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.icons.Link
import io.github.chriexpe.papo.compose.ui.messages.markdownHref
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The address line's drawn height and the height its press reaches (§2.1). */
private val ADDRESS_HEIGHT = 22.dp
private val ADDRESS_TOUCH = 44.dp

/**
 * The card being drawn's address line, which [CardFrame] puts last; null draws none. Every kind
 * draws its parts inside the same frame, so the frame, not each kind, ends the card with it.
 */
internal val LocalCardAddress = staticCompositionLocalOf<CardAddressLine?> { null }

/** A card's address and what a hold on it does (the card's actions, which list its links). */
internal class CardAddressLine(val address: FfiCardAddress, val onActions: () -> Unit)

/** The address line: a press opens the link by §9's rules, a hold opens the card's actions. */
@Composable
internal fun CardAddressRow(line: CardAddressLine) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val uriHandler = LocalUriHandler.current
    val address = line.address
    val style = look.type.mono.copy(fontSize = look.type.caption.fontSize)
    Row(
        Modifier.fillMaxWidth()
            .touchTarget(ADDRESS_HEIGHT, ADDRESS_TOUCH)
            .testTag("card-address")
            .combinedClickable(
                role = Role.Button,
                onClickLabel = ui(R.string.card_address_label, address.host),
                onClick = {
                    markdownHref("", address.address)?.let {
                        runCatching { uriHandler.openUri(it) }
                    }
                },
                onLongClick = line.onActions,
            ),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // The gap follows the icon only: the host and the rest read as one address.
        Icon(
            Icons.Outlined.Link,
            null,
            Modifier.padding(end = 6.dp).size(13.dp),
            tint = colors.textMuted,
        )
        Text(
            address.host,
            style = style.copy(fontWeight = FontWeight.Medium),
            color = colors.textSecondary,
            maxLines = 1,
            softWrap = false,
        )
        Text(
            address.rest,
            Modifier.weight(1f),
            style = style,
            color = colors.textMuted,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
