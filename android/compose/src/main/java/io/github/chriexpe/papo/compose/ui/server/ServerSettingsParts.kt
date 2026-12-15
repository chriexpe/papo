package io.github.chriexpe.papo.compose.ui.server

import androidx.compose.runtime.Composable
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.session.uiQuantity
import io.github.chriexpe.papo.compose.ui.common.ConfirmSheet
import io.github.chriexpe.papo.compose.ui.common.Confirmation

/** "N people", as the overview and the role list count them. */
internal fun administrationPeople(count: Int) = uiQuantity(R.plurals.people_count, count)

/**
 * A server settings delete confirmation (§4.1): the question, what is lost, and Delete in danger;
 * both buttons wait while [busy].
 */
@Composable
internal fun AdministrationDelete(
    title: String,
    text: String,
    busy: Boolean,
    error: String,
    onDismiss: () -> Unit,
    onDelete: () -> Unit,
) {
    ConfirmSheet(
        Confirmation(question = title, message = text, action = ui(R.string.delete)),
        onConfirm = onDelete,
        onCancel = onDismiss,
        busy = busy,
        error = error,
    )
}
