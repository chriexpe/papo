package io.github.chriexpe.papo.compose

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** "N people", as the overview and the role list count them. */
internal fun administrationPeople(count: Int) = uiQuantity(R.plurals.people_count, count)

/** A server settings page's empty line. */
@Composable
internal fun AdministrationEmpty(text: String) {
    Text(text, Modifier.padding(20.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
}

/**
 * A server settings delete confirmation (§4.1): the question, what is lost, and Delete in danger;
 * both buttons wait while [busy].
 */
@Composable
internal fun AdministrationDelete(
    title: String,
    text: String,
    busy: Boolean,
    onDismiss: () -> Unit,
    onDelete: () -> Unit,
) {
    ConfirmSheet(
        Confirmation(question = title, message = text, action = ui(R.string.delete)),
        onConfirm = onDelete,
        onCancel = onDismiss,
        busy = busy,
    )
}

/** A labelled switch row of a server settings page (as before). */
@Composable
internal fun AdministrationToggle(
    title: String,
    value: Boolean,
    enabled: Boolean,
    target: String = "",
    onChange: (Boolean) -> Unit,
) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).then(settingTarget(target)),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(title, Modifier.weight(1f))
        Switch(
            value,
            onChange,
            Modifier.semantics { contentDescription = title },
            enabled = enabled,
        )
    }
}
