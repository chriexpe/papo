@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiServerCapabilities
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.CachedImage
import io.github.chriexpe.papo.compose.media.MediaImages
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.Avatar
import io.github.chriexpe.papo.compose.ui.common.avatarShape
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.media.ManagedAsyncImage

// The backend currently checks manage_server on both ban and unban. The raw
// banMembers bit still belongs to role editing and must round-trip independently.
@Composable
internal fun ServerIcon(name: String, image: CachedImage?, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    var loaded by remember(image) { mutableStateOf(false) }
    Box(
        modifier.size(48.dp).clip(avatarShape()).testTag("server-icon").semantics {
            contentDescription = ui(R.string.label_1_s_server_icon, name)
            stateDescription = if (loaded) ui(R.string.icon_loaded) else uiLabel("Initials")
        }
    ) {
        if (!loaded) Avatar(name, Modifier.fillMaxSize())
        image?.let {
            ManagedAsyncImage(
                it,
                null,
                MediaImages.loader(context),
                Modifier.fillMaxSize(),
                ContentScale.Crop,
                onSuccess = { loaded = true },
                onError = { loaded = false },
                retentionKey = "server/${it.identity}",
                eager = true,
            )
        }
    }
}

/** Any server-wide administration the account may do, as the old capability rule counted it. */
internal val FfiServerCapabilities.canAdmin
    get() = manageServer || manageChannels || manageRoles || manageWebhooks
