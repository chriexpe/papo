package io.github.chriexpe.papo.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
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
        val host = externalLinkHost(url)
        AlertDialog(
            onDismissRequest = { pending = null },
            modifier = Modifier.testTag("external-link-confirmation"),
            icon = { Icon(Icons.Outlined.OpenInNew, null) },
            title = { Text(ui(R.string.open_external_link)) },
            text = {
                Column(
                    Modifier.heightIn(max = 320.dp).verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Text(ui(R.string.this_link_opens_outside_papo))
                    if (host != null) Text(host, style = MaterialTheme.typography.titleMedium)
                    Text(url, style = MaterialTheme.typography.bodySmall)
                    if (host != null)
                        Row(
                            Modifier.clickable { rememberHost = !rememberHost },
                            verticalAlignment = androidx.compose.ui.Alignment.CenterVertically,
                        ) {
                            Checkbox(rememberHost, { rememberHost = it })
                            Text(ui(R.string.always_trust_1_s, host))
                        }
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        if (rememberHost && host != null) prefs.trust(host)
                        pending = null
                        launch(url)
                    }
                ) {
                    Text(ui(R.string.open_link))
                }
            },
            dismissButton = {
                TextButton(onClick = { pending = null }) { Text(ui(R.string.cancel)) }
            },
        )
    }
    if (failed)
        AlertDialog(
            onDismissRequest = { failed = false },
            title = { Text(ui(R.string.couldn_t_open_link)) },
            text = { Text(ui(R.string.no_app_is_available_to_open_this_link)) },
            confirmButton = { TextButton(onClick = { failed = false }) { Text(ui(R.string.ok)) } },
        )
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
