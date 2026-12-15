package io.github.chriexpe.papo.compose.ui.icons.filled

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.materialIcon
import androidx.compose.material.icons.materialPath
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.vector.ImageVector

private var _pause: ImageVector? = null

internal val Icons.Filled.Pause: ImageVector
    get() =
        _pause
            ?: materialIcon(name = "Filled.Pause") {
                    materialPath {
                        moveTo(6.0f, 19.0f)
                        horizontalLineToRelative(4.0f)
                        lineTo(10.0f, 5.0f)
                        lineTo(6.0f, 5.0f)
                        verticalLineToRelative(14.0f)
                        close()
                        moveTo(14.0f, 5.0f)
                        verticalLineToRelative(14.0f)
                        horizontalLineToRelative(4.0f)
                        lineTo(18.0f, 5.0f)
                        horizontalLineToRelative(-4.0f)
                        close()
                    }
                }
                .also { _pause = it }

private var _pushPin: ImageVector? = null

internal val Icons.Filled.PushPin: ImageVector
    get() =
        _pushPin
            ?: materialIcon(name = "Filled.PushPin") {
                    materialPath(pathFillType = PathFillType.EvenOdd) {
                        moveTo(16.0f, 9.0f)
                        verticalLineTo(4.0f)
                        lineToRelative(1.0f, 0.0f)
                        curveToRelative(0.55f, 0.0f, 1.0f, -0.45f, 1.0f, -1.0f)
                        verticalLineToRelative(0.0f)
                        curveToRelative(0.0f, -0.55f, -0.45f, -1.0f, -1.0f, -1.0f)
                        horizontalLineTo(7.0f)
                        curveTo(6.45f, 2.0f, 6.0f, 2.45f, 6.0f, 3.0f)
                        verticalLineToRelative(0.0f)
                        curveToRelative(0.0f, 0.55f, 0.45f, 1.0f, 1.0f, 1.0f)
                        lineToRelative(1.0f, 0.0f)
                        verticalLineToRelative(5.0f)
                        curveToRelative(0.0f, 1.66f, -1.34f, 3.0f, -3.0f, 3.0f)
                        horizontalLineToRelative(0.0f)
                        verticalLineToRelative(2.0f)
                        horizontalLineToRelative(5.97f)
                        verticalLineToRelative(7.0f)
                        lineToRelative(1.0f, 1.0f)
                        lineToRelative(1.0f, -1.0f)
                        verticalLineToRelative(-7.0f)
                        horizontalLineTo(19.0f)
                        verticalLineToRelative(-2.0f)
                        horizontalLineToRelative(0.0f)
                        curveTo(17.34f, 12.0f, 16.0f, 10.66f, 16.0f, 9.0f)
                        close()
                    }
                }
                .also { _pushPin = it }
