// Where saved media goes (Settings › General, Save media to): Downloads/Papo, or a folder the
// person picked through Android's folder chooser, kept with a persisted permission. Owns choosing,
// labelling and resetting the folder; saving files is `MediaDownloads`'.

package io.github.chriexpe.papo.compose.ui.settings

import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalContext
import io.github.chriexpe.papo.compose.R
import io.github.chriexpe.papo.compose.media.downloadLocation
import io.github.chriexpe.papo.compose.session.LocalClientPreferences
import io.github.chriexpe.papo.compose.session.label
import io.github.chriexpe.papo.compose.session.ui
import io.github.chriexpe.papo.compose.ui.conversation.label
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The read and write grant a picked folder keeps. */
private const val TREE_GRANT =
    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION

/** The folder setting as a page shows and changes it. */
internal class DownloadFolder(
    /** "Downloads/Papo" or the picked folder's name. */
    val label: String,
    /** Whether a picked folder is in use, so Use Downloads/Papo can take it back. */
    val custom: Boolean,
    /** Opens Android's folder chooser. */
    val choose: () -> Unit,
    /** Returns to Downloads/Papo and lets the picked folder go. */
    val reset: () -> Unit,
)

/** The folder setting; [feedback] tells how a change went. */
@Composable
internal fun rememberDownloadFolder(feedback: (String) -> Unit): DownloadFolder {
    val context = LocalContext.current
    val prefs = LocalClientPreferences.current
    val folder = prefs.string("download-tree")
    val coroutines = rememberCoroutineScope()
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
            if (uri != null)
                coroutines.launch {
                    try {
                        val label =
                            withContext(Dispatchers.IO) {
                                context.contentResolver.takePersistableUriPermission(
                                    uri,
                                    TREE_GRANT,
                                )
                                val document =
                                    DocumentsContract.buildDocumentUriUsingTree(
                                        uri,
                                        DocumentsContract.getTreeDocumentId(uri),
                                    )
                                context.contentResolver
                                    .query(
                                        document,
                                        arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                                        null,
                                        null,
                                        null,
                                    )
                                    ?.use { cursor ->
                                        if (cursor.moveToFirst()) cursor.getString(0) else null
                                    } ?: ui(R.string.selected_folder)
                            }
                        val previous = folder.takeIf { it.isNotBlank() }?.let(Uri::parse)
                        prefs.set("download-tree", uri.toString())
                        prefs.set("download-label", label)
                        if (previous != null && previous != uri)
                            withContext(Dispatchers.IO) {
                                runCatching {
                                    context.contentResolver.releasePersistableUriPermission(
                                        previous,
                                        TREE_GRANT,
                                    )
                                }
                            }
                        feedback(ui(R.string.download_folder_updated))
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        feedback(e.message ?: ui(R.string.couldn_t_use_that_folder))
                    }
                }
        }
    return DownloadFolder(
        label = downloadLocation(context),
        custom = folder.isNotBlank(),
        choose = { picker.launch(folder.takeIf { it.isNotBlank() }?.let(Uri::parse)) },
        reset = {
            val old = Uri.parse(folder)
            prefs.set("download-tree", "")
            prefs.set("download-label", "")
            runCatching { context.contentResolver.releasePersistableUriPermission(old, TREE_GRANT) }
            feedback(ui(R.string.downloads_will_be_saved_to_downloads_papo))
        },
    )
}
