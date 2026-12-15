// Confirmations (papo-compose-design §4.1, Christian 2026-12-12): what loses something asks
// first, in a bottom sheet with the question as its title, what will be lost unboxed, and two
// equal buttons across the full width, Cancel on the left and the action in danger on the right.
// From inside a sheet the sheet itself turns into it ([ConfirmStep]). Dismissing means Cancel.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.design.pressScale
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

/** What a confirmation asks and does. */
internal data class Confirmation(
    /** The question, as the sheet's title ("Remove this server?"). */
    val question: String,
    /** What will be lost, shown unboxed under it. */
    val message: String,
    /** The action's label, in danger ("Remove"). */
    val action: String,
    /** A note above the buttons ("Recorded in the audit log"), when there is one. */
    val note: String? = null,
)

/** A confirmation in a sheet of its own. */
@Composable
internal fun ConfirmSheet(
    confirmation: Confirmation,
    onConfirm: () -> Unit,
    onCancel: () -> Unit,
    busy: Boolean = false,
    error: String = "",
) {
    PapoSheet(onDismiss = onCancel, title = confirmation.question, dismissible = !busy) {
        ConfirmBody(confirmation, onConfirm, onCancel, busy, error)
    }
}

/**
 * The confirmation as the current step of a sheet already open: the caller's [PapoSheet] shows
 * [Confirmation.question] as its title and this as its content.
 */
@Composable
internal fun ColumnScope.ConfirmStep(
    confirmation: Confirmation,
    onConfirm: () -> Unit,
    onCancel: () -> Unit,
    busy: Boolean = false,
    error: String = "",
) = ConfirmBody(confirmation, onConfirm, onCancel, busy, error)

@Composable
private fun ConfirmBody(
    confirmation: Confirmation,
    onConfirm: () -> Unit,
    onCancel: () -> Unit,
    busy: Boolean,
    error: String,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Text(
        confirmation.message,
        Modifier.padding(horizontal = look.spaceXs),
        style = look.type.body,
        color = colors.textSecondary,
    )
    if (error.isNotBlank())
        Text(
            error,
            Modifier.padding(horizontal = look.spaceXs).semantics {
                liveRegion = LiveRegionMode.Polite
            },
            style = look.type.small,
            color = colors.danger,
        )
    confirmation.note?.let {
        Text(
            it,
            Modifier.padding(horizontal = look.spaceXs, vertical = look.spaceXs),
            style = look.type.small,
            color = colors.textMuted,
        )
    }
    SheetButtonPair(
        confirmation.action,
        onConfirm,
        onCancel,
        container = colors.danger,
        content = colors.dangerOn,
        busy = busy,
    )
}

/**
 * A sheet's two equal buttons across its width: Cancel on the left, the action on the right in
 * [container] (danger for what loses something, the accent otherwise). Both wait while [busy]; the
 * action also while not [actionEnabled].
 */
@Composable
internal fun SheetButtonPair(
    action: String,
    onAction: () -> Unit,
    onCancel: () -> Unit,
    container: androidx.compose.ui.graphics.Color,
    content: androidx.compose.ui.graphics.Color,
    busy: Boolean = false,
    actionEnabled: Boolean = true,
    actionTag: String? = null,
    modifier: Modifier = Modifier,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Row(
        modifier.fillMaxWidth().padding(top = look.spaceMd),
        horizontalArrangement = Arrangement.spacedBy(look.spaceMd),
    ) {
        SheetButton(
            ui(R.string.cancel),
            onClick = onCancel,
            enabled = !busy,
            // The pill's pressed step: visible on either sheet surface, the text floors held.
            container = colors.surfacePillHover,
            content = colors.textPrimary,
            modifier = Modifier.weight(1f),
        )
        SheetButton(
            action,
            onClick = onAction,
            enabled = !busy && actionEnabled,
            container = container,
            content = content,
            busy = busy,
            modifier =
                Modifier.weight(1f).then(actionTag?.let { Modifier.testTag(it) } ?: Modifier),
        )
    }
}

/** A full-width capsule button for a sheet's foot, 48 tall, with `press`. */
@Composable
internal fun SheetButton(
    label: String,
    onClick: () -> Unit,
    container: androidx.compose.ui.graphics.Color,
    content: androidx.compose.ui.graphics.Color,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    busy: Boolean = false,
) {
    val look = PapoTheme.look
    val interactions = remember { MutableInteractionSource() }
    Button(
        onClick = onClick,
        enabled = enabled,
        interactionSource = interactions,
        shape = look.pillShape,
        colors =
            ButtonDefaults.buttonColors(
                containerColor = container,
                contentColor = content,
                disabledContainerColor = container,
                disabledContentColor = content.copy(alpha = 0.6f),
            ),
        modifier = modifier.heightIn(min = 48.dp).pressScale(interactions),
    ) {
        Box(contentAlignment = Alignment.Center) {
            if (busy)
                CircularProgressIndicator(Modifier.size(18.dp), color = content, strokeWidth = 2.dp)
            else Text(label, style = look.type.bodyStrong, maxLines = 1)
        }
    }
}
