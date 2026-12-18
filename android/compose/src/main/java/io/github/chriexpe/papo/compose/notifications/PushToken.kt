package io.github.chriexpe.papo.compose.notifications

import android.app.Application
import com.google.android.gms.tasks.Task
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.papo.sdk.SecretBytes
import com.papo.sdk.generated.FfiPushDevice
import java.io.File
import kotlin.coroutines.resume
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * The release APK shares its Firebase identity with 0.9.0. Old servers can otherwise still
 * auto-display banners for accounts outside this SDK profile, even before the first sign-in. Rotate
 * once on upgrade without reading legacy accounts or copying their credentials.
 */
internal class PushToken(private val application: Application) {
    private val cutover = Mutex()

    @Suppress("DEPRECATION")
    suspend fun prepare(): Boolean =
        withContext(Dispatchers.IO) {
            cutover.withLock {
                val marker = File(application.noBackupFilesDir, "data-only-push")
                if (marker.isFile) return@withLock true
                val info = application.packageManager.getPackageInfo(application.packageName, 0)
                if (
                    info.lastUpdateTime > info.firstInstallTime &&
                        !FirebaseMessaging.getInstance().deleteToken().completed().isSuccessful
                ) {
                    return@withLock false
                }
                marker.createNewFile() || marker.isFile
            }
        }

    suspend fun currentDevice(): FfiPushDevice? {
        if (!prepare()) return null
        val project = FirebaseApp.getInstance().options.projectId ?: return null
        val token = FirebaseMessaging.getInstance().token.completed()
        if (!token.isSuccessful) return null
        return FfiPushDevice(
            SecretBytes(token.result.encodeToByteArray()),
            "android",
            null,
            "fcm",
            project,
        )
    }

    private suspend fun <T> Task<T>.completed(): Task<T> =
        suspendCancellableCoroutine { continuation ->
            addOnCompleteListener { continuation.resume(it) }
        }
}
