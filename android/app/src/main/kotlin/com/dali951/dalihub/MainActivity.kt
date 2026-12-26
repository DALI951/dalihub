package com.dali951.dalihub

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL = "com.dali951.dalihub/platform"
        private const val DOWNLOAD_EVENTS_CHANNEL = "com.dali951.dalihub/download_events"
        private const val NOTIF_CHANNEL_ID = "dalihub_radar"
        private const val REQ_POST_NOTIFICATIONS = 9051
    }

    private var pendingNotifResult: MethodChannel.Result? = null
    private var pendingIntentToProcess: Intent? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        DownloadManagerBridge.ensureLoaded(applicationContext)
        pendingIntentToProcess = intent
    }

    override fun onResume() {
        super.onResume()
        DownloadManagerBridge.isAppInForeground = true
        val toHandle = pendingIntentToProcess
        if (toHandle != null) {
            pendingIntentToProcess = null
            handleNotificationIntent(toHandle)
        }
    }

    override fun onPause() {
        DownloadManagerBridge.isAppInForeground = false
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleNotificationIntent(intent)
    }

    private fun handleNotificationIntent(intent: Intent) {
        val apkPath = intent.getStringExtra(DownloadForegroundService.EXTRA_INSTALL_APK_PATH)
        val installKey = intent.getStringExtra(DownloadForegroundService.EXTRA_INSTALL_KEY)
        val openDownloads = intent.getBooleanExtra(DownloadForegroundService.EXTRA_OPEN_DOWNLOADS_TAB, false)

        if (!apkPath.isNullOrBlank()) {
            intent.removeExtra(DownloadForegroundService.EXTRA_INSTALL_APK_PATH)
            intent.removeExtra(DownloadForegroundService.EXTRA_INSTALL_KEY)
            DownloadManagerBridge.markInstallHandled(applicationContext, installKey ?: apkPath)
            DownloadManagerBridge.emit(
                mapOf(
                    "type" to "open_downloads",
                    "installPath" to apkPath,
                ),
            )
            try {
                installApk(apkPath)
            } catch (_: Exception) {
            }
            return
        }

        if (openDownloads) {
            intent.removeExtra(DownloadForegroundService.EXTRA_OPEN_DOWNLOADS_TAB)
            DownloadManagerBridge.emit(mapOf("type" to "open_downloads"))
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, DOWNLOAD_EVENTS_CHANNEL)
            .setStreamHandler(
                object : EventChannel.StreamHandler {
                    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                        DownloadManagerBridge.eventSink = if (events == null) {
                            null
                        } else {
                            { payload -> events.success(payload) }
                        }
                    }

                    override fun onCancel(arguments: Any?) {
                        DownloadManagerBridge.eventSink = null
                    }
                },
            )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("BAD_ARGS", "Missing APK path", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val status = installApk(path)
                            if (status == "launched") {
                                DownloadManagerBridge.markInstallHandled(applicationContext, path)
                            }
                            result.success(status)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERR", e.message, null)
                        }
                    }

                    "openFile" -> {
                        val path = call.argument<String>("path")
                        val mime = call.argument<String>("mime") ?: "*/*"
                        if (path.isNullOrBlank()) {
                            result.error("BAD_ARGS", "Missing file path", null)
                            return@setMethodCallHandler
                        }
                        try {
                            openFile(path, mime)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_ERR", e.message, null)
                        }
                    }

                    "setSecureFlag" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                        }
                        result.success(true)
                    }

                    "showNotification" -> {
                        val title = call.argument<String>("title") ?: "DaliHub Radar"
                        val body = call.argument<String>("body") ?: ""
                        val id = call.argument<Int>("id") ?: 1001
                        try {
                            showNotification(title, body, id)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "canInstallPackages" -> {
                        val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(ok)
                    }

                    "areNotificationsEnabled" -> {
                        result.success(areNotificationsEnabled())
                    }

                    "requestNotificationPermission" -> {
                        requestNotificationPermission(result)
                    }

                    "openNotificationSettings" -> {
                        try {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                }
                            } else {
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                            }
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "openInstallPermissionSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "startBackgroundDownload" -> {
                        val key = call.argument<String>("key")
                        val url = call.argument<String>("url")
                        val destPath = call.argument<String>("destPath")
                        if (key.isNullOrBlank() || url.isNullOrBlank() || destPath.isNullOrBlank()) {
                            result.error("BAD_ARGS", "Missing key, url, or destPath", null)
                            return@setMethodCallHandler
                        }
                        val token = call.argument<String>("token")
                        if (!token.isNullOrBlank()) {
                            DownloadManagerBridge.pendingAuthTokens[key] = token
                        }
                        val serviceIntent = Intent(this, DownloadForegroundService::class.java).apply {
                            action = DownloadForegroundService.ACTION_ENQUEUE
                            putExtra(DownloadForegroundService.EXTRA_KEY, key)
                            putExtra(DownloadForegroundService.EXTRA_REPO_NAME, call.argument<String>("repoName") ?: "")
                            putExtra(DownloadForegroundService.EXTRA_APP_TITLE, call.argument<String>("appTitle") ?: "")
                            putExtra(DownloadForegroundService.EXTRA_TAG_NAME, call.argument<String>("tagName") ?: "")
                            putExtra(DownloadForegroundService.EXTRA_ASSET_NAME, call.argument<String>("assetName") ?: "")
                            putExtra(DownloadForegroundService.EXTRA_DEST_PATH, destPath)
                            putExtra(DownloadForegroundService.EXTRA_URL, url)
                            putExtra(
                                DownloadForegroundService.EXTRA_TOTAL_BYTES,
                                (call.argument<Number>("totalBytes")?.toLong()) ?: 0L,
                            )
                            putExtra(DownloadForegroundService.EXTRA_IS_PRIVATE, call.argument<Boolean>("isPrivate") ?: false)
                            putExtra(DownloadForegroundService.EXTRA_IS_SELF_UPDATE, call.argument<Boolean>("isSelfUpdate") ?: false)
                            putExtra(DownloadForegroundService.EXTRA_AUTO_INSTALL, call.argument<Boolean>("autoInstall") ?: true)
                            putExtra(DownloadForegroundService.EXTRA_USER_AGENT, call.argument<String>("userAgent") ?: "DaliHub/1.1.0 (DALI951)")
                        }
                        try {
                            ContextCompat.startForegroundService(applicationContext, serviceIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            DownloadManagerBridge.pendingAuthTokens.remove(key)
                            result.error("BG_DL_ERR", e.message, null)
                        }
                    }

                    "cancelBackgroundDownload" -> {
                        val key = call.argument<String>("key")
                        val cancelIntent = Intent(this, DownloadForegroundService::class.java).apply {
                            action = if (key.isNullOrBlank()) {
                                DownloadForegroundService.ACTION_CANCEL_ALL
                            } else {
                                DownloadForegroundService.ACTION_CANCEL
                            }
                            if (!key.isNullOrBlank()) {
                                putExtra(DownloadForegroundService.EXTRA_KEY, key)
                            }
                        }
                        try {
                            startService(cancelIntent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "getBackgroundDownloads" -> {
                        result.success(DownloadManagerBridge.snapshotList(applicationContext))
                    }

                    "clearBackgroundDownloadRecord" -> {
                        val key = call.argument<String>("key")
                        if (!key.isNullOrBlank()) {
                            DownloadManagerBridge.removeRecord(applicationContext, key)
                        }
                        result.success(true)
                    }

                    "inspectApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        result.success(inspectApk(path))
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun areNotificationsEnabled(): Boolean {
        val mgrEnabled = NotificationManagerCompat.from(this).areNotificationsEnabled()
        if (!mgrEnabled) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(NotificationManagerCompat.from(this).areNotificationsEnabled())
            return
        }
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        pendingNotifResult?.success(false)
        pendingNotifResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQ_POST_NOTIFICATIONS,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotifResult?.success(granted)
            pendingNotifResult = null
        }
    }

    private fun inspectApk(path: String): Map<String, Any?>? {
        val file = File(path)
        if (!file.exists()) return null
        return try {
            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageArchiveInfo(
                    file.absolutePath,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageArchiveInfo(file.absolutePath, 0)
            } ?: return null

            val apkVersionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pkgInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pkgInfo.versionCode.toLong()
            }

            mapOf(
                "packageName" to pkgInfo.packageName,
                "versionName" to (pkgInfo.versionName ?: ""),
                "versionCode" to apkVersionCode,
                "sizeBytes" to file.length(),
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun installApk(path: String): String {
        val file = File(path)
        if (!file.exists()) {
            throw IllegalStateException("APK file not found: $path")
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            return "permission_required"
        }

        val uri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            file,
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        return "launched"
    }

    private fun openFile(path: String, mime: String) {
        val file = File(path)
        if (!file.exists()) throw IllegalStateException("File not found")
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mime)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(Intent.createChooser(intent, "Open with"))
    }

    private fun showNotification(title: String, body: String, id: Int) {
        val mgr = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(
                NOTIF_CHANNEL_ID,
                "Release Radar",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "Alerts when DaliHub detects new GitHub apps or releases."
            }
            mgr.createNotificationChannel(ch)
        }
        val notif = NotificationCompat.Builder(this, NOTIF_CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_dalihub)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .build()
        mgr.notify(id, notif)
    }
}
