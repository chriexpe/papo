// Settings › Profile (papo-compose-design §2.5, §8.1): your card as others see it, pinned; Photo
// and
// Banner; then Nickname, Status and About you, and the Typing phrase, each opening its own sheet
// with
// a Save (Christian, 2026-12-12). A row shows the confirmed value: nothing is optimistic, and a
// failed save keeps the old value. Presence is the You sheet's. Text goes through the SDK's
// `changeProfile`, one field at a time, merged over what the server holds.

package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiProfileChange
import com.papo.sdk.generated.FfiUpdateBannerRequest
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.AccountScope
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.Avatar
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.TextSettingSheet
import io.github.chriexpe.papo.compose.ui.common.UserAvatar
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.icons.Image
import io.github.chriexpe.papo.compose.ui.media.ImageUse
import io.github.chriexpe.papo.compose.ui.profile.AccountProfilePreview
import io.github.chriexpe.papo.compose.ui.profile.PersonBanner
import io.github.chriexpe.papo.compose.ui.profile.PictureEditor
import io.github.chriexpe.papo.compose.ui.profile.rememberPictureChange
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** A profile text the page edits. */
private enum class ProfileText(val target: String) {
    Nickname("nickname"),
    Status("status"),
    About("about"),
    Typing("typing"),
}

/** The profile's texts as last confirmed. */
private data class OwnProfile(
    val nickname: String,
    val username: String,
    val status: String,
    val about: String,
    val typing: String,
) {
    fun of(text: ProfileText) =
        when (text) {
            ProfileText.Nickname -> nickname
            ProfileText.Status -> status
            ProfileText.About -> about
            ProfileText.Typing -> typing
        }
}

@Composable
internal fun ProfileSettings(
    scope: AccountScope,
    accountScope: String,
    onBack: () -> Unit,
    feedback: (String) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val coroutines = rememberCoroutineScope()
    val me = scope.account.userId
    LaunchedEffect(scope) { scope.loadProfile(me) }
    val saved =
        scope.profile(me)?.let { profile ->
            OwnProfile(
                nickname = profile.member.nickname.orEmpty(),
                username = profile.member.username.orEmpty(),
                status = profile.statusMessage.orEmpty(),
                about = profile.description.orEmpty(),
                typing = profile.typingPhrase.orEmpty(),
            )
        }
    var editing by remember { mutableStateOf<ProfileText?>(null) }
    // What the open sheet holds, so the pinned card shows it as it is typed.
    var draft by remember { mutableStateOf<String?>(null) }
    var banner by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val pictures = rememberPictureChange(scope) { error = it }
    val hasBanner = scope.profile(me)?.bannerMedia != null
    val nickname =
        draft.takeIf { editing == ProfileText.Nickname }
            ?: saved?.nickname?.ifBlank { null }
            ?: scope.memberName(me).orEmpty()
    val name = nickname.ifBlank { scope.memberName(me).orEmpty() }
    SettingsPage(
        ui(R.string.profile),
        onBack,
        Modifier.testTag("account-settings"),
        scope = accountScope,
        preview = {
            AccountProfilePreview(
                scope,
                displayName = name,
                username = saved?.username ?: scope.member(me)?.username.orEmpty(),
                statusMessage =
                    draft.takeIf { editing == ProfileText.Status } ?: saved?.status.orEmpty(),
            )
        },
        sheetOpen = editing != null || banner,
    ) { previewBottom ->
        if (error.isNotBlank()) SettingsError(error)
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.change_photo),
                    leading = { UserAvatar(me, name, Modifier.size(36.dp)) },
                    end = RowEnd.Opens(),
                    target = "avatar",
                    onClick = { if (!pictures.staging) pictures.pick(ImageUse.Avatar) },
                )
            }
            row {
                SettingRow(
                    ui(R.string.change_banner),
                    leading = {
                        PersonBanner(
                            scope,
                            scope.profile(me)?.bannerMedia,
                            Modifier.size(36.dp).clip(RoundedCornerShape(look.blockInner)),
                        )
                    },
                    end = RowEnd.Opens(),
                    target = "banner",
                    // With a banner set, Change and Remove; without one, the picker at once.
                    onClick = {
                        if (pictures.staging) return@SettingRow
                        if (hasBanner) banner = true else pictures.pick(ImageUse.Banner)
                    },
                )
            }
        }
        if (saved == null)
            LinearProgressIndicator(
                Modifier.fillMaxWidth(),
                color = colors.accent,
                trackColor = colors.well,
            )
        // The texts wait until the profile is read: each save merges over what it holds.
        else {
            RowGroup {
                listOf(ProfileText.Nickname, ProfileText.Status, ProfileText.About).forEach { text
                    ->
                    row {
                        SettingRow(
                            ui(text.titleId),
                            summary = saved.of(text).ifBlank { ui(R.string.not_set) },
                            end = RowEnd.Edit,
                            target = text.target,
                            onClick = { editing = text },
                        )
                    }
                }
            }
            RowGroup(label = ui(R.string.when_you_type)) {
                row {
                    SettingRow(
                        ui(R.string.typing_phrase),
                        summary = typingSample(name, saved.typing),
                        end = RowEnd.Edit,
                        target = "typing",
                        onClick = { editing = ProfileText.Typing },
                    )
                }
            }
        }
        val open = editing
        if (open != null && saved != null)
            TextSettingSheet(
                title = ui(open.titleId),
                initial = saved.of(open),
                placeholder = ui(open.titleId),
                note =
                    if (open == ProfileText.Typing)
                        ui(R.string.leave_empty_to_use_the_default_phrase)
                    else null,
                multiline = open == ProfileText.About,
                stopAt = previewBottom,
                onDraft = { draft = it },
                onSave = { text ->
                    scope.session.operations().changeProfile(open.change(text))
                    scope.loadProfile(me)
                    feedback(ui(R.string.profile_saved))
                },
                onDismiss = {
                    editing = null
                    draft = null
                },
            )
        if (banner)
            PapoSheet(onDismiss = { banner = false }, rows = true, stopAt = previewBottom) {
                RowGroup {
                    row {
                        SettingRow(
                            ui(R.string.change_banner),
                            icon = Icons.Outlined.Image,
                            onClick = {
                                banner = false
                                pictures.pick(ImageUse.Banner)
                            },
                        )
                    }
                    row {
                        SettingRow(
                            ui(R.string.remove_banner),
                            icon = Icons.Outlined.DeleteOutline,
                            target = "remove-banner",
                            onClick = {
                                banner = false
                                error = ""
                                coroutines.launch {
                                    try {
                                        scope.session
                                            .operations()
                                            .updateBanner(FfiUpdateBannerRequest("", ""))
                                        scope.loadProfile(me)
                                        feedback(ui(R.string.banner_removed))
                                    } catch (cancellation: CancellationException) {
                                        throw cancellation
                                    } catch (_: Exception) {
                                        error = ui(R.string.couldn_t_save_changes)
                                    }
                                }
                            },
                        )
                    }
                }
            }
    }
    PictureEditor(pictures, scope, feedback)
}

private val ProfileText.titleId: Int
    get() =
        when (this) {
            ProfileText.Nickname -> R.string.display_name
            ProfileText.Status -> R.string.status_message
            ProfileText.About -> R.string.about_you
            ProfileText.Typing -> R.string.typing_phrase
        }

/** Only this text, so the SDK merges it over the rest of the profile. */
private fun ProfileText.change(text: String) =
    when (this) {
        ProfileText.Nickname ->
            FfiProfileChange(
                nickname = text,
                statusMessage = null,
                description = null,
                typing = null,
            )
        ProfileText.Status ->
            FfiProfileChange(
                nickname = null,
                statusMessage = text,
                description = null,
                typing = null,
            )
        ProfileText.About ->
            FfiProfileChange(
                nickname = null,
                statusMessage = null,
                description = text,
                typing = null,
            )
        ProfileText.Typing ->
            FfiProfileChange(
                nickname = null,
                statusMessage = null,
                description = null,
                typing = text,
            )
    }

/** How others see you typing: "••• Lia is typing…", or with the phrase set. */
private fun typingSample(name: String, phrase: String) =
    "•••  $name ${phrase.ifBlank { ui(R.string.is_typing) }}"
