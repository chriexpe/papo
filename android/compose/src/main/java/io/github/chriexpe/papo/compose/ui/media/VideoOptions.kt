package io.github.chriexpe.papo.compose.ui.media

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import com.papo.sdk.generated.FfiAnonymize
import com.papo.sdk.generated.FfiCutLine
import com.papo.sdk.generated.FfiExportRefusal
import com.papo.sdk.generated.FfiSizeChoice
import com.papo.sdk.generated.FfiTrimRange
import com.papo.sdk.generated.FfiVideoChoices
import com.papo.sdk.generated.FfiVideoOutcome
import com.papo.sdk.generated.formatTrimTime
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.common.ChosenCheck
import io.github.chriexpe.papo.compose.ui.common.RowEnd
import io.github.chriexpe.papo.compose.ui.common.RowGroup
import io.github.chriexpe.papo.compose.ui.common.SegmentedControl
import io.github.chriexpe.papo.compose.ui.common.SettingRow
import io.github.chriexpe.papo.compose.ui.composer.attachmentSize
import io.github.chriexpe.papo.compose.ui.conversation.label
import io.github.chriexpe.papo.compose.ui.icons.ContentCut
import io.github.chriexpe.papo.compose.ui.icons.Speed
import io.github.chriexpe.papo.compose.ui.settings.SettingsNote
import io.github.chriexpe.papo.compose.ui.settings.label
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme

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
    val look = PapoTheme.look
    val now = remember(choices, trim, anonymize, chosen) { VideoReadout(choices, trim, anonymize) }
    Column(verticalArrangement = Arrangement.spacedBy(look.spaceMd)) {
        now.cutLine?.let { CutLineText(it) }
        if (!now.fitting && now.offersExact)
            RowGroup {
                row {
                    SettingRow(
                        ui(R.string.video_cut_exact_switch),
                        Modifier.testTag("video-cut-exactly"),
                        summary = ui(R.string.video_cut_exact_sub),
                        icon = Icons.Outlined.ContentCut,
                        end =
                            RowEnd.Switch(now.cutsExactly) {
                                choices.setCutExactly(it)
                                onChange()
                            },
                    )
                }
            }
        if (now.offersSize) SizeChoices(choices, now, onChange)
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
    SettingsNote(words, Modifier.testTag("video-cut-line"), mono = true)
}

/**
 * Size's choices as one group of rows, each saying what it does (`docs/design.md` §14.10), Fit's
 * ceilings under it once chosen, and Lower the frame rate where Fit can.
 */
@Composable
private fun SizeChoices(choices: FfiVideoChoices, now: VideoReadout, onChange: () -> Unit) {
    val size = now.size
    fun choose(next: FfiSizeChoice) {
        runCatching { choices.chooseSize(next) }
        onChange()
    }
    RowGroup(label = ui(R.string.video_size)) {
        row {
            SettingRow(
                ui(R.string.video_size_original),
                Modifier.testTag("video-size-original"),
                selected = size is FfiSizeChoice.Original,
                onClick = { choose(FfiSizeChoice.Original) },
            ) {
                ChosenCheck(size is FfiSizeChoice.Original)
            }
        }
        row {
            SettingRow(
                ui(R.string.video_size_automatic),
                Modifier.testTag("video-size-automatic"),
                summary = ui(R.string.compact_videos_keep_quality_summary),
                selected = size is FfiSizeChoice.Automatic,
                // Picked by hand it is tried whatever the video's bitrate (desktop's Size menu).
                onClick = {
                    choose(FfiSizeChoice.Automatic(onlyIfLarge = false, maxBytes = now.roomBytes))
                },
            ) {
                ChosenCheck(size is FfiSizeChoice.Automatic)
            }
        }
        row {
            SettingRow(
                ui(R.string.video_size_smaller),
                Modifier.testTag("video-size-smaller"),
                summary = ui(R.string.compact_videos_smaller_file_summary),
                selected = size is FfiSizeChoice.Smaller,
                onClick = { choose(FfiSizeChoice.Smaller(maxBytes = now.roomBytes)) },
            ) {
                ChosenCheck(size is FfiSizeChoice.Smaller)
            }
        }
        if (now.offersFit)
            row {
                SettingRow(
                    ui(R.string.video_size_fit),
                    Modifier.testTag("video-size-fit"),
                    selected = size is FfiSizeChoice.FitTo,
                    // Fit at the largest ceiling the message has room for; chosen again, it stays.
                    onClick = {
                        if (size !is FfiSizeChoice.FitTo)
                            choose(FfiSizeChoice.FitTo(now.fitChoices.last()))
                    },
                ) {
                    ChosenCheck(size is FfiSizeChoice.FitTo)
                }
            }
        if (size is FfiSizeChoice.FitTo && now.lowersFrameRate)
            row {
                SettingRow(
                    ui(R.string.video_fit_frame_rate),
                    Modifier.testTag("video-lower-frame-rate"),
                    summary = ui(R.string.video_fit_frame_rate_sub),
                    icon = Icons.Outlined.Speed,
                    end =
                        RowEnd.Switch(now.frameRateLowered) {
                            choices.setFrameRateLowered(it)
                            onChange()
                        },
                )
            }
    }
    if (size is FfiSizeChoice.FitTo)
        SegmentedControl(
            now.fitChoices,
            size.maxBytes,
            label = { ui(R.string.video_fit_up_to, attachmentSize(it.toLong())) },
            onSelect = { choose(FfiSizeChoice.FitTo(maxBytes = it)) },
            modifier = Modifier.testTag("video-fit"),
        )
}

/** What the plan says now, in words, with the lower-resolution switch where it applies. */
@Composable
private fun Outcome(outcome: FfiVideoOutcome, choices: FfiVideoChoices, onChange: () -> Unit) {
    val colors = PapoTheme.colors
    val muted = colors.textMuted
    val danger = colors.danger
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
                ) to colors.textPrimary
            is FfiVideoOutcome.Refused -> refusalWords(outcome.reason) to danger
            // A newer SDK's outcome: Save follows the plan; nothing is said of it here.
            else -> return
        }
    SettingsNote(words, Modifier.testTag("video-estimate"), color = colour)
    val lower =
        when (outcome) {
            is FfiVideoOutcome.NeedsLowerResolution -> outcome.shortSide to false
            is FfiVideoOutcome.Estimate -> outcome.loweredTo?.let { it to true }
            else -> null
        }
    lower?.let { (side, on) ->
        RowGroup {
            row {
                SettingRow(
                    ui(R.string.video_fit_lower, side.toInt()),
                    Modifier.testTag("video-lower"),
                    end =
                        RowEnd.Switch(on) {
                            choices.setAllowHeight(if (it) side else null)
                            onChange()
                        },
                )
            }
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
