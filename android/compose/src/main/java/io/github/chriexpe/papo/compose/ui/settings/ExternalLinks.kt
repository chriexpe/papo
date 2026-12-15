package io.github.chriexpe.papo.compose.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.PapoSheet
import io.github.chriexpe.papo.compose.ui.common.PapoSwitch
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.common.SheetButton
import io.github.chriexpe.papo.compose.ui.common.SheetButtonPair
import io.github.chriexpe.papo.compose.ui.common.WellField
import io.github.chriexpe.papo.compose.ui.icons.DeleteOutline
import io.github.chriexpe.papo.compose.ui.onboarding.isRecoveryIntent
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent
import java.net.IDN
import java.net.URI

/**
 * Trust is an exact canonical hostname, never a suffix or a display label. Unicode hosts are
 * displayed as ASCII so the remembered identity is visible.
 */
internal fun externalLinkHost(raw: String): String? = runCatching {
    val uri = android.net.Uri.parse(raw)
    if (
        uri.scheme?.lowercase(java.util.Locale.ROOT) !in setOf("http", "https") ||
            uri.userInfo != null
    )
        return null
    val host = uri.host?.trimEnd('.')?.takeIf { it.isNotBlank() } ?: return null
    if (host.contains(':')) return URI(raw).host?.lowercase(java.util.Locale.ROOT)
    IDN.toASCII(host, IDN.USE_STD3_ASCII_RULES).lowercase(java.util.Locale.ROOT)
}
    .getOrNull()

internal fun trustedDomain(raw: String): String? {
    val value = raw.trim()
    if (value.any { it.isWhitespace() } || value.contains('@')) return null
    val url = if (value.contains("://")) value else "https://$value"
    val parsed = android.net.Uri.parse(url)
    if (parsed.query != null || parsed.fragment != null || parsed.path !in listOf(null, "", "/"))
        return null
    return externalLinkHost(url)
}

@Composable
internal fun ExternalLinkHost(onRecovery: (String) -> Unit, content: @Composable () -> Unit) {
    val system = LocalUriHandler.current
    val prefs = LocalClientPreferences.current
    var pending by remember { mutableStateOf<String?>(null) }
    var rememberHost by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    fun launch(url: String) {
        failed = runCatching { system.openUri(url) }.isFailure
    }
    val handler =
        remember(system, prefs, onRecovery) {
            object : UriHandler {
                override fun openUri(uri: String) {
                    if (isRecoveryIntent(uri)) {
                        onRecovery(uri)
                        return
                    }
                    val host = externalLinkHost(uri)
                    val mail = runCatching {
                        URI(uri).scheme.equals("mailto", true) &&
                            !uri.contains('\n') &&
                            !uri.contains('\r')
                    }
                        .getOrDefault(false)
                    if (host == null && !mail) return
                    if (
                        !prefs.boolean("confirm-external-links") ||
                            host != null && host in prefs.trustedDomains
                    )
                        launch(uri)
                    else {
                        rememberHost = false
                        pending = uri
                    }
                }
            }
        }
    CompositionLocalProvider(LocalUriHandler provides handler, content = content)
    pending?.let { url ->
        LinkConfirmation(url, rememberHost, { rememberHost = it }) { open ->
            if (open) {
                val host = externalLinkHost(url)
                if (rememberHost && host != null) prefs.trust(host)
                launch(url)
            }
            pending = null
        }
    }
    if (failed)
        PapoSheet(onDismiss = { failed = false }, title = ui(R.string.couldn_t_open_link)) {
            Text(
                ui(R.string.no_app_is_available_to_open_this_link),
                Modifier.padding(horizontal = PapoTheme.look.spaceXs),
                style = PapoTheme.look.type.body,
                color = PapoTheme.colors.textSecondary,
            )
            SheetButton(
                ui(R.string.ok),
                onClick = { failed = false },
                container = PapoTheme.colors.surfacePillHover,
                content = PapoTheme.colors.textPrimary,
                modifier = Modifier.fillMaxWidth().padding(top = PapoTheme.look.spaceMd),
            )
        }
}

/**
 * "Open this link?" (`docs/design.md` §9 Links), in the confirmations' shape (§4.1): the full
 * address with its host in bold, the switch that adds the host to Trusted domains, then Cancel and
 * Open. Opening loses nothing, so Open is the accent, not danger. [onClose] gets whether to open.
 */
@Composable
private fun LinkConfirmation(
    url: String,
    rememberHost: Boolean,
    onRememberHost: (Boolean) -> Unit,
    onClose: (Boolean) -> Unit,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val host = externalLinkHost(url)
    val address = buildAnnotatedString {
        val at = host?.let { url.indexOf(it) } ?: -1
        if (at < 0) append(url)
        else {
            append(url.substring(0, at))
            withStyle(SpanStyle(fontWeight = FontWeight.SemiBold, color = colors.textPrimary)) {
                append(host)
            }
            append(url.substring(at + host!!.length))
        }
    }
    PapoSheet(
        onDismiss = { onClose(false) },
        title = ui(R.string.open_this_link),
    ) {
        Text(
            address,
            Modifier.padding(horizontal = look.spaceXs)
                .heightIn(max = 160.dp)
                .verticalScroll(rememberScrollState())
                .testTag("external-link-confirmation"),
            style = look.type.body,
            color = colors.textSecondary,
        )
        // On the sheet itself, as the confirmations' content is: a row block would hide Cancel.
        if (host != null)
            Row(
                Modifier.fillMaxWidth()
                    .clip(look.pillShape)
                    .toggleable(rememberHost, role = Role.Switch, onValueChange = onRememberHost)
                    .heightIn(min = 48.dp)
                    .padding(horizontal = look.spaceXs),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
            ) {
                Text(
                    ui(R.string.always_open_links_from_1_s, host),
                    Modifier.weight(1f),
                    style = look.type.body,
                    color = colors.textPrimary,
                )
                PapoSwitch(rememberHost)
            }
        SheetButtonPair(
            ui(R.string.open),
            onAction = { onClose(true) },
            onCancel = { onClose(false) },
            container = colors.accent,
            content = colors.accentOn,
        )
    }
}

/**
 * Settings › General › Trusted domains: sites that open without the confirmation. A domain is added
 * from the field and removed at once (`docs/design.md` §8: undone the same way).
 */
@Composable
internal fun TrustedDomainSettings(onBack: () -> Unit) {
    val prefs = LocalClientPreferences.current
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    var domain by remember { mutableStateOf("") }
    val host = trustedDomain(domain)
    SettingsPage(
        ui(R.string.trusted_domains),
        onBack,
        Modifier.testTag("link-settings"),
        scope = ui(R.string.scope_device),
    ) {
        SettingsNote(ui(R.string.trusted_domains_description))
        // On a tile, as rows are: the well alone would barely show on the panel.
        Row(
            Modifier.fillMaxWidth()
                .clip(RoundedCornerShape(look.blockOuter))
                .background(colors.surfaceTile)
                .then(settingTarget("trusted-domains"))
                .padding(look.spaceSm),
            verticalAlignment = androidx.compose.ui.Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(look.spaceSm),
        ) {
            WellField(
                domain,
                { domain = it },
                ui(R.string.domain),
                Modifier.weight(1f).testTag("trusted-domain-field"),
            )
            SheetButton(
                ui(R.string.add),
                onClick = {
                    host?.let(prefs::trust)
                    domain = ""
                },
                container = colors.accent,
                content = colors.accentOn,
                enabled = host != null,
            )
        }
        if (prefs.trustedDomains.isEmpty()) SettingsNote(ui(R.string.no_trusted_domains_yet))
        else
            RowGroup {
                prefs.trustedDomains.sorted().forEach { entry ->
                    row {
                        SettingRow(entry) {
                            IconButton(onClick = { prefs.untrust(entry) }) {
                                Icon(
                                    Icons.Outlined.DeleteOutline,
                                    ui(R.string.remove_trusted_domain_1_s, entry),
                                    tint = colors.textSecondary,
                                )
                            }
                        }
                    }
                }
            }
    }
}
