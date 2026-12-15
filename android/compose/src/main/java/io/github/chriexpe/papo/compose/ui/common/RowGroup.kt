// Rows in grouped blocks (papo-compose-design §3, §8.1; `docs/design.md` §8): every setting or
// action is a row; rows in a group are one block, 2 apart, the block's outer corners 18 and the
// inner ones 4; a destructive row is last and separate. Owns the block, the row and the switch;
// what a row opens or changes is the caller's.

package io.github.chriexpe.papo.compose.ui.common

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.ExpandMore
import io.github.chriexpe.papo.compose.ui.messages.key
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.settings.settingTarget
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.accent

/** The shape the enclosing [RowGroup] gives the row at this position. */
private val LocalRowShape = staticCompositionLocalOf<Shape> { RoundedCornerShape(18.dp) }

/**
 * The shape the enclosing [RowGroup] gives a row drawn by hand, for a row [SettingRow] cannot be.
 */
@Composable internal fun rowShape(): Shape = LocalRowShape.current

/** Collects a group's rows; each is laid out in the block with its position's corners. */
internal class RowGroupScope {
    internal val rows = mutableListOf<@Composable () -> Unit>()

    fun row(content: @Composable () -> Unit) {
        rows += content
    }
}

/**
 * One block of rows under an optional [label]. A destructive row goes in a group of its own after
 * the others (§3).
 */
@Composable
internal fun RowGroup(
    modifier: Modifier = Modifier,
    label: String? = null,
    content: RowGroupScope.() -> Unit,
) {
    val look = PapoTheme.look
    val colors = PapoTheme.colors
    val rows = RowGroupScope().apply(content).rows
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(look.spaceXs)) {
        if (label != null)
            Text(
                label,
                Modifier.padding(start = look.spaceMd, top = look.spaceMd, bottom = look.spaceXs),
                style = look.type.captionMedium,
                color = colors.textMuted,
            )
        rows.forEachIndexed { index, row ->
            val outer = look.blockOuter
            val inner = look.blockInner
            val shape =
                RoundedCornerShape(
                    topStart = if (index == 0) outer else inner,
                    topEnd = if (index == 0) outer else inner,
                    bottomStart = if (index == rows.lastIndex) outer else inner,
                    bottomEnd = if (index == rows.lastIndex) outer else inner,
                )
            CompositionLocalProvider(LocalRowShape provides shape) { row() }
        }
    }
}

/**
 * The most a value beside its title takes, so it sits at the row's end and a long one is cut
 * instead of squeezing the title.
 */
private val VALUE_WIDTH = 168.dp

/**
 * A [RowGroup] laid out lazily, for a long list: [label] over [items], each drawn by [row] with its
 * position's corners.
 */
internal fun <T> LazyListScope.rowGroupItems(
    items: List<T>,
    key: (T) -> Any,
    label: String? = null,
    row: @Composable (T) -> Unit,
) {
    // A label never stands over an empty group.
    if (label != null && items.isNotEmpty())
        item(key = "label/$label") {
            Text(
                label,
                Modifier.padding(
                    start = PapoTheme.look.spaceMd,
                    top = PapoTheme.look.spaceMd,
                    bottom = PapoTheme.look.spaceXs,
                ),
                style = PapoTheme.look.type.captionMedium,
                color = PapoTheme.colors.textMuted,
            )
        }
    itemsIndexed(items, key = { _, it -> key(it) }) { index, entry ->
        val look = PapoTheme.look
        val outer = look.blockOuter
        val inner = look.blockInner
        val shape =
            RoundedCornerShape(
                topStart = if (index == 0) outer else inner,
                topEnd = if (index == 0) outer else inner,
                bottomStart = if (index == items.lastIndex) outer else inner,
                bottomEnd = if (index == items.lastIndex) outer else inner,
            )
        CompositionLocalProvider(LocalRowShape provides shape) { row(entry) }
    }
}

/** Android's text scale from which a row's value moves under its title. */
private const val LARGE_TEXT_SCALE = 1.5f

/** What a row ends in (`docs/design.md` §8, Rows). */
internal sealed interface RowEnd {
    /** Opens a sub-page or a sheet: an optional value, then ›. */
    data class Opens(val value: String? = null) : RowEnd

    /** A choice that opens a sheet: the value, then ⌄. */
    data class Choice(val value: String) : RowEnd

    /** Flips at once; while [enabled] is false (its value still loading or saving) it waits. */
    data class Switch(
        val on: Boolean,
        val enabled: Boolean = true,
        val onChange: (Boolean) -> Unit,
    ) : RowEnd

    /** A text setting: ✎, and the row opens its sheet (§8.1). */
    data object Edit : RowEnd

    /** Runs at once, or the row's own content. */
    data object Nothing : RowEnd
}

/**
 * A setting or action row: an optional line [icon] in a circle (or [leading], such as a person's
 * avatar), the [title], a one-line [summary] and its [end]. [danger] draws the title in danger for
 * a destructive action; [titleColor] gives it another colour, such as a person's role colour.
 * [target] marks the row a settings search can jump to. With [selected] set the row is one choice
 * of a list (a radio button to TalkBack) and [onClick] picks it.
 */
@Composable
internal fun SettingRow(
    title: String,
    modifier: Modifier = Modifier,
    summary: String? = null,
    icon: ImageVector? = null,
    end: RowEnd = RowEnd.Nothing,
    danger: Boolean = false,
    target: String = "",
    onClick: (() -> Unit)? = null,
    selected: Boolean? = null,
    leading: (@Composable () -> Unit)? = null,
    titleColor: Color? = null,
    trailing: (@Composable RowScope.() -> Unit)? = null,
) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    val shape = LocalRowShape.current
    // With large text a value beside the title would break both mid-word: it goes under it.
    val valueUnder = LocalDensity.current.fontScale >= LARGE_TEXT_SCALE
    val value =
        when (end) {
            is RowEnd.Choice -> end.value
            is RowEnd.Opens -> end.value
            else -> null
        }
    val interaction =
        when {
            end is RowEnd.Switch ->
                Modifier.toggleable(
                    end.on,
                    enabled = end.enabled,
                    role = Role.Switch,
                    onValueChange = end.onChange,
                )
            selected != null && onClick != null ->
                Modifier.selectable(selected, role = Role.RadioButton, onClick = onClick)
            onClick != null -> Modifier.clickable(onClick = onClick)
            else -> Modifier
        }
    Row(
        modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.surfaceTile)
            .then(settingTarget(target))
            .then(interaction)
            .heightIn(min = 56.dp)
            .padding(horizontal = look.spaceLg, vertical = look.spaceMd),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(look.spaceLg),
    ) {
        leading?.invoke()
        if (icon != null)
            Box(
                Modifier.size(36.dp).clip(CircleShape).background(colors.well),
                contentAlignment = Alignment.Center,
            ) {
                Icon(icon, null, Modifier.size(20.dp), tint = colors.textSecondary)
            }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(look.spaceXs)) {
            Text(
                title,
                style = look.type.bodyMedium,
                color = if (danger) colors.danger else titleColor ?: colors.textPrimary,
            )
            if (summary != null)
                Text(
                    summary,
                    style = look.type.small,
                    color = colors.textMuted,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            if (valueUnder && value != null)
                Text(value, style = look.type.small, color = colors.textSecondary)
        }
        trailing?.invoke(this)
        when (end) {
            is RowEnd.Opens -> {
                end.value
                    ?.takeUnless { valueUnder }
                    ?.let {
                        Text(
                            it,
                            Modifier.widthIn(max = VALUE_WIDTH),
                            style = look.type.small,
                            color = colors.textSecondary,
                            textAlign = androidx.compose.ui.text.style.TextAlign.End,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                Icon(
                    Icons.AutoMirrored.Outlined.KeyboardArrowRight,
                    null,
                    tint = colors.textMuted,
                )
            }
            is RowEnd.Choice -> {
                // The value shares the row with the title instead of squeezing it.
                if (!valueUnder)
                    Text(
                        end.value,
                        Modifier.widthIn(max = VALUE_WIDTH),
                        style = look.type.small,
                        color = colors.textSecondary,
                        textAlign = androidx.compose.ui.text.style.TextAlign.End,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                Icon(Icons.Outlined.ExpandMore, null, Modifier.size(18.dp), tint = colors.textMuted)
            }
            is RowEnd.Switch -> PapoSwitch(end.on)
            RowEnd.Edit ->
                Icon(Icons.Outlined.Edit, null, Modifier.size(18.dp), tint = colors.textMuted)
            RowEnd.Nothing -> {}
        }
    }
}

/** The switch (§3): 48 × 28, flips at once, on is the accent. It draws only; its row toggles. */
@Composable
internal fun PapoSwitch(on: Boolean, modifier: Modifier = Modifier) {
    val colors = PapoTheme.colors
    val motion = PapoTheme.motion
    val track by
        animateColorAsState(
            if (on) colors.accent else colors.lineStrong,
            motion.fade(),
            label = "track",
        )
    val knob by
        animateColorAsState(
            if (on) colors.accentOn else colors.textPrimary,
            motion.fade(),
            label = "knob",
        )
    val travel by animateDpAsState(if (on) 20.dp else 0.dp, motion.slide(), label = "switch")
    Box(
        modifier
            .size(width = 48.dp, height = 28.dp)
            .clip(PapoTheme.look.pillShape)
            .background(track)
            .semantics { stateDescription = if (on) ui(R.string.on) else ui(R.string.off) }
            .padding(3.dp)
    ) {
        Box(
            Modifier.offset(x = travel)
                .size(22.dp)
                .clip(PapoTheme.look.insidePill(3.dp))
                .background(knob)
        )
    }
}

/** A chosen row's mark at its end (the language list's): a check in the link colour. */
@Composable
internal fun ChosenCheck(chosen: Boolean) {
    if (!chosen) return
    Icon(
        Icons.Outlined.Check,
        null,
        Modifier.size(20.dp),
        tint = PapoTheme.colors.link,
    )
}
