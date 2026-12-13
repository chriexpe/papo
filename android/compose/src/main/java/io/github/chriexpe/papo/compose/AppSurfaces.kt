@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package io.github.chriexpe.papo.compose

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
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.dp
import dev.chrisbanes.haze.HazeInput
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.glass.GlassStyle
import dev.chrisbanes.haze.glass.hazeGlass
import kotlin.math.sqrt
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

/** Glass, 0–1 (Shape and type's slider): 0 is solid; above it, the clearer the glass. */
internal val LocalGlass = compositionLocalOf { 0.5f }

internal val LocalHaze = compositionLocalOf<HazeState> { error(ui(R.string.missing_content_layer)) }

/** The veil of the surface's colour at full glass: never thinner, so text keeps a surface. */
private const val VEIL_LEAST = 0.35f

/** How far the colours split at the rim at full glass (the desktop's lens). */
private const val DISPERSION = 0.08f

/**
 * A floating surface: liquid glass over what [LocalHaze]'s sources draw behind it (`docs/design.md`
 * §5, Glass; papo-compose-design §8.3), from Haze's glass. Android 13 and later get refraction at
 * the rim and the colour split; Android 12 the frost and tone (Haze's own fallback). At Glass 0 it
 * is the solid surface. Every term follows the desktop: the veil of the surface's colour thins
 * along the square root of the setting to a 35 % floor, the colours split further at the rim as it
 * rises, and the glass draws no light of its own (Christian, 2026-11-23).
 */
@Composable
internal fun GlassPill(
    modifier: Modifier = Modifier,
    radius: Int = 32,
    shape: Shape = RoundedCornerShape(radius.dp),
    content: @Composable () -> Unit,
) {
    val color = MaterialTheme.colorScheme.surface
    val level = LocalGlass.current.coerceIn(0f, 1f)
    val haze = LocalHaze.current
    val glass =
        remember(color, level, shape) {
            val veil = 1f - (1f - VEIL_LEAST) * sqrt(level)
            GlassStyle.regular.then {
                (shape as? RoundedCornerShape)?.let(::shape)
                tint(color.copy(alpha = veil))
                fallbackColor(color)
                chromaticAberrationStrength(DISPERSION * level)
                specularIntensity(0f)
            }
        }
    Box(
        modifier
            .clip(shape)
            .then(
                if (level <= 0f) Modifier.background(color)
                else Modifier.hazeGlass(HazeInput.Backdrop(haze), glass)
            )
            .border(
                BorderStroke(0.7.dp, MaterialTheme.colorScheme.onSurface.copy(alpha = 0.12f)),
                shape,
            )
    ) {
        content()
    }
}

@Composable
internal fun EmptyState(title: String, detail: String) {
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 48.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(
            Icons.Outlined.ChatBubbleOutline,
            null,
            Modifier.size(36.dp),
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Text(title, style = MaterialTheme.typography.titleLarge)
        Text(
            detail,
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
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
    Box(
        modifier.size(40.dp).clip(shape).background(fill),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            initials,
            color = androidx.compose.ui.graphics.Color.White,
            style = PapoTheme.look.type.bodyStrong,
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
