@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package io.github.chriexpe.papo.compose.ui.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** The Profile page's card: banner, photo, name, username and status as others will see them. */
@Composable
internal fun AccountProfilePreview(
    scope: AccountScope,
    displayName: String,
    username: String,
    statusMessage: String,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val me = scope.account.userId
    Column(
        Modifier.fillMaxWidth()
            .clip(RoundedCornerShape(look.blockOuter))
            .background(colors.surfacePill)
    ) {
        Box(Modifier.fillMaxWidth()) {
            PersonBanner(
                scope,
                scope.profile(me)?.bannerMedia,
                Modifier.fillMaxWidth().height(88.dp),
            )
            UserAvatar(
                me,
                displayName,
                Modifier.padding(start = look.spaceLg, top = 52.dp).size(64.dp),
            )
        }
        Column(
            Modifier.padding(horizontal = look.spaceLg)
                .padding(top = look.spaceSm, bottom = look.spaceLg),
            verticalArrangement = Arrangement.spacedBy(look.spaceXs),
        ) {
            Text(displayName, style = look.type.title, color = colors.textPrimary, maxLines = 1)
            Text("@$username", style = look.type.small, color = colors.textMuted, maxLines = 1)
            if (statusMessage.isNotBlank())
                Text(
                    statusMessage,
                    style = look.type.body,
                    color = colors.textSecondary,
                    maxLines = 2,
                    overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
                )
        }
    }
}
