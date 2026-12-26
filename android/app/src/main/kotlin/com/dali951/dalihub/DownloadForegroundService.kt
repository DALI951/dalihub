package com.dali951.dalihub

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs

data class DownloadTaskState(
    val key: String,
    val repoName: String,
    val appTitle: String,
    val tagName: String,
    val assetName: String,
    val destPath: String,
    val url: String,
    val isPrivate: Boolean,
    val isSelfUpdate: Boolean,
    val autoInstall: Boolean,
    val receivedBytes: Long = 0L,
    val totalBytes: Long = 0L,
    val bytesPerSec: Double = 0.0,
    val status: String = "downloading", // downloading | completed | failed | cancelled
    val errorMessage: String? = null,
    val updatedAtMs: Long = System.currentTimeMillis(),
    val pendingInstall: Boolean = false,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "key" to key,
        "repoName" to repoName,
        "appTitle" to appTitle,
        "tagName" to tagName,
        "assetName" to assetName,
        "localPath" to destPath,
        "receivedBytes" to receivedBytes,
        "totalBytes" to totalBytes,
        "bytesPerSec" to bytesPerSec,
        "status" to status,
        "errorMessage" to errorMessage,
        "updatedAtMs" to updatedAtMs,
        "isPrivate" to isPrivate,
        "isSelfUpdate" to isSelfUpdate,
        "autoInstall" to autoInstall,
        "pendingInstall" to pendingInstall,
    )

    fun toJson(): JSONObject = JSONObject().apply {
        put("key", key)
        put("repoName", repoName)
        put("appTitle", appTitle)
        put("tagName", tagName)
        put("assetName", assetName)
        put("destPath", destPath)
        put("url", if (isPrivate) "" else url) // Never persist private API URLs
        put("isPrivate", isPrivate)
        put("isSelfUpdate", isSelfUpdate)
        put("autoInstall", autoInstall)
        put("receivedBytes", receivedBytes)
        put("totalBytes", totalBytes)
        put("status", status)
        put("errorMessage", errorMessage ?: JSONObject.NULL)
        put("updatedAtMs", updatedAtMs)
        put("pendingInstall", pendingInstall)
    }

    companion object {
        fun fromJson(obj: JSONObject): DownloadTaskState = DownloadTaskState(
            key = obj.optString("key", ""),
            repoName = obj.optString("repoName", ""),
            appTitle = obj.optString("appTitle", ""),
            tagName = obj.optString("tagName", ""),
            assetName = obj.optString("assetName", ""),
            destPath = obj.optString("destPath", ""),
            url = obj.optString("url", ""),
            isPrivate = obj.optBoolean("isPrivate", false),
            isSelfUpdate = obj.optBoolean("isSelfUpdate", false),
            autoInstall = obj.optBoolean("autoInstall", true),
            receivedBytes = obj.optLong("receivedBytes", 0L),
            totalBytes = obj.optLong("totalBytes", 0L),
            bytesPerSec = 0.0,
            status = obj.optString("status", "completed"),
            errorMessage = if (obj.isNull("errorMessage")) null else obj.optString("errorMessage"),
            updatedAtMs = obj.optLong("updatedAtMs", System.currentTimeMillis()),
            pendingInstall = obj.optBoolean("pendingInstall", false),
        )
    }
}

object DownloadManagerBridge {
    private const val STATE_FILE_NAME = "dalihub_bg_downloads_v1.json"

    val tasks = ConcurrentHashMap<String, DownloadTaskState>()
    val pendingAuthTokens = ConcurrentHashMap<String, String>()

    @Volatile
    var isAppInForeground: Boolean = false

    @Volatile
    var eventSink: ((Map<String, Any?>) -> Unit)? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private val stateLock = Any()
    @Volatile
    private var loadedFromDisk = false

    fun emit(event: Map<String, Any?>) {
        val sink = eventSink ?: return
        mainHandler.post {
            try {
                sink(event)
            } catch (_: Exception) {
            }
        }
    }

    fun ensureLoaded(context: Context) {
        if (loadedFromDisk) return
        synchronized(stateLock) {
            if (loadedFromDisk) return
            loadedFromDisk = true
            try {
                val f = File(context.filesDir, STATE_FILE_NAME)
                if (!f.exists()) return
                val arr = JSONArray(f.readText())
                for (i in 0 until arr.length()) {
                    val item = arr.optJSONObject(i) ?: continue
                    val state = DownloadTaskState.fromJson(item)
                    if (state.key.isEmpty()) continue
                    // Only restore completed tasks whose file still exists, or non-downloading tasks
                    if (state.status == "downloading") {
                        // Previous process was killed mid-download; mark interrupted so user can retry cleanly
                        tasks.putIfAbsent(
                            state.key,
                            state.copy(
                                status = "failed",
                                errorMessage = "Interrupted before completion. Tap Retry to resume.",
                                bytesPerSec = 0.0,
                            ),
                        )
                    } else if (state.status != "completed" || File(state.destPath).exists()) {
                        tasks.putIfAbsent(state.key, state)
                    }
                }
            } catch (_: Exception) {
            }
        }
    }

    fun persist(context: Context) {
        synchronized(stateLock) {
            try {
                val arr = JSONArray()
                tasks.values
                    .sortedByDescending { it.updatedAtMs }
                    .take(50)
                    .forEach { arr.put(it.toJson()) }
                val f = File(context.filesDir, STATE_FILE_NAME)
                val tmp = File(context.filesDir, "$STATE_FILE_NAME.tmp")
                tmp.writeText(arr.toString())
                if (f.exists()) f.delete()
                tmp.renameTo(f)
            } catch (_: Exception) {
            }
        }
    }

    fun markInstallHandled(context: Context, keyOrPath: String) {
        for ((k, v) in tasks.entries) {
            if (k == keyOrPath || v.destPath == keyOrPath) {
                if (v.pendingInstall) {
                    val updated = v.copy(pendingInstall = false, updatedAtMs = System.currentTimeMillis())
                    tasks[k] = updated
                    emit(mapOf("type" to "state", "task" to updated.toMap()))
                }
            }
        }
        persist(context)
    }

    fun removeRecord(context: Context, key: String) {
        tasks.remove(key)
        pendingAuthTokens.remove(key)
        persist(context)
    }

    fun snapshotList(context: Context): List<Map<String, Any?>> {
        ensureLoaded(context)
        return tasks.values
            .sortedByDescending { it.updatedAtMs }
            .map { it.toMap() }
    }
}

class DownloadForegroundService : Service() {
    companion object {
        const val ACTION_ENQUEUE = "com.dali951.dalihub.action.ENQUEUE_DOWNLOAD"
        const val ACTION_CANCEL = "com.dali951.dalihub.action.CANCEL_DOWNLOAD"
        const val ACTION_CANCEL_ALL = "com.dali951.dalihub.action.CANCEL_ALL_DOWNLOADS"

        const val EXTRA_KEY = "extra_key"
        const val EXTRA_REPO_NAME = "extra_repo_name"
        const val EXTRA_APP_TITLE = "extra_app_title"
        const val EXTRA_TAG_NAME = "extra_tag_name"
        const val EXTRA_ASSET_NAME = "extra_asset_name"
        const val EXTRA_DEST_PATH = "extra_dest_path"
        const val EXTRA_URL = "extra_url"
        const val EXTRA_TOTAL_BYTES = "extra_total_bytes"
        const val EXTRA_IS_PRIVATE = "extra_is_private"
        const val EXTRA_IS_SELF_UPDATE = "extra_is_self_update"
        const val EXTRA_AUTO_INSTALL = "extra_auto_install"
        const val EXTRA_USER_AGENT = "extra_user_agent"

        const val EXTRA_INSTALL_APK_PATH = "extra_install_apk_path"
        const val EXTRA_INSTALL_KEY = "extra_install_key"
        const val EXTRA_OPEN_DOWNLOADS_TAB = "extra_open_downloads_tab"

        private const val CHANNEL_ONGOING = "dalihub_downloads_ongoing"
        private const val CHANNEL_DONE = "dalihub_downloads_done"
        private const val FOREGROUND_NOTIFICATION_ID = 42001
        private const val MAX_REDIRECTS = 10
        private const val MAX_RETRIES = 3
        private const val BUFFER_SIZE = 64 * 1024
    }

    private lateinit var notificationManager: NotificationManager
    private var wakeLock: PowerManager.WakeLock? = null
    private lateinit var executor: ExecutorService
    private val cancelExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    private val activeFutures = ConcurrentHashMap<String, Future<*>>()
    private val cancelledFlags = ConcurrentHashMap<String, AtomicBoolean>()
    private val activeConnections = ConcurrentHashMap<String, HttpURLConnection>()
    private val serviceLock = Any()

    @Volatile
    private var isForegroundActive = false

    @Volatile
    private var lastNotificationUpdateMs = 0L

    override fun onCreate() {
        super.onCreate()
        DownloadManagerBridge.ensureLoaded(applicationContext)
        notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        createChannels()

        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "DaliHub::BackgroundDownloadLock").apply {
            setReferenceCounted(false)
        }
        executor = Executors.newFixedThreadPool(3)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_ENQUEUE -> handleEnqueue(intent)
            ACTION_CANCEL -> {
                val key = intent.getStringExtra(EXTRA_KEY)
                if (key.isNullOrBlank()) {
                    cancelAllDownloads()
                } else {
                    cancelSingleDownload(key)
                }
            }
            ACTION_CANCEL_ALL -> cancelAllDownloads()
            else -> {
                if (activeDownloadTasks().isEmpty()) {
                    stopServiceGracefully()
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // Android 15+ dataSync foreground service timeout guard — cleanly stop without crashing.
        cancelAllDownloads(reason = "Background time limit reached. Tap Retry to resume.")
        stopServiceGracefully()
    }

    override fun onDestroy() {
        releaseWakeLock()
        try {
            executor.shutdownNow()
            cancelExecutor.shutdownNow()
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    private fun handleEnqueue(intent: Intent) {
        val key = intent.getStringExtra(EXTRA_KEY) ?: return
        val url = intent.getStringExtra(EXTRA_URL) ?: return
        val destPath = intent.getStringExtra(EXTRA_DEST_PATH) ?: return
        val repoName = intent.getStringExtra(EXTRA_REPO_NAME) ?: ""
        val appTitle = intent.getStringExtra(EXTRA_APP_TITLE) ?: repoName
        val tagName = intent.getStringExtra(EXTRA_TAG_NAME) ?: ""
        val assetName = intent.getStringExtra(EXTRA_ASSET_NAME) ?: File(destPath).name
        val totalBytes = intent.getLongExtra(EXTRA_TOTAL_BYTES, 0L)
        val isPrivate = intent.getBooleanExtra(EXTRA_IS_PRIVATE, false)
        val isSelfUpdate = intent.getBooleanExtra(EXTRA_IS_SELF_UPDATE, false)
        val autoInstall = intent.getBooleanExtra(EXTRA_AUTO_INSTALL, true)
        val userAgent = intent.getStringExtra(EXTRA_USER_AGENT) ?: "DaliHub/1.1.0 (DALI951)"

        synchronized(serviceLock) {
            // Prevent duplicate concurrent download of the same key
            val existingFuture = activeFutures[key]
            if (existingFuture != null && !existingFuture.isDone) {
                promoteOrUpdateForegroundNotification(force = true)
                return
            }

            val initialState = DownloadTaskState(
                key = key,
                repoName = repoName,
                appTitle = appTitle,
                tagName = tagName,
                assetName = assetName,
                destPath = destPath,
                url = url,
                isPrivate = isPrivate,
                isSelfUpdate = isSelfUpdate,
                autoInstall = autoInstall,
                receivedBytes = 0L,
                totalBytes = totalBytes,
                bytesPerSec = 0.0,
                status = "downloading",
                errorMessage = null,
                updatedAtMs = System.currentTimeMillis(),
                pendingInstall = false,
            )
            val cancelFlag = AtomicBoolean(false)
            cancelledFlags[key] = cancelFlag
            DownloadManagerBridge.tasks[key] = initialState
            DownloadManagerBridge.persist(applicationContext)

            // MUST call startForeground immediately in onStartCommand to satisfy Android 8-16 FGS rules!
            promoteOrUpdateForegroundNotification(force = true)
            acquireWakeLock()

            DownloadManagerBridge.emit(mapOf("type" to "state", "task" to initialState.toMap()))

            val future = executor.submit {
                executeDownload(initialState, cancelFlag, userAgent)
            }
            activeFutures[key] = future
        }
    }

    private fun cancelSingleDownload(key: String, reason: String = "Cancelled") {
        cancelledFlags[key]?.set(true)
        val conn = activeConnections.remove(key)
        if (conn != null) {
            cancelExecutor.execute {
                try {
                    conn.disconnect()
                } catch (_: Exception) {
                }
            }
        }
        activeFutures.remove(key)?.cancel(true)

        val current = DownloadManagerBridge.tasks[key]
        if (current != null && current.status == "downloading") {
            cleanupPartFile(current.destPath)
            val cancelledState = current.copy(
                status = "cancelled",
                errorMessage = reason,
                bytesPerSec = 0.0,
                updatedAtMs = System.currentTimeMillis(),
            )
            DownloadManagerBridge.tasks[key] = cancelledState
            DownloadManagerBridge.pendingAuthTokens.remove(key)
            DownloadManagerBridge.persist(applicationContext)
            DownloadManagerBridge.emit(mapOf("type" to "state", "task" to cancelledState.toMap()))
        }
        checkStopIfIdle()
    }

    private fun cancelAllDownloads(reason: String = "Cancelled") {
        val keys = activeFutures.keys.toList()
        for (k in keys) {
            cancelSingleDownload(k, reason)
        }
        checkStopIfIdle()
    }

    private fun executeDownload(
        initialTask: DownloadTaskState,
        cancelFlag: AtomicBoolean,
        userAgent: String,
    ) {
        val key = initialTask.key
        // Consume token from in-memory map so it lives ONLY on this worker stack frame
        val authToken = DownloadManagerBridge.pendingAuthTokens.remove(key)
        val destFile = File(initialTask.destPath)
        val partFile = File("${initialTask.destPath}.part")

        var lastError: String? = null
        var succeeded = false
        var finalBytes = 0L

        try {
            destFile.parentFile?.mkdirs()

            for (attempt in 0..MAX_RETRIES) {
                if (cancelFlag.get() || Thread.currentThread().isInterrupted) {
                    throw InterruptedException("Download cancelled")
                }

                if (attempt > 0) {
                    val backoffMs = (1500L shl (attempt - 1)).coerceAtMost(8000L)
                    try {
                        Thread.sleep(backoffMs)
                    } catch (ie: InterruptedException) {
                        throw ie
                    }
                }

                try {
                    val existingLen = if (partFile.exists()) partFile.length() else 0L
                    finalBytes = streamAttempt(
                        task = initialTask,
                        partFile = partFile,
                        existingBytes = existingLen,
                        authToken = authToken,
                        userAgent = userAgent,
                        cancelFlag = cancelFlag,
                    )
                    succeeded = true
                    break
                } catch (e: InterruptedException) {
                    throw e
                } catch (e: NonRetryableHttpException) {
                    lastError = e.message ?: "Download failed (HTTP ${e.statusCode})"
                    break
                } catch (e: Exception) {
                    if (cancelFlag.get()) {
                        throw InterruptedException("Download cancelled")
                    }
                    lastError = e.message ?: e.javaClass.simpleName
                    if (attempt == MAX_RETRIES) break
                }
            }

            if (cancelFlag.get()) {
                cleanupPartFile(initialTask.destPath)
                updateTaskCancelled(initialTask)
                return
            }

            if (!succeeded) {
                // Keep .part only if >0 bytes? Actually clean up partial file to avoid stale corrupt leftovers
                cleanupPartFile(initialTask.destPath)
                updateTaskFailed(initialTask, lastError ?: "Download failed.")
                return
            }

            // Validate downloaded file before atomic commit!
            if (!partFile.exists() || partFile.length() <= 0L) {
                cleanupPartFile(initialTask.destPath)
                updateTaskFailed(initialTask, "Downloaded file was empty.")
                return
            }

            if (initialTask.assetName.endsWith(".apk", ignoreCase = true)) {
                val validationError = validateApkFile(partFile)
                if (validationError != null) {
                    cleanupPartFile(initialTask.destPath)
                    updateTaskFailed(initialTask, validationError)
                    return
                }
            }

            // Atomic move .part -> final path
            if (destFile.exists()) {
                destFile.delete()
            }
            val renamed = partFile.renameTo(destFile)
            if (!renamed) {
                partFile.copyTo(destFile, overwrite = true)
                partFile.delete()
            }

            val actualSize = destFile.length().coerceAtLeast(finalBytes)
            val completedInBg = !DownloadManagerBridge.isAppInForeground
            val isApk = initialTask.assetName.endsWith(".apk", ignoreCase = true)

            val doneState = (DownloadManagerBridge.tasks[key] ?: initialTask).copy(
                receivedBytes = actualSize,
                totalBytes = actualSize,
                bytesPerSec = 0.0,
                status = "completed",
                errorMessage = null,
                updatedAtMs = System.currentTimeMillis(),
                pendingInstall = isApk && completedInBg,
            )
            DownloadManagerBridge.tasks[key] = doneState
            DownloadManagerBridge.persist(applicationContext)

            DownloadManagerBridge.emit(
                mapOf(
                    "type" to "completed",
                    "task" to doneState.toMap(),
                    "shouldAutoInstall" to (isApk && initialTask.autoInstall && !completedInBg),
                ),
            )

            // Post completion notification whenever finished in background OR non-auto-install!
            if (completedInBg || !isApk || !initialTask.autoInstall) {
                postCompletionNotification(doneState, actualSize)
            }
        } catch (_: InterruptedException) {
            cleanupPartFile(initialTask.destPath)
            updateTaskCancelled(initialTask)
        } catch (e: Exception) {
            cleanupPartFile(initialTask.destPath)
            updateTaskFailed(initialTask, e.message ?: "Unexpected download error.")
        } finally {
            activeConnections.remove(key)
            activeFutures.remove(key)
            cancelledFlags.remove(key)
            checkStopIfIdle()
        }
    }

    private fun streamAttempt(
        task: DownloadTaskState,
        partFile: File,
        existingBytes: Long,
        authToken: String?,
        userAgent: String,
        cancelFlag: AtomicBoolean,
    ): Long {
        var currentUrl = URL(task.url)
        var resumeFrom = existingBytes
        var connection: HttpURLConnection? = null

        try {
            var responseCode = -1
            for (hop in 0 until MAX_REDIRECTS) {
                if (cancelFlag.get()) throw InterruptedException("Cancelled")

                val conn = (currentUrl.openConnection() as HttpURLConnection).apply {
                    instanceFollowRedirects = false
                    connectTimeout = 25_000
                    readTimeout = 35_000
                    requestMethod = "GET"
                    setRequestProperty("User-Agent", userAgent)
                    val isApiHost = currentUrl.host.equals("api.github.com", ignoreCase = true)
                    if (task.isPrivate && isApiHost && !authToken.isNullOrBlank()) {
                        setRequestProperty("Authorization", "Bearer ${authToken.trim()}")
                        setRequestProperty("Accept", "application/octet-stream")
                    } else {
                        setRequestProperty("Accept", "*/*")
                    }
                    if (resumeFrom > 0L && !isApiHost) {
                        setRequestProperty("Range", "bytes=$resumeFrom-")
                    }
                }
                activeConnections[task.key] = conn
                connection = conn

                responseCode = conn.responseCode
                if (responseCode == 301 || responseCode == 302 || responseCode == 303 ||
                    responseCode == 307 || responseCode == 308
                ) {
                    val loc = conn.getHeaderField("Location")
                    conn.disconnect()
                    if (loc.isNullOrBlank()) {
                        throw NonRetryableHttpException(responseCode, "Redirect missing Location header.")
                    }
                    currentUrl = URL(currentUrl, loc)
                    continue
                }
                break
            }

            val conn = connection ?: throw IOException("Connection failed.")

            // Handle 416 Range Not Satisfiable by restarting from byte 0
            if (responseCode == 416 && resumeFrom > 0L) {
                conn.disconnect()
                if (partFile.exists()) partFile.delete()
                throw IOException("Range mismatch; restarting cleanly from beginning.")
            }

            if (responseCode == 401 || responseCode == 403 || responseCode == 404) {
                conn.disconnect()
                val msg = when (responseCode) {
                    401, 403 -> "Unauthorized (HTTP $responseCode). Check your GitHub token in Vault."
                    404 -> "Release asset not found (HTTP 404)."
                    else -> "HTTP $responseCode"
                }
                throw NonRetryableHttpException(responseCode, msg)
            }

            if (responseCode != 200 && responseCode != 206) {
                conn.disconnect()
                throw IOException("Server returned HTTP $responseCode.")
            }

            val isPartialResume = (responseCode == 206 && resumeFrom > 0L)
            if (!isPartialResume) {
                resumeFrom = 0L
            }

            val contentLen = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                conn.contentLengthLong
            } else {
                conn.contentLength.toLong()
            }

            val expectedTotal = when {
                isPartialResume && contentLen > 0L -> resumeFrom + contentLen
                contentLen > 0L -> contentLen
                task.totalBytes > 0L -> task.totalBytes
                else -> 0L
            }

            var received = resumeFrom
            val buf = ByteArray(BUFFER_SIZE)
            var lastUiEmitMs = 0L
            var speedWindowStartMs = System.currentTimeMillis()
            var speedWindowBytes = 0L
            var smoothedBps = 0.0

            conn.inputStream.use { input ->
                FileOutputStream(partFile, isPartialResume).use { output ->
                    while (true) {
                        if (cancelFlag.get() || Thread.currentThread().isInterrupted) {
                            throw InterruptedException("Download cancelled")
                        }
                        val read = input.read(buf)
                        if (read == -1) break
                        output.write(buf, 0, read)
                        received += read
                        speedWindowBytes += read

                        val now = System.currentTimeMillis()
                        val winElapsed = now - speedWindowStartMs
                        if (winElapsed >= 450L) {
                            val instantBps = speedWindowBytes * 1000.0 / winElapsed
                            smoothedBps = if (smoothedBps <= 0.0) {
                                instantBps
                            } else {
                                smoothedBps * 0.65 + instantBps * 0.35
                            }
                            speedWindowStartMs = now
                            speedWindowBytes = 0L
                        }

                        if (now - lastUiEmitMs >= 200L) {
                            lastUiEmitMs = now
                            val current = (DownloadManagerBridge.tasks[task.key] ?: task).copy(
                                receivedBytes = received,
                                totalBytes = expectedTotal,
                                bytesPerSec = smoothedBps,
                                updatedAtMs = now,
                            )
                            DownloadManagerBridge.tasks[task.key] = current
                            DownloadManagerBridge.emit(
                                mapOf("type" to "progress", "task" to current.toMap()),
                            )
                            promoteOrUpdateForegroundNotification(force = false)
                        }
                    }
                    output.flush()
                    try {
                        output.fd.sync()
                    } catch (_: Exception) {
                    }
                }
            }

            if (expectedTotal > 0L && received < expectedTotal) {
                throw IOException("Connection closed early (${formatBytes(received)} / ${formatBytes(expectedTotal)}).")
            }
            return received
        } finally {
            try {
                connection?.disconnect()
            } catch (_: Exception) {
            }
        }
    }

    private fun validateApkFile(file: File): String? {
        // 1. Check ZIP local file header magic bytes (PK\x03\x04)
        try {
            val header = ByteArray(4)
            FileInputStream(file).use { fis ->
                if (fis.read(header) < 4) {
                    return "Downloaded APK is too small or corrupted."
                }
            }
            val isZip = header[0] == 0x50.toByte() &&
                header[1] == 0x4B.toByte() &&
                header[2] == 0x03.toByte() &&
                header[3] == 0x04.toByte()
            if (!isZip) {
                return "Downloaded file is not a valid Android APK package."
            }
        } catch (e: Exception) {
            return "Could not verify APK integrity: ${e.message}"
        }

        // 2. Ask Android PackageManager to parse the APK manifest
        return try {
            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageArchiveInfo(
                    file.absolutePath,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageArchiveInfo(file.absolutePath, 0)
            }
            if (pkgInfo == null) {
                "APK package could not be parsed (corrupt or incomplete)."
            } else {
                null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun updateTaskCancelled(task: DownloadTaskState) {
        val prev = DownloadManagerBridge.tasks[task.key]
        if (prev?.status == "cancelled") return
        val cancelledState = (prev ?: task).copy(
            status = "cancelled",
            errorMessage = "Cancelled",
            bytesPerSec = 0.0,
            updatedAtMs = System.currentTimeMillis(),
        )
        DownloadManagerBridge.tasks[task.key] = cancelledState
        DownloadManagerBridge.persist(applicationContext)
        DownloadManagerBridge.emit(mapOf("type" to "state", "task" to cancelledState.toMap()))
    }

    private fun updateTaskFailed(task: DownloadTaskState, error: String) {
        val failedState = (DownloadManagerBridge.tasks[task.key] ?: task).copy(
            status = "failed",
            errorMessage = error,
            bytesPerSec = 0.0,
            updatedAtMs = System.currentTimeMillis(),
        )
        DownloadManagerBridge.tasks[task.key] = failedState
        DownloadManagerBridge.persist(applicationContext)
        DownloadManagerBridge.emit(mapOf("type" to "state", "task" to failedState.toMap()))
        postFailureNotification(failedState, error)
    }

    private fun cleanupPartFile(destPath: String) {
        try {
            val part = File("$destPath.part")
            if (part.exists()) part.delete()
        } catch (_: Exception) {
        }
    }

    private fun activeDownloadTasks(): List<DownloadTaskState> =
        DownloadManagerBridge.tasks.values
            .filter { it.status == "downloading" }
            .sortedBy { it.updatedAtMs }

    private fun checkStopIfIdle() {
        synchronized(serviceLock) {
            if (activeDownloadTasks().isEmpty() && activeFutures.isEmpty()) {
                stopServiceGracefully()
            } else {
                promoteOrUpdateForegroundNotification(force = true)
            }
        }
    }

    private fun stopServiceGracefully() {
        releaseWakeLock()
        if (isForegroundActive) {
            try {
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
            } catch (_: Exception) {
            }
            isForegroundActive = false
        }
        stopSelf()
    }

    private fun acquireWakeLock() {
        try {
            val wl = wakeLock ?: return
            if (!wl.isHeld) {
                // 60-minute safety timeout so WakeLock can never leak indefinitely
                wl.acquire(60L * 60L * 1000L)
            }
        } catch (_: Exception) {
        }
    }

    private fun releaseWakeLock() {
        try {
            val wl = wakeLock ?: return
            if (wl.isHeld) {
                wl.release()
            }
        } catch (_: Exception) {
        }
    }

    private fun promoteOrUpdateForegroundNotification(force: Boolean) {
        val now = System.currentTimeMillis()
        if (!force && isForegroundActive && (now - lastNotificationUpdateMs) < 550L) {
            return
        }
        lastNotificationUpdateMs = now

        val active = activeDownloadTasks()
        if (active.isEmpty()) return

        val notif = buildOngoingNotification(active)
        if (!isForegroundActive) {
            val fgType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            } else {
                0
            }
            ServiceCompat.startForeground(this, FOREGROUND_NOTIFICATION_ID, notif, fgType)
            isForegroundActive = true
        } else {
            notificationManager.notify(FOREGROUND_NOTIFICATION_ID, notif)
        }
    }

    private fun buildOngoingNotification(active: List<DownloadTaskState>): Notification {
        val primary = active.first()
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_OPEN_DOWNLOADS_TAB, true)
        }
        val openPending = PendingIntent.getActivity(
            this,
            42001,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = NotificationCompat.Builder(this, CHANNEL_ONGOING)
            .setSmallIcon(R.drawable.ic_stat_dalihub)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(openPending)

        if (active.size == 1) {
            val pct = if (primary.totalBytes > 0L) {
                ((primary.receivedBytes * 100L) / primary.totalBytes).toInt().coerceIn(0, 100)
            } else {
                -1
            }
            val titleLabel = if (primary.isSelfUpdate) {
                "Updating DaliHub ${primary.tagName}"
            } else {
                "Downloading ${primary.appTitle} ${primary.tagName}".trim()
            }
            val speedPart = if (primary.bytesPerSec > 0.0) {
                " · ${formatBytes(primary.bytesPerSec.toLong())}/s"
            } else {
                ""
            }
            val etaPart = formatEta(primary.receivedBytes, primary.totalBytes, primary.bytesPerSec)
            val subtitle = if (primary.totalBytes > 0L) {
                "$pct% · ${formatBytes(primary.receivedBytes)} / ${formatBytes(primary.totalBytes)}$speedPart$etaPart"
            } else {
                "${formatBytes(primary.receivedBytes)}$speedPart"
            }

            builder
                .setContentTitle(titleLabel)
                .setContentText(subtitle)
                .setSubText(primary.assetName)
                .setProgress(100, pct.coerceAtLeast(0), pct < 0)

            val cancelIntent = Intent(this, DownloadForegroundService::class.java).apply {
                action = ACTION_CANCEL
                putExtra(EXTRA_KEY, primary.key)
            }
            val cancelPending = PendingIntent.getService(
                this,
                (primary.key.hashCode() and 0x7FFF) + 1000,
                cancelIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            builder.addAction(0, "Cancel", cancelPending)
        } else {
            val totalKnown = active.sumOf { it.totalBytes }
            val totalRecv = active.sumOf { it.receivedBytes }
            val totalBps = active.sumOf { it.bytesPerSec.toLong() }
            val pct = if (totalKnown > 0L) {
                ((totalRecv * 100L) / totalKnown).toInt().coerceIn(0, 100)
            } else {
                -1
            }
            val names = active.joinToString(", ") { it.appTitle }
            val speedStr = if (totalBps > 0L) " · ${formatBytes(totalBps)}/s" else ""
            builder
                .setContentTitle("Downloading ${active.size} files (${if (pct >= 0) "$pct%" else "..."})")
                .setContentText("$names$speedStr")
                .setProgress(100, pct.coerceAtLeast(0), pct < 0)

            val cancelAllIntent = Intent(this, DownloadForegroundService::class.java).apply {
                action = ACTION_CANCEL_ALL
            }
            val cancelAllPending = PendingIntent.getService(
                this,
                42099,
                cancelAllIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            builder.addAction(0, "Cancel All", cancelAllPending)
        }

        return builder.build()
    }

    private fun postCompletionNotification(task: DownloadTaskState, finalSize: Long) {
        val isApk = task.assetName.endsWith(".apk", ignoreCase = true)
        val notifId = 43000 + (abs(task.key.hashCode()) % 9000)

        val tapIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
            if (isApk) {
                putExtra(EXTRA_INSTALL_APK_PATH, task.destPath)
                putExtra(EXTRA_INSTALL_KEY, task.key)
            } else {
                putExtra(EXTRA_OPEN_DOWNLOADS_TAB, true)
            }
        }
        val tapPending = PendingIntent.getActivity(
            this,
            notifId,
            tapIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val title = when {
            task.isSelfUpdate -> "DaliHub ${task.tagName} ready to install"
            isApk -> "Download complete · ${task.appTitle} ${task.tagName}".trim()
            else -> "Downloaded ${task.appTitle} ${task.tagName}".trim()
        }
        val body = if (isApk) {
            "Tap to install ${task.assetName} (${formatBytes(finalSize)})"
        } else {
            "${task.assetName} (${formatBytes(finalSize)}) saved in DaliHub"
        }

        val builder = NotificationCompat.Builder(this, CHANNEL_DONE)
            .setSmallIcon(R.drawable.ic_stat_dalihub)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(tapPending)

        if (isApk) {
            builder.addAction(0, "Install APK", tapPending)
        }

        notificationManager.notify(notifId, builder.build())
    }

    private fun postFailureNotification(task: DownloadTaskState, error: String) {
        val notifId = 53000 + (abs(task.key.hashCode()) % 9000)
        val tapIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
            putExtra(EXTRA_OPEN_DOWNLOADS_TAB, true)
        }
        val tapPending = PendingIntent.getActivity(
            this,
            notifId,
            tapIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val title = if (task.isSelfUpdate) {
            "DaliHub update failed"
        } else {
            "Download failed · ${task.appTitle}"
        }
        val cleanErr = error.replace("java.io.IOException: ", "").take(160)

        val notif = NotificationCompat.Builder(this, CHANNEL_DONE)
            .setSmallIcon(R.drawable.ic_stat_dalihub)
            .setContentTitle(title)
            .setContentText(cleanErr)
            .setStyle(NotificationCompat.BigTextStyle().bigText("$cleanErr — Tap to open DaliHub and retry."))
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setContentIntent(tapPending)
            .build()

        notificationManager.notify(notifId, notif)
    }

    private fun createChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ongoing = NotificationChannel(
                CHANNEL_ONGOING,
                "Active Downloads",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Live progress for background APK & release downloads."
                setShowBadge(false)
            }
            val done = NotificationChannel(
                CHANNEL_DONE,
                "Download Alerts",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Alerts when a background APK download finishes or fails."
                setShowBadge(true)
            }
            notificationManager.createNotificationChannel(ongoing)
            notificationManager.createNotificationChannel(done)
        }
    }

    private fun formatBytes(bytes: Long): String {
        if (bytes <= 0L) return "0 B"
        val units = arrayOf("B", "KB", "MB", "GB")
        var v = bytes.toDouble()
        var idx = 0
        while (v >= 1024.0 && idx < units.lastIndex) {
            v /= 1024.0
            idx++
        }
        return if (v >= 10.0 || idx == 0) {
            String.format(Locale.US, "%.0f %s", v, units[idx])
        } else {
            String.format(Locale.US, "%.1f %s", v, units[idx])
        }
    }

    private fun formatEta(received: Long, total: Long, bps: Double): String {
        if (total <= 0L || received >= total || bps <= 1024.0) return ""
        val remainingSec = ((total - received) / bps).toLong()
        if (remainingSec <= 0L || remainingSec > 36000L) return ""
        return when {
            remainingSec < 60L -> " · ${remainingSec}s left"
            else -> " · ${remainingSec / 60}m ${remainingSec % 60}s left"
        }
    }

    private class NonRetryableHttpException(val statusCode: Int, message: String) : IOException(message)
}
