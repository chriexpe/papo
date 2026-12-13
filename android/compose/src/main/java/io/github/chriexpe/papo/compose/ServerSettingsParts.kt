package io.github.chriexpe.papo.compose

import androidx.compose.runtime.Composable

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
