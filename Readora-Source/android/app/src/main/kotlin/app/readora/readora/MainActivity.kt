package app.readora.readora

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Android document access, external PDF intent activation, and SAF folder browsing.
 *
 * Memory contract: no operation in this class ever holds a whole PDF in the Java
 * heap. Documents are staged into the app cache with a bounded transfer buffer,
 * and saves are streamed from that file straight into the provider.
 */
class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private data class PendingSave(
        val path: String,
        val name: String,
        val source: Uri,
        val sourceDigest: String,
    )

    private var pendingSave: PendingSave? = null
    private var pendingResult: MethodChannel.Result? = null
    private var pendingOpenResult: MethodChannel.Result? = null
    private var pendingTreeResult: MethodChannel.Result? = null

    private var activationChannel: MethodChannel? = null
    private var activationDartReady = false
    private val pendingActivatedDocs = mutableListOf<Map<String, Any?>>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureIncomingIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppUpdates.attach(this, flutterEngine)
        // Primary SAF channel (kept first for contract consistency).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.readora/saf").setMethodCallHandler { call, result ->
            val arguments = call.arguments as? Map<*, *>
            when (call.method) {
                "materialize" -> runIo(result) {
                    val uri = contentUri(arguments?.get("uri"))
                    materialize(uri)
                }
                "release" -> runIo(result) {
                    val path = arguments?.get("path") as? String
                    if (path != null) deleteQuietly(File(path))
                    true
                }
                "canWrite" -> runIo(result) {
                    val uri = contentUri(arguments?.get("uri"))
                    isProviderWritable(uri)
                }
                "saveInPlace" -> {
                    val save = try {
                        pendingFrom(arguments)
                    } catch (error: Exception) {
                        result.error("saf_io", error.message ?: "Invalid save request.", null)
                        return@setMethodCallHandler
                    }
                    runIo(result) {
                        writeInPlaceVerified(save)
                    }
                }
                "saveCopy" -> {
                    val save = pendingFrom(arguments)
                    runIo(result) {
                        val tree = contentUri(arguments?.get("tree"))
                        val parent = DocumentsContract.buildDocumentUriUsingTree(
                            tree,
                            DocumentsContract.getTreeDocumentId(tree),
                        )
                        val safeBase = save.name.replace(Regex("(?i)\\.pdf$"), "").replace(Regex("[/\\\\]"), "_")
                        val targetName = "${safeBase}_readora_${UUID.randomUUID()}.pdf"
                        val target = DocumentsContract.createDocument(
                            contentResolver,
                            parent,
                            "application/pdf",
                            targetName,
                        ) ?: throw IllegalStateException("This provider cannot create a PDF in the selected folder.")
                        ensureNotSource(target, save.source)
                        writeVerified(target, save, targetName)
                    }
                }
                "openDocument" -> {
                    if (pendingOpenResult != null) {
                        result.error("busy", "Another document picker is already open.", null)
                        return@setMethodCallHandler
                    }
                    pendingOpenResult = result
                    try {
                        startActivityForResult(
                            Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/pdf"
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
                                )
                            },
                            REQUEST_OPEN_DOCUMENT,
                        )
                    } catch (error: Exception) {
                        pendingOpenResult = null
                        result.error("saf_io", "No document picker is available: ${error.message}", null)
                    }
                }
                "persistRead" -> runIo(result) {
                    val uri = contentUri(arguments?.get("uri"))
                    tryPersistPermissions(uri)
                }
                "openFolderTree" -> {
                    if (pendingTreeResult != null) {
                        result.error("busy", "Another folder picker is already open.", null)
                        return@setMethodCallHandler
                    }
                    pendingTreeResult = result
                    try {
                        startActivityForResult(
                            Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
                                )
                            },
                            REQUEST_OPEN_TREE,
                        )
                    } catch (error: Exception) {
                        pendingTreeResult = null
                        result.error("saf_io", "No folder picker is available: ${error.message}", null)
                    }
                }
                "listFolderTree" -> runIo(result) {
                    val tree = contentUri(arguments?.get("tree"))
                    val folderDocId = (arguments?.get("documentId") as? String)?.takeIf { it.isNotBlank() }
                        ?: DocumentsContract.getTreeDocumentId(tree)
                    listFolderChildren(tree, folderDocId)
                }
                "saveAs" -> {
                    if (pendingSave != null) {
                        result.error("busy", "Another Save As is already in progress.", null)
                        return@setMethodCallHandler
                    }
                    val save = try {
                        pendingFrom(arguments)
                    } catch (error: Exception) {
                        result.error("saf_io", error.message ?: "Invalid save request.", null)
                        return@setMethodCallHandler
                    }
                    pendingSave = save
                    pendingResult = result
                    try {
                        startActivityForResult(
                            Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/pdf"
                                putExtra(Intent.EXTRA_TITLE, save.name)
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
                                )
                            },
                            REQUEST_SAVE_AS,
                        )
                    } catch (error: Exception) {
                        pendingSave = null
                        pendingResult = null
                        result.error("saf_io", "No document picker is available: ${error.message}", null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Document activation channel for cold/warm ACTION_VIEW and ACTION_SEND PDF intents.
        activationChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.readora/activation").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "consumeInitialDocuments") {
                    activationDartReady = true
                    val snapshot = pendingActivatedDocs.toList()
                    pendingActivatedDocs.clear()
                    result.success(snapshot)
                } else {
                    result.notImplemented()
                }
            }
        }

        pruneStagedFiles()
    }

    private fun captureIncomingIntent(incoming: Intent?) {
        if (incoming == null) return
        val action = incoming.action ?: return
        val uris = mutableListOf<Uri>()
        when (action) {
            Intent.ACTION_VIEW -> {
                incoming.data?.let { uris.add(it) }
            }
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                val streamUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    incoming.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    incoming.getParcelableExtra(Intent.EXTRA_STREAM)
                }
                if (streamUri != null) {
                    uris.add(streamUri)
                } else {
                    incoming.clipData?.let { clip ->
                        for (i in 0 until clip.itemCount) {
                            clip.getItemAt(i)?.uri?.let { uris.add(it) }
                        }
                    }
                }
            }
            else -> return
        }
        if (uris.isEmpty()) return

        executor.execute {
            val entries = mutableListOf<Map<String, Any?>>()
            for (uri in uris) {
                val isContent = uri.scheme == "content"
                val persisted = if (isContent) tryPersistPermissions(uri) else false
                val name = if (isContent) {
                    displayName(uri) ?: uri.lastPathSegment ?: "document.pdf"
                } else {
                    File(uri.path ?: "document.pdf").name
                }
                entries.add(
                    mapOf(
                        "uri" to uri.toString(),
                        "name" to name,
                        "isContentUri" to isContent,
                        "persisted" to persisted,
                    ),
                )
            }
            main.post {
                if (activationDartReady && activationChannel != null) {
                    activationChannel?.invokeMethod("onDocumentsOpened", entries)
                } else {
                    pendingActivatedDocs.addAll(entries)
                }
            }
        }
    }

    private fun tryPersistPermissions(uri: Uri): Boolean {
        return try {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
            true
        } catch (_: SecurityException) {
            try {
                contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
                true
            } catch (_: SecurityException) {
                false
            }
        }
    }

    private fun isProviderWritable(uri: Uri): Boolean {
        return try {
            val hasWriteGrant = checkUriPermission(
                uri,
                android.os.Process.myPid(),
                android.os.Process.myUid(),
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            ) == android.content.pm.PackageManager.PERMISSION_GRANTED
            if (DocumentsContract.isDocumentUri(this, uri)) {
                var flagWritable = false
                contentResolver.query(
                    uri,
                    arrayOf(DocumentsContract.Document.COLUMN_FLAGS),
                    null,
                    null,
                    null,
                )?.use { cursor ->
                    if (cursor.moveToFirst() && !cursor.isNull(0)) {
                        val flags = cursor.getInt(0)
                        flagWritable = (flags and DocumentsContract.Document.FLAG_SUPPORTS_WRITE) != 0
                    }
                }
                if (!flagWritable) return false
            }
            if (!hasWriteGrant) return false
            // Use "rw" (O_RDWR) rather than "w" (O_WRONLY | O_TRUNC) so probing
            // write access never truncates the underlying document.
            contentResolver.openFileDescriptor(uri, "rw")?.use { true } ?: false
        } catch (_: Exception) {
            false
        }
    }

    private fun listFolderChildren(treeUri: Uri, parentDocId: String): List<Map<String, Any?>> {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )
        val entries = mutableListOf<Map<String, Any?>>()
        contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            val idCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
            val sizeCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
            val modCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
            while (cursor.moveToNext()) {
                val docId = if (idCol >= 0 && !cursor.isNull(idCol)) cursor.getString(idCol) else continue
                val name = if (nameCol >= 0 && !cursor.isNull(nameCol)) cursor.getString(nameCol) else docId
                val mime = if (mimeCol >= 0 && !cursor.isNull(mimeCol)) cursor.getString(mimeCol) else ""
                val isDir = mime == DocumentsContract.Document.MIME_TYPE_DIR
                val isPdf = mime.equals("application/pdf", ignoreCase = true) ||
                    name.lowercase().endsWith(".pdf")
                if (!isDir && !isPdf) continue
                val size = if (sizeCol >= 0 && !cursor.isNull(sizeCol)) cursor.getLong(sizeCol) else null
                val modified = if (modCol >= 0 && !cursor.isNull(modCol)) cursor.getLong(modCol) else null
                val itemUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                entries.add(
                    mapOf(
                        "documentId" to docId,
                        "uri" to itemUri.toString(),
                        "name" to name,
                        "isDirectory" to isDir,
                        "size" to size,
                        "modifiedMs" to modified,
                    ),
                )
            }
        }
        return entries
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_OPEN_DOCUMENT) {
            val pending = pendingOpenResult
            pendingOpenResult = null
            if (pending == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null || uri.scheme != "content") {
                pending.success(mapOf("cancelled" to true))
                return
            }
            executor.execute {
                val persisted = tryPersistPermissions(uri)
                val name = displayName(uri) ?: "document.pdf"
                main.post {
                    pending.success(
                        mapOf("uri" to uri.toString(), "name" to name, "persisted" to persisted),
                    )
                }
            }
            return
        }
        if (requestCode == REQUEST_OPEN_TREE) {
            val pending = pendingTreeResult
            pendingTreeResult = null
            if (pending == null) return
            val tree = data?.data
            if (resultCode != Activity.RESULT_OK || tree == null || tree.scheme != "content") {
                pending.success(mapOf("cancelled" to true))
                return
            }
            executor.execute {
                val persisted = tryPersistPermissions(tree)
                val docId = try {
                    DocumentsContract.getTreeDocumentId(tree)
                } catch (_: Exception) {
                    tree.lastPathSegment ?: "Folder"
                }
                val docUri = DocumentsContract.buildDocumentUriUsingTree(tree, docId)
                val name = displayName(docUri) ?: docId.substringAfterLast(':').substringAfterLast('/')
                main.post {
                    pending.success(
                        mapOf(
                            "uri" to tree.toString(),
                            "documentId" to docId,
                            "name" to name.ifBlank { "Folder" },
                            "persisted" to persisted,
                        ),
                    )
                }
            }
            return
        }
        if (requestCode != REQUEST_SAVE_AS) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val save = pendingSave
        val pending = pendingResult
        pendingSave = null
        pendingResult = null
        if (save == null || pending == null) return
        val target = data?.data
        if (resultCode != Activity.RESULT_OK || target == null) {
            pending.success(mapOf("cancelled" to true))
            return
        }
        executor.execute {
            try {
                ensureNotSource(target, save.source)
                val value = writeVerified(target, save, save.name)
                main.post { pending.success(value) }
            } catch (error: Exception) {
                main.post {
                    pending.error(
                        "saf_io",
                        "Save As failed. The source was not modified. ${error.message ?: error.javaClass.simpleName}",
                        null,
                    )
                }
            }
        }
    }

    /** Copies a provider document into the app cache with a bounded buffer. */
    private fun materialize(uri: Uri): Map<String, Any> {
        val folder = File(cacheDir, STAGING_FOLDER)
        if (!folder.exists() && !folder.mkdirs()) {
            throw IllegalStateException("The app cache is unavailable for staging this document.")
        }
        val target = File(folder, "doc-${UUID.randomUUID()}.pdf")
        val digest = MessageDigest.getInstance("SHA-256")
        var total = 0L
        try {
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(target).use { output ->
                    val buffer = ByteArray(TRANSFER_BUFFER)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (count == 0) continue
                        digest.update(buffer, 0, count)
                        output.write(buffer, 0, count)
                        total += count
                    }
                    output.flush()
                }
            } ?: throw IllegalStateException("The provider did not open this document for reading.")
        } catch (error: Exception) {
            deleteQuietly(target)
            throw error
        }
        return mapOf(
            "path" to target.absolutePath,
            "digest" to hex(digest.digest()),
            "length" to total,
            "writable" to isProviderWritable(uri),
        )
    }

    private fun pendingFrom(arguments: Map<*, *>?): PendingSave {
        val source = contentUri(arguments?.get("source"))
        val expectedDigest = arguments?.get("sourceDigest") as? String
            ?: throw IllegalArgumentException("Missing source fingerprint.")
        val path = arguments?.get("path") as? String
            ?: throw IllegalArgumentException("Missing staged PDF.")
        val staged = File(path)
        if (!staged.isFile || staged.length() <= 0L) {
            throw IllegalStateException("The staged PDF is no longer available. Reopen the document.")
        }
        val name = arguments?.get("name") as? String ?: "document.pdf"
        val currentDigest = digest(source)
        if (currentDigest != expectedDigest) {
            throw IllegalStateException("The source changed. Reopen it before saving.")
        }
        return PendingSave(path, name, source, expectedDigest)
    }

    private fun ensureNotSource(target: Uri, source: Uri) {
        if (target.authority != source.authority) return
        val same = try {
            DocumentsContract.getDocumentId(target) == DocumentsContract.getDocumentId(source)
        } catch (_: Exception) {
            false
        }
        if (same) throw IllegalStateException("The provider returned the original document; no data was written.")
    }

    /**
     * Writes verified staged PDF bytes back into the authorized source SAF URI
     * when the provider explicitly supports write/truncate access.
     */
    private fun writeInPlaceVerified(save: PendingSave): Map<String, Any> {
        if (!isProviderWritable(save.source)) {
            throw IllegalStateException("READ_ONLY_PROVIDER: This document provider does not allow saving in place. Use Save As.")
        }
        val staged = File(save.path)
        val expectedOutput = digestOfFile(staged)
        val outStream = try {
            contentResolver.openOutputStream(save.source, "wt")
        } catch (_: Exception) {
            contentResolver.openOutputStream(save.source, "w")
        } ?: throw IllegalStateException("READ_ONLY_PROVIDER: The provider refused to open this PDF for writing. Use Save As.")

        outStream.use { output ->
            FileInputStream(staged).use { input ->
                val buffer = ByteArray(TRANSFER_BUFFER)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    if (count == 0) continue
                    output.write(buffer, 0, count)
                }
            }
            output.flush()
        }
        val verifiedDigest = digest(save.source)
        if (verifiedDigest != expectedOutput) {
            throw IllegalStateException("Saved PDF failed readback verification.")
        }
        return mapOf(
            "uri" to save.source.toString(),
            "name" to (displayName(save.source) ?: save.name),
            "persisted" to true,
            "digest" to verifiedDigest,
        )
    }

    private fun writeVerified(target: Uri, save: PendingSave, suggestedName: String): Map<String, Any> {
        val staged = File(save.path)
        val expectedOutput = try {
            digestOfFile(staged)
        } catch (error: Exception) {
            throw IllegalStateException(
                "The staged PDF could not be read. Reopen the document and try again.",
                error,
            )
        }
        try {
            contentResolver.openOutputStream(target, "w")?.use { output ->
                FileInputStream(staged).use { input ->
                    val buffer = ByteArray(TRANSFER_BUFFER)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (count == 0) continue
                        output.write(buffer, 0, count)
                    }
                }
                output.flush()
            } ?: throw IllegalStateException("The provider did not open the new copy for writing.")
            if (digest(target) != expectedOutput) throw IllegalStateException("The saved copy failed readback verification.")
            if (digest(save.source) != save.sourceDigest) throw IllegalStateException("The source changed during saving.")
            val persisted = tryPersistPermissions(target)
            val resolvedName = displayName(target) ?: suggestedName
            return mapOf(
                "uri" to target.toString(),
                "name" to resolvedName,
                "persisted" to persisted,
                "digest" to expectedOutput,
            )
        } catch (error: Exception) {
            throw IllegalStateException(
                "The copy could not be verified; the source was not modified. " +
                    "A partial copy may remain: ${error.message ?: error.javaClass.simpleName}",
                error,
            )
        }
    }

    private fun displayName(uri: Uri): String? = try {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst() && !cursor.isNull(0)) cursor.getString(0) else null
        }
    } catch (_: Exception) {
        null
    }

    private fun contentUri(value: Any?): Uri {
        val uri = Uri.parse(value as? String ?: throw IllegalArgumentException("Missing document URI."))
        if (uri.scheme != "content") throw IllegalArgumentException("A content URI is required.")
        return uri
    }

    /** SHA-256 of a provider document, streamed with a bounded buffer. */
    private fun digest(uri: Uri): String = contentResolver.openInputStream(uri)?.use { stream ->
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(TRANSFER_BUFFER)
        while (true) {
            val count = stream.read(buffer)
            if (count < 0) break
            if (count > 0) digest.update(buffer, 0, count)
        }
        hex(digest.digest())
    } ?: throw IllegalStateException("The provider did not allow verification of this document.")

    /** SHA-256 of a staged cache file, streamed with a bounded buffer. */
    private fun digestOfFile(file: File): String = FileInputStream(file).use { stream ->
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(TRANSFER_BUFFER)
        while (true) {
            val count = stream.read(buffer)
            if (count < 0) break
            if (count > 0) digest.update(buffer, 0, count)
        }
        hex(digest.digest())
    }

    private fun hex(bytes: ByteArray): String = bytes.joinToString("") { "%02x".format(it.toInt() and 0xff) }

    /** Removes staged documents left behind by a previous process. */
    private fun pruneStagedFiles() {
        val folder = File(cacheDir, STAGING_FOLDER)
        val cutoff = System.currentTimeMillis() - STAGING_MAX_AGE_MS
        val files = folder.listFiles() ?: return
        for (file in files) {
            if (file.lastModified() < cutoff) deleteQuietly(file)
        }
    }

    private fun deleteQuietly(file: File) {
        try {
            if (file.exists()) file.delete()
        } catch (_: Exception) {
            // Cache files are best-effort.
        }
    }

    private fun runIo(result: MethodChannel.Result, operation: () -> Any?) {
        executor.execute {
            try {
                val value = operation()
                main.post { result.success(value) }
            } catch (error: Exception) {
                main.post { result.error("saf_io", error.message ?: "Document provider operation failed.", null) }
            }
        }
    }

    override fun onDestroy() {
        pendingResult?.error("saf_io", "The Save As picker was closed before saving.", null)
        pendingResult = null
        pendingSave = null
        pendingOpenResult?.error("saf_io", "The document picker was closed before a file was chosen.", null)
        pendingOpenResult = null
        pendingTreeResult?.error("saf_io", "The folder picker was closed before a folder was chosen.", null)
        pendingTreeResult = null
        executor.shutdown()
        super.onDestroy()
    }

    private companion object {
        const val REQUEST_OPEN_DOCUMENT = 7700
        const val REQUEST_SAVE_AS = 7701
        const val REQUEST_OPEN_TREE = 7702
        const val TRANSFER_BUFFER = 128 * 1024
        const val STAGING_FOLDER = "readora-staging"
        const val STAGING_MAX_AGE_MS = 24L * 60L * 60L * 1000L
    }
}
