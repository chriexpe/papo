@file:OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

// Someone's profile as a sheet (papo-compose-design §15, from docs/design.md's profile card): the
// card (`ProfileCard`), then Roles and About, Message, and the rows that act on the person. What
// the SDK says about them is the SDK's; blocking, the DM and the recovery link are its operations.

package io.github.chriexpe.papo.compose.ui.profile

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import com.papo.sdk.generated.FfiMediaSource
import com.papo.sdk.generated.FfiPresenceMark
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.MediaImages
import io.github.chriexpe.papo.compose.media.media
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.AppLanguage
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiLabel
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.common.rowShape
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ContentCopy
import io.github.chriexpe.papo.compose.ui.icons.Key
import io.github.chriexpe.papo.compose.ui.icons.PersonAdd
import io.github.chriexpe.papo.compose.ui.icons.PersonOff
import io.github.chriexpe.papo.compose.ui.onboarding.RecoveryLinkDialog
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/** A profile's banner from the SDK's media, cropped to its box; the plain surface without one. */
@Composable
internal fun PersonBanner(scope: AccountScope, media: String?, modifier: Modifier) {
    val context = LocalContext.current
    Box(modifier.background(PapoTheme.colors.surfacePillHover)) {
        if (media != null)
            AsyncImage(
                remember(media) {
                    ImageRequest.Builder(context)
                        .data(scope.media(FfiMediaSource.Blob(media)))
                        .build()
                },
                null,
                imageLoader = MediaImages.loader(context),
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
    }
}

/**
 * Someone's profile: the card, Roles, About with Member since, Message (the accent button, unless
 * it is you or someone you blocked), then Copy username, Block or Unblock (at once, Christian
 * 2026-12-13) and, for those who may, Generate recovery link.
 */
@Composable
internal fun UserProfileSheet(
    scope: AccountScope,
    id: String,
    onDismiss: () -> Unit,
    onMessage: (String) -> Unit,
) {
    val person = scope.member(id)
    val profile = scope.profile(id)
    val name = scope.memberName(id) ?: ui(R.string.someone)
    val username = person?.username.orEmpty()
    val clipboard = LocalClipboardManager.current
    val mine = id == scope.account.userId
    val blocked = scope.blocked(id)
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    LaunchedEffect(scope, id) { scope.loadProfile(id) }
    // The button turns into the other when the SDK's block list follows.
    var blocking by remember(id) { mutableStateOf(false) }
    var blockError by remember(id) { mutableStateOf("") }
    val coroutines = rememberCoroutineScope()
    var recoveryLink by remember(id) { mutableStateOf(false) }
    var copied by remember(id) { mutableStateOf(false) }
    PapoSheet(onDismiss, rows = true) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).testTag("user-profile"),
            verticalArrangement = Arrangement.spacedBy(look.spaceMd),
        ) {
            val banner = profile?.bannerMedia
            ProfileCard(
                banner = banner?.let { media -> { PersonBanner(scope, media, it) } },
                picture = { UserAvatar(id, name, it) },
                presence = scope.presence(id),
                name = name,
                handle = username.takeIf { it.isNotBlank() }?.let { "@$it" },
                status = profile?.statusMessage,
            )
            val roles = person?.roles.orEmpty()
            if (roles.isNotEmpty())
                RowGroup(label = ui(R.string.roles_2)) {
                    row {
                        FlowRow(
                            ProfileBlock(),
                            horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
                            verticalArrangement = Arrangement.spacedBy(look.spaceSm),
                        ) {
                            roles.forEach { role ->
                                val colour =
                                    role.rgb?.let {
                                        Color(it.red.toInt(), it.green.toInt(), it.blue.toInt())
                                    }
                                RoleChip(role.name.orEmpty(), colour)
                            }
                        }
                    }
                }
            val description = profile?.description
            val since =
                profile?.memberSince?.let { raw ->
                    runCatching {
                        OffsetDateTime.parse(raw)
                            .format(
                                DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
                                    .withLocale(AppLanguage.locale)
                            )
                    }
                        .getOrNull()
                }
            if (!description.isNullOrBlank() || since != null)
                RowGroup(label = ui(R.string.about)) {
                    row {
                        Column(
                            ProfileBlock(),
                            verticalArrangement = Arrangement.spacedBy(look.spaceXs),
                        ) {
                            if (!description.isNullOrBlank())
                                SelectionContainer {
                                    Text(
                                        description,
                                        style = look.type.body,
                                        color = colors.textPrimary,
                                    )
                                }
                            since?.let {
                                Text(
                                    ui(R.string.member_since_1_s, it),
                                    style = look.type.small,
                                    color = colors.textMuted,
                                )
                            }
                        }
                    }
                }
            if (!mine && !blocked)
                SheetButton(
                    ui(R.string.message_person, if (username.isBlank()) name else "@$username"),
                    onClick = { onMessage(id) },
                    container = colors.accent,
                    content = colors.accentOn,
                    modifier = Modifier.fillMaxWidth().testTag("profile-message"),
                )
            RowGroup {
                if (username.isNotBlank())
                    row {
                        SettingRow(
                            if (copied) ui(R.string.copied_username)
                            else ui(R.string.copy_username),
                            icon = Icons.Outlined.ContentCopy,
                            onClick = {
                                clipboard.setText(AnnotatedString(username))
                                copied = true
                            },
                        )
                    }
                if (!mine)
                    row {
                        SettingRow(
                            ui(if (blocked) R.string.unblock_person else R.string.block_person),
                            Modifier.testTag("profile-block-person"),
                            icon =
                                if (blocked) Icons.Outlined.PersonAdd else Icons.Outlined.PersonOff,
                            titleColor = if (blocked) colors.link else null,
                            onClick = {
                                if (!blocking) {
                                    blocking = true
                                    blockError = ""
                                    coroutines.launch {
                                        try {
                                            if (blocked) scope.session.operations().unblockUser(id)
                                            else scope.session.operations().blockUser(id)
                                        } catch (cancellation: CancellationException) {
                                            throw cancellation
                                        } catch (_: Exception) {
                                            blockError = ui(R.string.sign_in_error_failed)
                                        } finally {
                                            blocking = false
                                        }
                                    }
                                }
                            },
                        )
                    }
                if (!mine && scope.serverCapabilities?.resetOtherPassword == true)
                    row {
                        SettingRow(
                            ui(R.string.generate_recovery_link_2),
                            icon = Icons.Outlined.Key,
                            onClick = { recoveryLink = true },
                        )
                    }
            }
            if (blockError.isNotBlank()) SettingsNote(blockError, color = colors.danger)
        }
    }
    if (recoveryLink) RecoveryLinkDialog(scope, id, name) { recoveryLink = false }
}

/** A role: its colour as a dot (the accent without one) and its name, on the well. */
@Composable
private fun RoleChip(name: String, colour: Color?) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    Row(
        Modifier.clip(look.pillShape)
            .background(colors.well)
            .padding(horizontal = look.spaceMd, vertical = look.spaceSm),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
    ) {
        Box(Modifier.size(8.dp).background(colour ?: colors.accent, CircleShape))
        Text(name, style = look.type.small, color = colors.textPrimary)
    }
}

/** A block of a [RowGroup] drawn by hand: the row's shape and backing, with the rows' padding. */
@Composable
internal fun ProfileBlock(padding: Dp = PapoTheme.look.spaceLg): Modifier =
    Modifier.fillMaxWidth()
        .clip(rowShape())
        .background(PapoTheme.colors.surfaceTile)
        .padding(padding)

/** A presence mark; [ring] is the surface it sits on, so the dot reads as cut out of it. */
@Composable
internal fun PresenceDot(
    presence: FfiPresenceMark?,
    modifier: Modifier,
    small: Boolean = false,
    ring: androidx.compose.ui.graphics.Color? = null,
) {
    val colors = PapoTheme.colors
    val (color, label) =
        when (presence) {
            FfiPresenceMark.AVAILABLE -> colors.presenceOnline to "Online"
            FfiPresenceMark.AWAY -> colors.presenceAway to "Away"
            FfiPresenceMark.BUSY -> colors.presenceBusy to "Busy"
            else -> colors.presenceOffline to "Offline"
        }
    // A small dot sits on a 36 avatar in a pill; the large one on a profile card.
    val (side, width, inset) = if (small) Triple(12.dp, 2.dp, 0.dp) else Triple(18.dp, 3.dp, 4.dp)
    Box(
        modifier
            .padding(inset)
            .size(side)
            .background(color, CircleShape)
            .border(
                width,
                ring ?: if (small) colors.surfacePill else colors.surfaceTile,
                CircleShape,
            )
            .semantics { contentDescription = uiLabel(label) }
    )
}
