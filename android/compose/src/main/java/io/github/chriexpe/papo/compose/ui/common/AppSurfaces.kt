@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose.ui.common

import android.os.Build
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.HazeStyle
import dev.chrisbanes.haze.HazeTint
import dev.chrisbanes.haze.hazeEffect
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.name
import io.github.chriexpe.papo.compose.ui.icons.ChatBubbleOutline
import io.github.chriexpe.papo.compose.ui.icons.CloudOff
import io.github.chriexpe.papo.compose.ui.icons.ErrorOutline
import io.github.chriexpe.papo.compose.ui.theme.DarkLiquidGlassParams
import io.github.chriexpe.papo.compose.ui.theme.LightLiquidGlassParams
import io.github.chriexpe.papo.compose.ui.theme.PapoTheme
import io.github.chriexpe.papo.compose.ui.theme.liquidGlass
import io.github.chriexpe.papo.compose.ui.theme.pillElevationShadow
import io.github.chriexpe.papo.compose.ui.theme.scale
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

/**
 * Glass, 0–1 (Appearance's Glass panels slider): 0 is solid; above it, the more, the clearer the
 * glass.
 */
internal val LocalGlass = compositionLocalOf { 0.5f }

/** The frost's tint at Glass 0+ and how much clearer it gets at 100 %: 50 % keeps 0.78. */
private const val FROST_TINT = 0.98f
private const val FROST_CLEARING = 0.40f
internal val LocalHaze = compositionLocalOf<HazeState> { error(ui(R.string.missing_content_layer)) }

/** One content capture, sampled only behind floating controls. */
@Composable
internal fun GlassPill(
    modifier: Modifier = Modifier,
    radius: Int = 32,
    shape: androidx.compose.ui.graphics.Shape = RoundedCornerShape(radius.dp),
    content: @Composable () -> Unit,
) {
    val colors = PapoTheme.colors
    val color = colors.surfacePill
    val background = colors.surfaceContent
    val level = LocalGlass.current.coerceIn(0f, 1f)
    val haze = LocalHaze.current
    val oled = colors.dark && background == Color.Black
    Box(
        modifier.pillElevationShadow(shape, dark = colors.dark, oled = oled),
        propagateMinConstraints = true,
    ) {
        // Isolate the glass backdrop from foreground draw invalidations (such as scrolling grids or
        // animated emoji tiles inside the picker) so foreground redraws never re-record and
        // re-shade the backdrop layer.
        Spacer(
            Modifier.matchParentSize()
                .clip(shape)
                .then(
                    when {
                        level <= 0f -> Modifier.background(color)
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU ->
                            Modifier.liquidGlass(
                                hazeState = haze,
                                shape = shape,
                                level = level,
                                surfaceColor = color,
                                backgroundColor = background,
                                params =
                                    if (colors.dark) DarkLiquidGlassParams
                                    else LightLiquidGlassParams,
                            )
                        else ->
                            Modifier.hazeEffect(
                                haze,
                                style =
                                    HazeStyle(
                                        backgroundColor = background,
                                        tint =
                                            HazeTint(
                                                color.copy(
                                                    alpha = FROST_TINT - FROST_CLEARING * level
                                                )
                                            ),
                                        blurRadius = 24.dp,
                                        noiseFactor = 0.035f,
                                        fallbackTint = HazeTint(color),
                                    ),
                            )
                    }
                )
        )
        Box(
            Modifier.graphicsLayer {
                this.shape = shape
                clip = true
            }
        ) {
            content()
        }
        Spacer(Modifier.matchParentSize().border(BorderStroke(1.dp, colors.linePill), shape))
    }
}

/** An empty list's quiet note: the line icon, what is missing, and one line on why or what next. */
@Composable
internal fun EmptyState(title: String, detail: String) {
    val colors = PapoTheme.colors
    val look = PapoTheme.look
    Column(
        Modifier.fillMaxWidth().padding(horizontal = look.spaceXl, vertical = 40.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(look.spaceSm),
    ) {
        Icon(
            Icons.Outlined.ChatBubbleOutline,
            null,
            Modifier.padding(bottom = look.spaceXs).size(28.dp),
            tint = colors.textMuted,
        )
        Text(
            title,
            style = look.type.title,
            color = colors.textPrimary,
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
        )
        Text(
            detail,
            style = look.type.small,
            color = colors.textSecondary,
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
        )
    }
}

/**
 * An avatar's shape: a rounded square (papo-compose-design §3), `radius.avatar` (11 at a 34 avatar)
 * scaled with the avatar's side and the Roundness setting, so it is the same share of any size.
 */
@Composable
internal fun avatarShape(): androidx.compose.ui.graphics.Shape =
    RoundedCornerShape(
        percent = (AVATAR_RADIUS_SHARE * PapoTheme.look.scale.roundness).toInt().coerceIn(0, 50)
    )

/** `radius.avatar` over the avatar's side, in percent: 11 / 34. */
private const val AVATAR_RADIUS_SHARE = 100f * 11f / 34f

/** The largest initials a tile takes, as a share of its side. */
private const val INITIALS_SHARE = 0.42f

/** A person's or server's initials on a tile; the tile's colour comes from the name. */
@Composable
internal fun Avatar(
    name: String,
    modifier: Modifier = Modifier,
    shape: androidx.compose.ui.graphics.Shape = avatarShape(),
) {
    val initials =
        name
            .split(' ')
            .filter { it.isNotBlank() }
            .take(2)
            .map { it.first() }
            .joinToString("")
            .uppercase()
    val fill = initialsFill(INITIAL_HUES[(name.hashCode() and Int.MAX_VALUE) % INITIAL_HUES.size])
    androidx.compose.foundation.layout.BoxWithConstraints(
        modifier.size(40.dp).clip(shape).background(fill),
        contentAlignment = Alignment.Center,
    ) {
        val style = PapoTheme.look.type.bodyStrong
        // A small tile (a call's 20 to 26 avatars) keeps its initials inside it.
        val fitting =
            with(androidx.compose.ui.platform.LocalDensity.current) {
                (maxWidth * INITIALS_SHARE).toSp()
            }
        Text(
            initials,
            color = androidx.compose.ui.graphics.Color.White,
            style =
                if (fitting < style.fontSize)
                    style.copy(fontSize = fitting, lineHeight = fitting * 1.2f)
                else style,
            maxLines = 1,
        )
    }
}

/**
 * The tile behind initials at [hue], held where white initials keep 4.5:1 (the role-name rule run
 * toward white), so no colour is written by hand. Computed once per hue.
 */
private fun initialsFill(hue: Float) =
    INITIAL_FILLS.getOrPut(hue) {
        io.github.chriexpe.papo.compose.design
            .reachFloor(start = 0.55f, chroma = 0.09f, hueDegrees = hue, step = -0.002f) {
                io.github.chriexpe.papo.compose.design.contrast(
                    io.github.chriexpe.papo.compose.design.LinearColour.WHITE,
                    it,
                ) >= 4.5f
            }
            .toCompose()
    }

/** The initials tiles' fills by hue; the main thread composes, so a plain map does. */
private val INITIAL_FILLS = HashMap<Float, androidx.compose.ui.graphics.Color>()

/** The hues initials tiles take, spread around the wheel. */
private val INITIAL_HUES = floatArrayOf(250f, 45f, 290f, 160f, 20f, 200f)

@Composable
internal fun ConnectionBanner(connection: String, onRetry: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            Icons.Outlined.CloudOff,
            null,
            Modifier.size(16.dp),
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Text(
            if (connection == "connecting") ui(R.string.reconnecting)
            else ui(R.string.offline_saved_messages_are_available),
            style = MaterialTheme.typography.labelMedium,
            modifier = Modifier.weight(1f).padding(horizontal = 8.dp),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        TextButton(onClick = onRetry) { Text(ui(R.string.retry)) }
    }
}

/** All app-wide failures share one material, spacing, icon and dismissal. */
@Composable
internal fun FeedbackPill(message: String, onDismiss: () -> Unit, modifier: Modifier = Modifier) {
    GlassPill(modifier.fillMaxWidth().widthIn(max = 520.dp), radius = 24) {
        Row(
            Modifier.padding(start = 16.dp, top = 8.dp, bottom = 8.dp, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Icon(
                Icons.Outlined.ErrorOutline,
                null,
                Modifier.size(22.dp),
                tint = MaterialTheme.colorScheme.error,
            )
            Text(
                message,
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.weight(1f),
                color = MaterialTheme.colorScheme.onSurface,
            )
            IconButton(onClick = onDismiss) {
                Icon(Icons.Outlined.Close, ui(R.string.dismiss_notification), Modifier.size(20.dp))
            }
        }
    }
}
