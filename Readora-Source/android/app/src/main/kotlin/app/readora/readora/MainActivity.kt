package app.readora.readora

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.BatteryManager
import android.os.PowerManager
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.provider.Settings
import android.system.Os
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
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
    private val speaker by lazy { Speaker(this) }

    private data class PendingSave(
        val path: String,
        val name: String,
        val source: Uri,
        val sourceDigest: String,
    )

    private var pendingSave: PendingSave? = null

    /** Set by the main thread, and looked at between the parts of a document that is being copied. */
    @Volatile private var openingCancelled = false

    /** Cached copies that a tab uses. Only the executor changes it. */
    private val openCopies = mutableSetOf<String>()
    private var pendingResult: MethodChannel.Result? = null
    private var pendingOpenResult: MethodChannel.Result? = null
    private var pendingTreeResult: MethodChannel.Result? = null

    private var activationChannel: MethodChannel? = null
    private var activationDartReady = false
    private val pendingActivatedDocs = mutableListOf<Map<String, Any?>>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        useFastScreen()
        captureIncomingIntent(intent)
    }

    /** Asks for the highest refresh rate of the screen, as some phones use only 60 Hz for other apps. */
    private fun useFastScreen() {
        try {
            @Suppress("DEPRECATION")
            val screen = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay
            val now = screen?.mode ?: return
            val best = screen.supportedModes
                .filter { it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight }
                .maxByOrNull { it.refreshRate } ?: return
            if (best.modeId != now.modeId) {
                window.attributes = window.attributes.apply { preferredDisplayModeId = best.modeId }
            }
        } catch (_: Exception) {
            // The usual rate is fine too.
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureIncomingIntent(intent)
    }

    private var senses: Senses? = null

    override fun onStart() {
        super.onStart()
        senses?.setVisible(true)
    }

    override fun onStop() {
        senses?.setVisible(false)
        super.onStop()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AppUpdates.attach(this, flutterEngine)
        senses = Senses(this, flutterEngine)
        // Primary SAF channel (kept first for contract consistency).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.readora/saf").setMethodCallHandler { call, result ->
            val arguments = call.arguments as? Map<*, *>
            when (call.method) {
                "materialize" -> {
                    openingCancelled = false
                    runIo(result) { materialize(contentUri(arguments?.get("uri"))) }
                }
                "release" -> runIo(result) {
                    val path = arguments?.get("path") as? String
                    if (path != null) openCopies.remove(path) // It stays for the next time, see makeRoom.
                    true
                }
                "fingerprint" -> runIo(result) { fingerprint(contentUri(arguments?.get("uri"))) }
                "cancelOpening" -> {
                    openingCancelled = true
                    result.success(null)
                }
                "clearCopies" -> runIo(result) {
                    File(cacheDir, STAGING_FOLDER).listFiles()?.forEach { file ->
                        if (openCopies.none { file.path.startsWith(it) }) deleteQuietly(file)
                    }
                    true
                }
                "device" -> {
                    val battery = getSystemService(BATTERY_SERVICE) as BatteryManager
                    result.success(
                        mapOf(
                            "battery" to battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY),
                            "charging" to battery.isCharging,
                            "saver" to (getSystemService(POWER_SERVICE) as PowerManager).isPowerSaveMode,
                            "free" to filesDir.usableSpace,
                        ),
                    )
                }
                "secureScreen" -> {
                    if (arguments?.get("on") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                "openLink" -> {
                    val link = Uri.parse(arguments?.get("uri") as? String ?: "")
                    val opened = link.scheme in setOf("http", "https", "mailto") && try {
                        startActivity(Intent(if (link.scheme == "mailto") Intent.ACTION_SENDTO else Intent.ACTION_VIEW, link))
                        true
                    } catch (_: Exception) {
                        false
                    }
                    result.success(opened)
                }
                "brightness" -> {
                    // That of this window, so no permission is needed. Below 0 follows the device.
                    val look = window.attributes
                    (arguments?.get("level") as? Number)?.toFloat()?.let {
                        look.screenBrightness = if (it < 0) {
                            WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                        } else {
                            it.coerceIn(0.01f, 1f)
                        }
                        window.attributes = look
                    }
                    val own = look.screenBrightness
                    result.success(
                        if (own >= 0) {
                            own.toDouble()
                        } else {
                            Settings.System.getInt(
                                contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128
                            ).coerceIn(1, 255) / 255.0
                        }
                    )
                }
                "keepScreenOn" -> {
                    if (arguments?.get("on") == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                "print" -> {
                    try {
                        printPdf(File(arguments?.get("path") as String), arguments["name"] as? String ?: "PDF")
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("print", error.message ?: "Printing is unavailable.", null)
                    }
                }
                "speak" -> {
                    val text = arguments?.get("text") as? String ?: ""
                    val rate = (arguments?.get("rate") as? Number)?.toFloat() ?: 1f
                    speaker.speak(text, rate, arguments?.get("language") as? String, result)
                }
                "stopSpeaking" -> {
                    speaker.stop()
                    result.success(null)
                }
                "hasFingerprint" -> result.success(Fingerprint.available(this))
                "authenticate" -> Fingerprint.ask(this, result)
                "hideInRecents" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        setRecentsScreenshotEnabled(arguments?.get("hide") != true)
                    }
                    result.success(null)
                }
                "canWrite" -> runIo(result) {
                    val uri = contentUri(arguments?.get("uri"))
                    isProviderWritable(uri)
                }
                "saveInPlace" -> {
                    runIo(result) {
                        val from = (arguments?.get("from") as? Number)?.toLong()
                            ?: throw IllegalArgumentException("Missing length of the document.")
                        writeInPlaceVerified(pendingFrom(arguments), from)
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
                                type = "*/*"
                                putExtra(Intent.EXTRA_MIME_TYPES, READABLE_TYPES)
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
                val isReadable = mime.equals("application/pdf", ignoreCase = true) ||
                    name.substringAfterLast('.', "").lowercase() in READABLE_ENDINGS
                if (!isDir && !isReadable) continue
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

    /**
     * Copies a provider document into the app cache with a bounded buffer. A copy from last time is
     * used again when the document is still the same, so a heavy PDF opens at once.
     */
    private fun materialize(uri: Uri): Map<String, Any> {
        val folder = File(cacheDir, STAGING_FOLDER)
        if (!folder.exists() && !folder.mkdirs()) {
            throw IllegalStateException("The app cache is unavailable for staging this document.")
        }
        val name = hex(MessageDigest.getInstance("SHA-256").digest(uri.toString().toByteArray())).take(32)
        val target = File(folder, "doc-$name.pdf")
        val before = fingerprint(uri)
        if (!(target.isFile && recordOf(target).let { it.isFile && it.readText() == stateOf(target, uri, before) })) {
            makeRoom(folder, target)
            recordOf(target).delete()
            // A viewer that still has the old file open keeps it, and the new one gets its name.
            target.delete()
            try {
                if (!copyFile(uri, target)) contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(target).use { output ->
                        val buffer = ByteArray(TRANSFER_BUFFER)
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            if (openingCancelled) throw IllegalStateException("Opening was cancelled.")
                            output.write(buffer, 0, count)
                        }
                    }
                } ?: throw IllegalStateException("The provider did not open this document for reading.")
                if (fingerprint(uri) != before) {
                    throw IllegalStateException("The document changed while it was being opened. Open it again.")
                }
            } catch (error: Exception) {
                deleteQuietly(target)
                throw error
            }
            remember(target, uri, before)
        }
        target.setLastModified(System.currentTimeMillis())
        openCopies.add(target.absolutePath)
        return mapOf(
            "path" to target.absolutePath,
            "digest" to before,
            "length" to target.length(),
            "writable" to isProviderWritable(uri),
        )
    }

    /**
     * Lets Android copy a real file by itself, which is much faster for a heavy PDF than reading and
     * writing it here. Returns false when the provider only streams.
     */
    private fun copyFile(uri: Uri, target: File): Boolean {
        val descriptor = try {
            contentResolver.openFileDescriptor(uri, "r")
        } catch (_: Exception) {
            null
        } ?: return false
        descriptor.use {
            val size = it.statSize
            if (size <= 0) return false
            val input = FileInputStream(it.fileDescriptor).channel
            FileOutputStream(target).channel.use { output ->
                var done = 0L
                while (done < size) {
                    if (openingCancelled) throw IllegalStateException("Opening was cancelled.")
                    val count = try {
                        input.transferTo(done, minOf(size - done, COPY_PART), output)
                    } catch (_: IOException) {
                        return false
                    }
                    if (count <= 0) return false
                    done += count
                }
            }
        }
        return true
    }

    /** Says which state of the document a cached copy has. */
    private fun recordOf(copy: File) = File(copy.path + ".of")

    private fun remember(copy: File, uri: Uri, fingerprint: String) {
        val state = stateOf(copy, uri, fingerprint)
        if (state == null) recordOf(copy).delete() else recordOf(copy).writeText(state)
    }

    /** Null when nothing says when the document changed, so its copy can't be trusted later. */
    private fun stateOf(copy: File, uri: Uri, fingerprint: String): String? {
        val time = modified(uri).takeIf { it > 0 } ?: try {
            // Documents of the gallery and of many file managers only tell it through the file.
            contentResolver.openFileDescriptor(uri, "r")?.use { Os.fstat(it.fileDescriptor).st_mtime } ?: 0L
        } catch (_: Exception) {
            0L
        }
        return if (time > 0) "$fingerprint\n${copy.length()}\n$time" else null
    }

    /** Removes the copies that were used longest ago, so that they don't take more than the limit. */
    private fun makeRoom(folder: File, keep: File) {
        var total = 0L
        // A phone with much room keeps very large PDFs too, so that they open at once the next time.
        val limit = (cacheDir.usableSpace / 8).coerceIn(CACHE_LIMIT, LARGE_CACHE_LIMIT)
        val copies = folder.listFiles { file -> file.name.endsWith(".pdf") && file != keep && file.path !in openCopies } ?: return
        for (file in copies.sortedByDescending { it.lastModified() }) {
            total += file.length()
            if (total > limit) {
                recordOf(file).delete()
                deleteQuietly(file)
            }
        }
    }

    private fun modified(uri: Uri): Long = try {
        contentResolver.query(
            uri,
            arrayOf(DocumentsContract.Document.COLUMN_LAST_MODIFIED),
            null,
            null,
            null,
        )?.use { if (it.moveToFirst() && !it.isNull(0)) it.getLong(0) else 0L } ?: 0L
    } catch (_: Exception) {
        0L
    }

    /**
     * Tells quickly whether a document changed: its size, its time and the hash of both ends.
     * A provider that only streams gets a hash of everything.
     */
    private fun fingerprint(uri: Uri): String {
        try {
            contentResolver.openFileDescriptor(uri, "r")?.use { descriptor ->
                val size = descriptor.statSize
                if (size > 0) {
                    val channel = FileInputStream(descriptor.fileDescriptor).channel
                    val hash = MessageDigest.getInstance("SHA-256")
                    for (start in longArrayOf(0L, maxOf(0L, size - FINGERPRINT_PART))) {
                        val part = ByteBuffer.allocate(minOf(size, FINGERPRINT_PART).toInt())
                        readFully(channel, part, start)
                        hash.update(part.array())
                    }
                    return "$size-${modified(uri)}-${hex(hash.digest())}"
                }
            }
        } catch (_: IOException) {
            // Not a real file: it can't be read from its end.
        }
        return digest(uri)
    }

    private fun readFully(channel: FileChannel, target: ByteBuffer, start: Long) {
        while (target.hasRemaining()) {
            if (channel.read(target, start + target.position()) < 0) throw IOException("The document is too short.")
        }
    }

    /**
     * Adds the end of the staged file, after the first [from] bytes, to the document itself. The
     * rest of it isn't touched. Returns false when the provider can't do that.
     */
    private fun append(save: PendingSave, from: Long): Boolean {
        val descriptor = try {
            contentResolver.openFileDescriptor(save.source, "rw")
        } catch (_: Exception) {
            null
        } ?: return false
        descriptor.use {
            if (it.statSize != from) return false
            FileInputStream(save.path).channel.use { staged ->
                val size = staged.size() - from
                if (size <= 0 || size > APPEND_LIMIT) return false
                val tail = ByteBuffer.allocate(size.toInt())
                readFully(staged, tail, from)
                tail.flip()
                val output = FileOutputStream(it.fileDescriptor).channel
                try {
                    while (tail.hasRemaining()) output.write(tail, from + tail.position())
                    output.force(true)
                    val saved = ByteBuffer.allocate(size.toInt())
                    readFully(FileInputStream(it.fileDescriptor).channel, saved, from)
                    if (!saved.array().contentEquals(tail.array())) throw IOException("The saved part is different.")
                    return true
                } catch (error: IOException) {
                    // Back to the document as it was.
                    Os.ftruncate(it.fileDescriptor, from)
                    throw IllegalStateException("The change could not be written. The PDF is as it was.", error)
                }
            }
        }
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
        val currentDigest = fingerprint(source)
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
    private fun writeInPlaceVerified(save: PendingSave, from: Long): Map<String, Any> {
        if (!isProviderWritable(save.source)) {
            throw IllegalStateException("READ_ONLY_PROVIDER: This document provider does not allow saving in place. Use Save As.")
        }
        if (!append(save, from)) rewrite(save)
        val saved = fingerprint(save.source)
        remember(File(save.path), save.source, saved)
        return mapOf(
            "uri" to save.source.toString(),
            "name" to (displayName(save.source) ?: save.name),
            "persisted" to true,
            "digest" to saved,
        )
    }

    private fun rewrite(save: PendingSave) {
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
        if (digest(save.source) != expectedOutput) {
            throw IllegalStateException("Saved PDF failed readback verification.")
        }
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
            if (fingerprint(save.source) != save.sourceDigest) throw IllegalStateException("The source changed during saving.")
            val persisted = tryPersistPermissions(target)
            val resolvedName = displayName(target) ?: suggestedName
            return mapOf(
                "uri" to target.toString(),
                "name" to resolvedName,
                "persisted" to persisted,
                "digest" to fingerprint(target),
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

    /** Removes files left behind by a previous process, and the oldest cached copies. */
    private fun pruneStagedFiles() {
        executor.execute {
            val folder = File(cacheDir, STAGING_FOLDER)
            makeRoom(folder, folder)
            val cutoff = System.currentTimeMillis() - STAGING_MAX_AGE_MS
            folder.listFiles()?.forEach { if (it.lastModified() < cutoff && it.path !in openCopies) deleteQuietly(it) }
            cacheDir.listFiles { file -> file.name.startsWith("readora-staged-") || file.name.startsWith("readora-save-") }
                ?.forEach { deleteQuietly(it) }
        }
    }

    /** Gives the PDF as it is to the print service, which draws the pages. */
    private fun printPdf(file: File, name: String) {
        if (!file.canonicalPath.startsWith(cacheDir.canonicalPath + File.separator) || !file.isFile) {
            throw IllegalArgumentException("This document cannot be printed.")
        }
        val adapter = object : PrintDocumentAdapter() {
            override fun onLayout(
                oldAttributes: PrintAttributes?,
                newAttributes: PrintAttributes,
                cancellation: CancellationSignal?,
                callback: LayoutResultCallback,
                extras: Bundle?,
            ) {
                if (cancellation?.isCanceled == true) {
                    callback.onLayoutCancelled()
                    return
                }
                val info = PrintDocumentInfo.Builder(name)
                    .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                    .build()
                callback.onLayoutFinished(info, oldAttributes != newAttributes)
            }

            override fun onWrite(
                pages: Array<out PageRange>,
                destination: ParcelFileDescriptor,
                cancellation: CancellationSignal?,
                callback: WriteResultCallback,
            ) {
                Thread {
                    try {
                        FileInputStream(file).use { input ->
                            FileOutputStream(destination.fileDescriptor).use { output ->
                                val buffer = ByteArray(TRANSFER_BUFFER)
                                while (cancellation?.isCanceled != true) {
                                    val count = input.read(buffer)
                                    if (count < 0) break
                                    output.write(buffer, 0, count)
                                }
                            }
                        }
                        main.post {
                            if (cancellation?.isCanceled == true) {
                                callback.onWriteCancelled()
                            } else {
                                callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                            }
                        }
                    } catch (error: Exception) {
                        main.post { callback.onWriteFailed(error.message) }
                    }
                }.start()
            }
        }
        (getSystemService(Context.PRINT_SERVICE) as PrintManager).print(name, adapter, null)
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
        senses?.close()
        senses = null
        speaker.close()
        executor.shutdown()
        super.onDestroy()
    }

    private companion object {
        /** What the document picker offers. Android knows many books only as plain bytes. */
        private val READABLE_TYPES = arrayOf(
            "application/pdf",
            "application/epub+zip",
            "application/x-mobipocket-ebook",
            "application/vnd.amazon.ebook",
            "application/vnd.amazon.mobi8-ebook",
            "application/x-fictionbook+xml",
            "application/vnd.comicbook+zip",
            "application/x-cbz",
            "application/rtf",
            "text/rtf",
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "application/vnd.oasis.opendocument.text",
            "text/plain",
            "text/markdown",
            "text/html",
            "application/xhtml+xml",
            "application/octet-stream",
        )

        /** The same as in lib/book/book.dart. */
        private val READABLE_ENDINGS = setOf(
            "pdf", "epub", "mobi", "azw", "azw3", "prc", "pdb", "fb2", "fbz", "cbz", "cbt", "cbr",
            "docx", "odt", "rtf", "txt", "md", "markdown", "html", "htm", "xhtml",
        )

        const val REQUEST_OPEN_DOCUMENT = 7700
        const val REQUEST_SAVE_AS = 7701
        const val REQUEST_OPEN_TREE = 7702
        const val TRANSFER_BUFFER = 128 * 1024
        const val STAGING_FOLDER = "readora-staging"
        const val STAGING_MAX_AGE_MS = 14L * 24L * 60L * 60L * 1000L
        const val CACHE_LIMIT = 512L * 1024L * 1024L
        const val LARGE_CACHE_LIMIT = 4096L * 1024L * 1024L
        const val COPY_PART = 32L * 1024L * 1024L
        const val FINGERPRINT_PART = 64L * 1024L
        const val APPEND_LIMIT = 32L * 1024L * 1024L
    }
}
