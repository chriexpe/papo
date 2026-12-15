package io.github.chriexpe.papo.compose.ui.icons.automirrored

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.materialIcon
import androidx.compose.material.icons.materialPath
import androidx.compose.ui.graphics.vector.ImageVector

private var _insertDriveFile: ImageVector? = null

internal val Icons.AutoMirrored.Outlined.InsertDriveFile: ImageVector
    get() =
        _insertDriveFile
            ?: materialIcon(name = "AutoMirrored.Outlined.InsertDriveFile", autoMirror = true) {
                    materialPath {
                        moveTo(14.0f, 2.0f)
                        horizontalLineTo(6.0f)
                        curveToRelative(-1.1f, 0.0f, -1.99f, 0.9f, -1.99f, 2.0f)
                        lineTo(4.0f, 20.0f)
                        curveToRelative(0.0f, 1.1f, 0.89f, 2.0f, 1.99f, 2.0f)
                        horizontalLineTo(18.0f)
                        curveToRelative(1.1f, 0.0f, 2.0f, -0.9f, 2.0f, -2.0f)
                        verticalLineTo(8.0f)
                        lineToRelative(-6.0f, -6.0f)
                        close()
                        moveTo(6.0f, 20.0f)
                        verticalLineTo(4.0f)
                        horizontalLineToRelative(7.0f)
                        verticalLineToRelative(5.0f)
                        horizontalLineToRelative(5.0f)
                        verticalLineToRelative(11.0f)
                        horizontalLineTo(6.0f)
                        close()
                    }
                }
                .also { _insertDriveFile = it }

private var _logout: ImageVector? = null

internal val Icons.AutoMirrored.Outlined.Logout: ImageVector
    get() =
        _logout
            ?: materialIcon(name = "AutoMirrored.Outlined.Logout", autoMirror = true) {
                    materialPath {
                        moveTo(17.0f, 8.0f)
                        lineToRelative(-1.41f, 1.41f)
                        lineTo(17.17f, 11.0f)
                        horizontalLineTo(9.0f)
                        verticalLineToRelative(2.0f)
                        horizontalLineToRelative(8.17f)
                        lineToRelative(-1.58f, 1.58f)
                        lineTo(17.0f, 16.0f)
                        lineToRelative(4.0f, -4.0f)
                        lineTo(17.0f, 8.0f)
                        close()
                        moveTo(5.0f, 5.0f)
                        horizontalLineToRelative(7.0f)
                        verticalLineTo(3.0f)
                        horizontalLineTo(5.0f)
                        curveTo(3.9f, 3.0f, 3.0f, 3.9f, 3.0f, 5.0f)
                        verticalLineToRelative(14.0f)
                        curveToRelative(0.0f, 1.1f, 0.9f, 2.0f, 2.0f, 2.0f)
                        horizontalLineToRelative(7.0f)
                        verticalLineToRelative(-2.0f)
                        horizontalLineTo(5.0f)
                        verticalLineTo(5.0f)
                        close()
                    }
                }
                .also { _logout = it }

private var _openInNew: ImageVector? = null

internal val Icons.AutoMirrored.Outlined.OpenInNew: ImageVector
    get() =
        _openInNew
            ?: materialIcon(name = "AutoMirrored.Outlined.OpenInNew", autoMirror = true) {
                    materialPath {
                        moveTo(19.0f, 19.0f)
                        horizontalLineTo(5.0f)
                        verticalLineTo(5.0f)
                        horizontalLineToRelative(7.0f)
                        verticalLineTo(3.0f)
                        horizontalLineTo(5.0f)
                        curveToRelative(-1.11f, 0.0f, -2.0f, 0.9f, -2.0f, 2.0f)
                        verticalLineToRelative(14.0f)
                        curveToRelative(0.0f, 1.1f, 0.89f, 2.0f, 2.0f, 2.0f)
                        horizontalLineToRelative(14.0f)
                        curveToRelative(1.1f, 0.0f, 2.0f, -0.9f, 2.0f, -2.0f)
                        verticalLineToRelative(-7.0f)
                        horizontalLineToRelative(-2.0f)
                        verticalLineToRelative(7.0f)
                        close()
                        moveTo(14.0f, 3.0f)
                        verticalLineToRelative(2.0f)
                        horizontalLineToRelative(3.59f)
                        lineToRelative(-9.83f, 9.83f)
                        lineToRelative(1.41f, 1.41f)
                        lineTo(19.0f, 6.41f)
                        verticalLineTo(10.0f)
                        horizontalLineToRelative(2.0f)
                        verticalLineTo(3.0f)
                        horizontalLineToRelative(-7.0f)
                        close()
                    }
                }
                .also { _openInNew = it }

private var _reply: ImageVector? = null

internal val Icons.AutoMirrored.Outlined.Reply: ImageVector
    get() =
        _reply
            ?: materialIcon(name = "AutoMirrored.Outlined.Reply", autoMirror = true) {
                    materialPath {
                        moveTo(10.0f, 9.0f)
                        verticalLineTo(5.0f)
                        lineToRelative(-7.0f, 7.0f)
                        lineToRelative(7.0f, 7.0f)
                        verticalLineToRelative(-4.1f)
                        curveToRelative(5.0f, 0.0f, 8.5f, 1.6f, 11.0f, 5.1f)
                        curveToRelative(-1.0f, -5.0f, -4.0f, -10.0f, -11.0f, -11.0f)
                        close()
                    }
                }
                .also { _reply = it }
