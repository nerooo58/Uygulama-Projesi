package com.nerooo58.mobileapp

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.nerooo58.mobileapp/package_installer"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        NotificationBridge.ensureNotificationChannels(this)
        applyLockScreenFlagsIfCall(intent)
        NotificationBridge.handleIntent(this, intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        applyLockScreenFlagsIfCall(intent)
        NotificationBridge.handleIntent(this, intent)
    }

    private fun applyLockScreenFlagsIfCall(intent: Intent?) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1 &&
            NotificationBridge.isCallLaunchIntent(intent)
        ) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canInstallPackages" -> {
                        result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())
                    }
                    "openUnknownSourcesSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName"),
                            )
                            startActivity(intent)
                        }
                        result.success(true)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("BAD_PATH", "APK path is missing", null)
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val apk = File(path)
                            if (!apk.isFile) {
                                result.error("APK_MISSING", "Verified APK file is missing", null)
                                return@setMethodCallHandler
                            }
                            val apkUri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                apk,
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(apkUri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(installIntent)
                            result.success(true)
                        } catch (exception: Exception) {
                            result.error("INSTALLER_ERROR", exception.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, screenShareChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startMediaProjectionService" -> {
                        try {
                            val intent = Intent(this, MediaProjectionService::class.java)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                startForegroundService(intent)
                            } else {
                                startService(intent)
                            }
                            result.success(true)
                        } catch (securityException: SecurityException) {
                            result.error(
                                "PROJECTION_PERMISSION_DENIED",
                                securityException.message ?: "Ekran paylaşımı ön plan servisi izni verilmedi.",
                                null,
                            )
                        } catch (exception: Exception) {
                            result.error(
                                "PROJECTION_SERVICE_ERROR",
                                exception.message ?: "Ekran paylaşımı servisi başlatılamadı.",
                                null,
                            )
                        }
                    }
                    "stopMediaProjectionService" -> {
                        try {
                            val intent = Intent(this, MediaProjectionService::class.java)
                            stopService(intent)
                            result.success(true)
                        } catch (exception: Exception) {
                            result.error(
                                "PROJECTION_STOP_ERROR",
                                exception.message ?: "Ekran paylaşımı servisi durdurulamadı.",
                                null,
                            )
                        }
                    }
                    "getLastMediaProjectionError" -> {
                        result.success(MediaProjectionService.lastStartupError)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, externalLinksChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openExternalUrl" -> {
                        val rawUrl = call.argument<String>("url")?.trim()
                        if (rawUrl.isNullOrEmpty()) {
                            result.error("INVALID_URL", "Bağlantı adresi boş.", null)
                            return@setMethodCallHandler
                        }
                        val parsed = try {
                            Uri.parse(rawUrl)
                        } catch (exception: Exception) {
                            result.error("INVALID_URL", exception.message ?: "Geçersiz bağlantı.", null)
                            return@setMethodCallHandler
                        }
                        val scheme = parsed.scheme?.lowercase()
                        if ((scheme != "http" && scheme != "https") || parsed.host.isNullOrBlank()) {
                            result.error(
                                "UNSUPPORTED_SCHEME",
                                "Yalnızca http:// ve https:// bağlantıları açılabilir.",
                                null,
                            )
                            return@setMethodCallHandler
                        }
                        try {
                            val browserIntent = Intent(Intent.ACTION_VIEW, parsed).apply {
                                addCategory(Intent.CATEGORY_BROWSABLE)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(browserIntent)
                            result.success(true)
                        } catch (_: ActivityNotFoundException) {
                            result.error(
                                "NO_BROWSER_APP",
                                "Bu bağlantıyı açabilecek bir tarayıcı bulunamadı.",
                                null,
                            )
                        } catch (securityException: SecurityException) {
                            result.error(
                                "BROWSER_SECURITY_ERROR",
                                securityException.message ?: "Tarayıcı başlatma izni reddedildi.",
                                null,
                            )
                        } catch (exception: Exception) {
                            result.error(
                                "OPEN_URL_FAILED",
                                exception.message ?: "Bağlantı harici tarayıcıda açılamadı.",
                                null,
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        val notificationsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NotificationBridge.METHOD_CHANNEL,
        )
        notificationsChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialNotificationAction" -> {
                    result.success(NotificationBridge.consumeInitialAction(this))
                }
                "cancelCallNotification" -> {
                    val callId = call.argument<String>("callId")?.trim().orEmpty()
                    if (callId.isNotEmpty()) {
                        NotificationBridge.cancelCallNotification(this, callId)
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        NotificationBridge.attachChannel(notificationsChannel)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        NotificationBridge.detachChannel()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        private const val screenShareChannelName = "com.nerooo58.mobileapp/screen_share"
        private const val externalLinksChannelName = "com.nerooo58.mobileapp/external_links"
    }
}
