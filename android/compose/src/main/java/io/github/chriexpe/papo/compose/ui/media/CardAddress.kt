// A card's real destination. Opening and copying use the same actions as message links.
package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.papo.sdk.generated.FfiCardAddress
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.icons.Link
import io.github.chriexpe.papo.compose.ui.messages.MessageLinkRow
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

@Composable
internal fun CardAddress(address: FfiCardAddress, page: String? = null) {
    val handler = LocalUriHandler.current
    val colors = PapoTheme.colors
    val mono = PapoTheme.look.type.mono.copy(fontSize = 12.sp)
    var menu by remember(page) { mutableStateOf(false) }
    val label = ui(R.string.card_link_open, address.host)
    val action =
        if (page != null)
            Modifier.combinedClickable(
                onClickLabel = label,
                onClick = { runCatching { handler.openUri(page) } },
                onLongClick = { menu = true },
            )
        else Modifier
    Row(
        Modifier.fillMaxWidth().then(action).heightIn(min = 22.dp).semantics(
            mergeDescendants = true
        ) {
            contentDescription = label
        },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Outlined.Link, null, Modifier.size(13.dp), tint = colors.textMuted)
        Spacer(Modifier.width(6.dp))
        Text(
            address.host,
            style = mono,
            fontWeight = FontWeight.Medium,
            color = colors.textSecondary,
        )
        Text(
            address.rest,
            Modifier.weight(1f),
            style = mono,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            color = colors.textMuted,
        )
    }
    if (menu && page != null)
        PapoSheet(onDismiss = { menu = false }, rows = true) {
            RowGroup { row { MessageLinkRow(page) { menu = false } } }
        }
}
