package io.github.chriexpe.papo.compose

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ContentCut
import androidx.compose.material.icons.outlined.Speed
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import com.papo.sdk.generated.FfiAnonymize
import com.papo.sdk.generated.FfiCutLine
import com.papo.sdk.generated.FfiExportRefusal
import com.papo.sdk.generated.FfiSizeChoice
import com.papo.sdk.generated.FfiTrimRange
import com.papo.sdk.generated.FfiVideoChoices
import com.papo.sdk.generated.FfiVideoOutcome
import com.papo.sdk.generated.formatTrimTime

/*
 * A video's choices under its trim (`docs` §14.10, the video editor; Christian chose them on the
 * same screen, 2026-12-12): how the cut lands and "Cut exactly here" when it can't start where
 * asked, Size (Original, the two compactions, Fit to size and its ceiling), Fit's lower frame
 * rate, and what the SDK's plan says of them now, with the switch that agrees to a lower
 * resolution. Every decision is the SDK's (`FfiVideoChoices`); this only words and draws it.
 */

/** What the SDK says of the choices for one trim, read once per change, never per frame. */
private class VideoReadout(choices: FfiVideoChoices, trim: FfiTrimRange?, anonymize: FfiAnonymize) {
    val size = choices.size()
    val fitting = size is FfiSizeChoice.FitTo
    val cutLine = trim?.let { runCatching { choices.cutLine(it, anonymize) }.getOrNull() }
    val offersExact =
        trim != null && runCatching { choices.offersExact(trim, anonymize) }.getOrDefault(false)
    val cutsExactly = choices.cutsExactly()
    val offersSize = choices.offersSize()
    val offersFit = choices.offersFit()
    val fitChoices = choices.fitChoices()
    val roomBytes = choices.roomBytes()
    val lowersFrameRate = choices.lowerFrameRate() != null
    val frameRateLowered = choices.frameRateLowered()
    val outcome = runCatching { choices.outcome(trim, anonymize) }.getOrNull()
}

/**
 * The rows for [choices] with [trim] (none for the whole) and [anonymize]; [onChange] runs after
 * each choice made here, and [chosen] counts them, so the rows are read again only when the trim or
 * a choice changed (not as the playhead moves).
 */
@Composable
internal fun VideoOptions(
    choices: FfiVideoChoices,
    trim: FfiTrimRange?,
    anonymize: FfiAnonymize,
    chosen: Int,
    onChange: () -> Unit,
) {
    val now = remember(choices, trim, anonymize, chosen) { VideoReadout(choices, trim, anonymize) }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        now.cutLine?.let { CutLineText(it) }
        if (!now.fitting && now.offersExact)
            SwitchRow(
                Icons.Outlined.ContentCut,
                ui(R.string.video_cut_exact_switch),
                ui(R.string.video_cut_exact_sub),
                now.cutsExactly,
                "video-cut-exactly",
            ) {
                choices.setCutExactly(it)
                onChange()
            }
        if (now.offersSize) {
            SizeChoices(choices, now, onChange)
            if (now.fitting && now.lowersFrameRate)
                SwitchRow(
                    Icons.Outlined.Speed,
                    ui(R.string.video_fit_frame_rate),
                    ui(R.string.video_fit_frame_rate_sub),
                    now.frameRateLowered,
                    "video-lower-frame-rate",
                ) {
                    choices.setFrameRateLowered(it)
                    onChange()
                }
        }
        now.outcome?.let { Outcome(it, choices, onChange) }
    }
}

/** "Lossless cut · 0:01.6 – 0:05.5" (and why it starts early), or how an exact cut is made. */
@Composable
private fun CutLineText(line: FfiCutLine) {
    val words =
        when (line) {
            is FfiCutLine.Lossless -> {
                val cut =
                    ui(
                        R.string.video_cut_lossless,
                        formatTrimTime(line.sent.startUs),
                        formatTrimTime(line.sent.endUs),
                    )
                if (line.early) "$cut · ${ui(R.string.video_cut_lossless_why)}" else cut
            }
            FfiCutLine.ExactWithSize -> ui(R.string.video_cut_exact_with_size)
            else -> ui(R.string.video_cut_exact)
        }
    Text(
        words,
        Modifier.testTag("video-cut-line"),
        fontFamily = FontFamily.Monospace,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

/** Size's four choices, and Fit's ceilings once it is chosen. */
@Composable
private fun SizeChoices(choices: FfiVideoChoices, now: VideoReadout, onChange: () -> Unit) {
    val size = now.size
    fun choose(next: FfiSizeChoice) {
        runCatching { choices.chooseSize(next) }
        onChange()
    }
    Text(ui(R.string.video_size), style = MaterialTheme.typography.titleSmall)
    @OptIn(ExperimentalLayoutApi::class)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        SizeChip(
            R.string.video_size_original,
            size is FfiSizeChoice.Original,
            "video-size-original",
        ) {
            choose(FfiSizeChoice.Original)
        }
        SizeChip(
            R.string.video_size_automatic,
            size is FfiSizeChoice.Automatic,
            "video-size-automatic",
        ) {
            // Picked by hand it is tried whatever the video's bitrate (desktop's Size menu).
            choose(FfiSizeChoice.Automatic(onlyIfLarge = false, maxBytes = now.roomBytes))
        }
        SizeChip(R.string.video_size_smaller, size is FfiSizeChoice.Smaller, "video-size-smaller") {
            choose(FfiSizeChoice.Smaller(maxBytes = now.roomBytes))
        }
        if (now.offersFit)
            SizeChip(R.string.video_size_fit, size is FfiSizeChoice.FitTo, "video-size-fit") {
                // Fit at the largest ceiling the message has room for; chosen again, it stays.
                if (size !is FfiSizeChoice.FitTo) choose(FfiSizeChoice.FitTo(now.fitChoices.last()))
            }
    }
    if (size is FfiSizeChoice.FitTo) {
        @OptIn(ExperimentalLayoutApi::class)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            now.fitChoices.forEach { bytes ->
                FilterChip(
                    selected = size.maxBytes == bytes,
                    onClick = { choose(FfiSizeChoice.FitTo(maxBytes = bytes)) },
                    label = { Text(ui(R.string.video_fit_up_to, attachmentSize(bytes.toLong()))) },
                    modifier = Modifier.testTag("video-fit-${bytes.toLong() shr 20}"),
                )
            }
        }
    }
}

@Composable
private fun SizeChip(label: Int, selected: Boolean, tag: String, onClick: () -> Unit) {
    FilterChip(
        selected = selected,
        onClick = onClick,
        label = { Text(ui(label)) },
        modifier = Modifier.testTag(tag),
    )
}

/** What the plan says now, in words, with the lower-resolution switch where it applies. */
@Composable
private fun Outcome(outcome: FfiVideoOutcome, choices: FfiVideoChoices, onChange: () -> Unit) {
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    val danger = MaterialTheme.colorScheme.error
    fun size(bytes: ULong) = attachmentSize(bytes.toLong())
    val (words, colour) =
        when (outcome) {
            is FfiVideoOutcome.Over ->
                ui(
                    R.string.video_estimate_over,
                    size(outcome.expectedBytes),
                    size(outcome.roomBytes),
                ) to danger
            is FfiVideoOutcome.Smaller ->
                (outcome.frameRateMillihertz?.let {
                    ui(
                        R.string.video_estimate_smaller_rate,
                        frameRateWords(it),
                        size(outcome.roomBytes),
                    )
                } ?: ui(R.string.video_estimate_smaller, size(outcome.roomBytes))) to muted
            is FfiVideoOutcome.CompactToFit ->
                ui(R.string.video_estimate_automatic_fit, size(outcome.roomBytes)) to muted
            is FfiVideoOutcome.Compact ->
                ui(R.string.video_estimate_automatic, size(outcome.bytes)) to muted
            FfiVideoOutcome.AlreadyEfficient -> ui(R.string.video_automatic_efficient) to muted
            FfiVideoOutcome.CannotCompact -> ui(R.string.video_automatic_kept) to muted
            is FfiVideoOutcome.Estimate ->
                ui(
                    R.string.video_estimate,
                    size(outcome.expectedBytes),
                    size(outcome.originalBytes),
                ) to muted
            is FfiVideoOutcome.AsItIs ->
                ui(R.string.video_estimate_original, size(outcome.originalBytes)) to muted
            is FfiVideoOutcome.NeedsLowerResolution ->
                ui(
                    R.string.video_fit_tradeoff,
                    size(outcome.maxBytes),
                    outcome.fromShortSide.toInt(),
                ) to MaterialTheme.colorScheme.onSurface
            is FfiVideoOutcome.Refused -> refusalWords(outcome.reason) to danger
            // A newer SDK's outcome: Save follows the plan; nothing is said of it here.
            else -> return
        }
    Text(
        words,
        Modifier.testTag("video-estimate"),
        style = MaterialTheme.typography.bodySmall,
        color = colour,
    )
    val lower =
        when (outcome) {
            is FfiVideoOutcome.NeedsLowerResolution -> outcome.shortSide to false
            is FfiVideoOutcome.Estimate -> outcome.loweredTo?.let { it to true }
            else -> null
        }
    lower?.let { (side, on) ->
        SwitchRow(null, ui(R.string.video_fit_lower, side.toInt()), null, on, "video-lower") {
            choices.setAllowHeight(if (it) side else null)
            onChange()
        }
    }
}

private fun refusalWords(refusal: FfiExportRefusal): String =
    when (refusal) {
        is FfiExportRefusal.HighBitDepth -> ui(R.string.video_cant_reencode_depth)
        is FfiExportRefusal.Chroma -> ui(R.string.video_cant_reencode_chroma)
        is FfiExportRefusal.ExtraStreams -> ui(R.string.video_cant_reencode_tracks)
        is FfiExportRefusal.CannotCopy -> ui(R.string.video_cant_copy)
        else -> ui(R.string.video_fit_impossible)
    }

/** A frame rate (the SDK's millihertz) as people read it: "30", "29.97", "25". */
private fun frameRateWords(millihertz: ULong): String =
    if (millihertz % 1000uL == 0uL) (millihertz / 1000uL).toString()
    else "%d.%02d".format((millihertz / 1000uL).toLong(), (millihertz % 1000uL / 10uL).toLong())

/** A row with a switch: its title, a line under it, the whole row toggling. */
@Composable
private fun SwitchRow(
    icon: ImageVector?,
    title: String,
    sub: String?,
    on: Boolean,
    tag: String,
    onToggle: (Boolean) -> Unit,
) {
    Row(
        Modifier.fillMaxWidth()
            .heightIn(min = 48.dp)
            .toggleable(on, role = Role.Switch, onValueChange = onToggle)
            .testTag(tag),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        icon?.let {
            Icon(it, null, Modifier.size(20.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge)
            sub?.let {
                Text(
                    it,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Switch(on, onCheckedChange = null)
    }
}
