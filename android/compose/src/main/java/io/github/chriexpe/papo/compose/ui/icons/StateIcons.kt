// The four state icons of an issue's or pull request's pill on a link card (papo-link-cards-design
// §4.4), drawn from the desktop's `state-open`, `state-merged`, `state-closed` and `state-draft`
// line icons: a 24 grid, stroke 1.75, round caps and joins, tinted by the caller.

package io.github.chriexpe.papo.compose.ui.icons

import androidx.compose.material.icons.Icons
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathBuilder
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

/** A line icon on the 24 grid, in the desktop's stroke. */
private fun lineIcon(name: String, paths: List<PathBuilder.() -> Unit>): ImageVector =
    ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
        .apply {
            paths.forEach { draw ->
                path(
                    stroke = SolidColor(Color.Black),
                    strokeLineWidth = 1.75f,
                    strokeLineCap = StrokeCap.Round,
                    strokeLineJoin = StrokeJoin.Round,
                    pathBuilder = draw,
                )
            }
        }
        .build()

/** A circle of [radius] around ([x], [y]), as two arcs. */
private fun PathBuilder.circle(x: Float, y: Float, radius: Float) {
    moveTo(x - radius, y)
    arcToRelative(radius, radius, 0f, true, true, radius * 2, 0f)
    arcToRelative(radius, radius, 0f, true, true, -radius * 2, 0f)
    close()
}

/** Open: a ring with a dot. */
internal val Icons.Outlined.StateOpen: ImageVector by lazy {
    lineIcon("Outlined.StateOpen", listOf({ circle(12f, 12f, 8.5f) }, { circle(12f, 12f, 1.5f) }))
}

/** Merged: two branches joining. */
internal val Icons.Outlined.StateMerged: ImageVector by lazy {
    lineIcon(
        "Outlined.StateMerged",
        listOf(
            { circle(6f, 6f, 2.5f) },
            { circle(6f, 18f, 2.5f) },
            { circle(18f, 18f, 2.5f) },
            {
                moveTo(6f, 8.5f)
                verticalLineToRelative(7f)
                moveTo(8.5f, 6f)
                horizontalLineTo(12f)
                arcToRelative(6f, 6f, 0f, false, true, 6f, 6f)
                verticalLineToRelative(3.5f)
            },
        ),
    )
}

/** Closed: a ring with a cross. */
internal val Icons.Outlined.StateClosed: ImageVector by lazy {
    lineIcon(
        "Outlined.StateClosed",
        listOf(
            { circle(12f, 12f, 8.5f) },
            {
                moveTo(9.5f, 9.5f)
                lineToRelative(5f, 5f)
                moveTo(14.5f, 9.5f)
                lineToRelative(-5f, 5f)
            },
        ),
    )
}

/** Draft: a branch whose join is still dotted. */
internal val Icons.Outlined.StateDraft: ImageVector by lazy {
    lineIcon(
        "Outlined.StateDraft",
        listOf(
            { circle(6f, 6f, 2.5f) },
            { circle(6f, 18f, 2.5f) },
            { circle(18f, 18f, 2.5f) },
            {
                moveTo(6f, 8.5f)
                verticalLineToRelative(7f)
                moveTo(18f, 8f)
                verticalLineToRelative(0.01f)
                moveTo(18f, 12f)
                verticalLineToRelative(0.01f)
            },
        ),
    )
}
