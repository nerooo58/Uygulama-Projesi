package com.nerooo58.mobileapp

import android.Manifest
import android.annotation.SuppressLint
import android.app.ActivityManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodChannel

object NotificationBridge {
    const val METHOD_CHANNEL = "com.nerooo58.mobileapp/notifications"
    const val MESSAGES_CHANNEL_ID = "enano_messages"
    const val CALLS_CHANNEL_ID = "enano_calls"
    const val KEY_TEXT_REPLY = "enano_key_text_reply"

    const val ACTION_OPEN_CHAT = "com.nerooo58.mobileapp.ACTION_OPEN_CHAT"
    const val ACTION_REPLY = "com.nerooo58.mobileapp.ACTION_REPLY"
    const val ACTION_OPEN_CALL = "com.nerooo58.mobileapp.ACTION_OPEN_CALL"
    const val ACTION_ACCEPT_CALL = "com.nerooo58.mobileapp.ACTION_ACCEPT_CALL"
    const val ACTION_DECLINE_CALL = "com.nerooo58.mobileapp.ACTION_DECLINE_CALL"

    const val EXTRA_TYPE = "enano_type"
    const val EXTRA_PEER_UID = "enano_peer_uid"
    const val EXTRA_PEER_NAME = "enano_peer_name"
    const val EXTRA_SERVER_ID = "enano_server_id"
    const val EXTRA_CHANNEL_ID = "enano_channel_id"
    const val EXTRA_SERVER_NAME = "enano_server_name"
    const val EXTRA_CHANNEL_NAME = "enano_channel_name"
    const val EXTRA_CALL_ID = "enano_call_id"
    const val EXTRA_CALLER_UID = "enano_caller_uid"
    const val EXTRA_CALLER_NAME = "enano_caller_name"
    const val EXTRA_IS_VIDEO = "enano_is_video"
    const val EXTRA_NOTIFICATION_ID = "enano_notification_id"
    const val EXTRA_ORIGINAL_TITLE = "enano_original_title"
    const val EXTRA_ORIGINAL_BODY = "enano_original_body"

    private const val PREFS_NAME = "enano_notification_prefs"
    private const val PREF_PENDING_DECLINE_CALL_ID = "pending_decline_call_id"
    private const val PREF_PENDING_DECLINE_CALL_TS = "pending_decline_call_ts"
    private const val PENDING_DECLINE_TTL_MS = 60_000L

    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var methodChannel: MethodChannel? = null

    @Volatile
    private var pendingInitialPayload: Map<String, Any?>? = null

    fun attachChannel(channel: MethodChannel) {
        methodChannel = channel
    }

    fun detachChannel() {
        methodChannel = null
    }

    fun hasActiveEngine(): Boolean = methodChannel != null

    fun dmNotificationId(peerUid: String): Int = "dm:$peerUid".hashCode()

    fun serverNotificationId(serverId: String, channelId: String): Int =
        "srv:$serverId:$channelId".hashCode()

    fun callNotificationId(callId: String): Int = "call:$callId".hashCode()

    fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return true
        }
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
    }

    fun ensureNotificationChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = context.getSystemService(NotificationManager::class.java) ?: return

        if (manager.getNotificationChannel(MESSAGES_CHANNEL_ID) == null) {
            val messagesChannel = NotificationChannel(
                MESSAGES_CHANNEL_ID,
                "Mesajlar",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Özel mesajlar ve sunucu kanal bildirimleri"
                enableVibration(true)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PRIVATE
            }
            manager.createNotificationChannel(messagesChannel)
        }

        if (manager.getNotificationChannel(CALLS_CHANNEL_ID) == null) {
            val ringtoneUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val callsChannel = NotificationChannel(
                CALLS_CHANNEL_ID,
                "Gelen Aramalar",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Tam ekran gelen sesli ve görüntülü aramalar"
                enableVibration(true)
                vibrationPattern = longArrayOf(0L, 600L, 300L, 600L, 300L, 600L)
                setSound(ringtoneUri, audioAttributes)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
            }
            manager.createNotificationChannel(callsChannel)
        }
    }

    fun isAppInForeground(context: Context): Boolean {
        val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            ?: return false
        val processes = manager.runningAppProcesses ?: return false
        val pkg = context.packageName
        for (proc in processes) {
            if (proc.processName == pkg &&
                proc.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
            ) {
                return true
            }
        }
        return false
    }

    fun cancelCallNotification(context: Context, callId: String) {
        val clean = callId.trim()
        if (clean.isEmpty()) return
        try {
            NotificationManagerCompat.from(context).cancel(callNotificationId(clean))
        } catch (_: SecurityException) {
            // Ignore permission edge cases during cancellation.
        }
    }

    @SuppressLint("MissingPermission")
    fun safeNotify(context: Context, id: Int, notification: android.app.Notification) {
        if (!hasNotificationPermission(context)) {
            return
        }
        try {
            NotificationManagerCompat.from(context).notify(id, notification)
        } catch (_: SecurityException) {
            // POST_NOTIFICATIONS may have been revoked at runtime.
        }
    }

    fun buildOpenChatIntent(
        context: Context,
        type: String,
        peerUid: String = "",
        peerName: String = "",
        serverId: String = "",
        channelId: String = "",
        serverName: String = "",
        channelName: String = "",
    ): Intent = Intent(context, MainActivity::class.java).apply {
        action = ACTION_OPEN_CHAT
        flags = Intent.FLAG_ACTIVITY_NEW_TASK or
            Intent.FLAG_ACTIVITY_SINGLE_TOP or
            Intent.FLAG_ACTIVITY_CLEAR_TOP
        putExtra(EXTRA_TYPE, type)
        if (peerUid.isNotEmpty()) putExtra(EXTRA_PEER_UID, peerUid)
        if (peerName.isNotEmpty()) putExtra(EXTRA_PEER_NAME, peerName)
        if (serverId.isNotEmpty()) putExtra(EXTRA_SERVER_ID, serverId)
        if (channelId.isNotEmpty()) putExtra(EXTRA_CHANNEL_ID, channelId)
        if (serverName.isNotEmpty()) putExtra(EXTRA_SERVER_NAME, serverName)
        if (channelName.isNotEmpty()) putExtra(EXTRA_CHANNEL_NAME, channelName)
    }

    fun buildOpenCallIntent(
        context: Context,
        action: String,
        callId: String,
        callerUid: String,
        callerName: String,
        isVideo: Boolean,
    ): Intent = Intent(context, MainActivity::class.java).apply {
        this.action = action
        flags = Intent.FLAG_ACTIVITY_NEW_TASK or
            Intent.FLAG_ACTIVITY_SINGLE_TOP or
            Intent.FLAG_ACTIVITY_CLEAR_TOP
        putExtra(EXTRA_TYPE, "call")
        putExtra(EXTRA_CALL_ID, callId)
        putExtra(EXTRA_CALLER_UID, callerUid)
        putExtra(EXTRA_CALLER_NAME, callerName)
        putExtra(EXTRA_IS_VIDEO, isVideo)
    }

    fun isCallLaunchIntent(intent: Intent?): Boolean {
        val action = intent?.action ?: return false
        return action == ACTION_OPEN_CALL || action == ACTION_ACCEPT_CALL
    }

    fun handleIntent(context: Context, intent: Intent?) {
        val payload = extractPayloadFromIntent(intent) ?: return
        val callId = (payload["callId"] as? String)?.trim().orEmpty()
        if (callId.isNotEmpty()) {
            cancelCallNotification(context, callId)
        }
        val activeChannel = methodChannel
        if (activeChannel != null) {
            mainHandler.post {
                methodChannel?.invokeMethod("onNotificationAction", payload)
            }
        } else {
            pendingInitialPayload = payload
        }
    }

    fun consumeInitialAction(context: Context): Map<String, Any?>? {
        val direct = pendingInitialPayload
        if (direct != null) {
            pendingInitialPayload = null
            return direct
        }
        return consumePendingDeclineCall(context)
    }

    fun savePendingDeclineCall(context: Context, callId: String) {
        val clean = callId.trim()
        if (clean.isEmpty()) return
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(PREF_PENDING_DECLINE_CALL_ID, clean)
            .putLong(PREF_PENDING_DECLINE_CALL_TS, System.currentTimeMillis())
            .apply()
    }

    private fun consumePendingDeclineCall(context: Context): Map<String, Any?>? {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val callId = prefs.getString(PREF_PENDING_DECLINE_CALL_ID, null)?.trim().orEmpty()
        val ts = prefs.getLong(PREF_PENDING_DECLINE_CALL_TS, 0L)
        if (callId.isEmpty()) {
            return null
        }
        prefs.edit()
            .remove(PREF_PENDING_DECLINE_CALL_ID)
            .remove(PREF_PENDING_DECLINE_CALL_TS)
            .apply()
        if (System.currentTimeMillis() - ts > PENDING_DECLINE_TTL_MS) {
            return null
        }
        return mapOf(
            "type" to "call",
            "action" to "decline",
            "callId" to callId,
        )
    }

    fun sendInlineReply(
        args: Map<String, Any?>,
        onComplete: (Boolean, String?) -> Unit,
    ) {
        val activeChannel = methodChannel
        if (activeChannel == null) {
            onComplete(false, "APP_CLOSED")
            return
        }
        mainHandler.post {
            val channelNow = methodChannel
            if (channelNow == null) {
                onComplete(false, "APP_CLOSED")
                return@post
            }
            channelNow.invokeMethod(
                "sendInlineReply",
                args,
                object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        onComplete(true, null)
                    }

                    override fun error(
                        errorCode: String,
                        errorMessage: String?,
                        errorDetails: Any?,
                    ) {
                        onComplete(false, errorMessage ?: errorCode)
                    }

                    override fun notImplemented() {
                        onComplete(false, "NOT_IMPLEMENTED")
                    }
                },
            )
        }
    }

    fun declineCallViaEngine(callId: String): Boolean {
        val clean = callId.trim()
        val activeChannel = methodChannel
        if (clean.isEmpty() || activeChannel == null) {
            return false
        }
        mainHandler.post {
            methodChannel?.invokeMethod(
                "declineCall",
                mapOf("callId" to clean),
            )
        }
        return true
    }

    private fun extractPayloadFromIntent(intent: Intent?): Map<String, Any?>? {
        if (intent == null) return null
        val type = intent.getStringExtra(EXTRA_TYPE)?.trim().orEmpty()
        if (type.isEmpty()) return null

        val callAction = when (intent.action) {
            ACTION_ACCEPT_CALL -> "accept"
            ACTION_DECLINE_CALL -> "decline"
            else -> "open"
        }

        return when (type) {
            "dm" -> {
                val peerUid = intent.getStringExtra(EXTRA_PEER_UID)?.trim().orEmpty()
                if (peerUid.isEmpty()) return null
                mapOf(
                    "type" to "dm",
                    "peerUid" to peerUid,
                    "peerName" to intent.getStringExtra(EXTRA_PEER_NAME)?.trim().orEmpty(),
                )
            }
            "server_message" -> {
                val serverId = intent.getStringExtra(EXTRA_SERVER_ID)?.trim().orEmpty()
                val channelId = intent.getStringExtra(EXTRA_CHANNEL_ID)?.trim().orEmpty()
                if (serverId.isEmpty() || channelId.isEmpty()) return null
                mapOf(
                    "type" to "server_message",
                    "serverId" to serverId,
                    "channelId" to channelId,
                    "serverName" to intent.getStringExtra(EXTRA_SERVER_NAME)?.trim().orEmpty(),
                    "channelName" to intent.getStringExtra(EXTRA_CHANNEL_NAME)?.trim().orEmpty(),
                )
            }
            "call" -> {
                val callId = intent.getStringExtra(EXTRA_CALL_ID)?.trim().orEmpty()
                if (callId.isEmpty()) return null
                mapOf(
                    "type" to "call",
                    "action" to callAction,
                    "callId" to callId,
                    "callerUid" to intent.getStringExtra(EXTRA_CALLER_UID)?.trim().orEmpty(),
                    "callerName" to intent.getStringExtra(EXTRA_CALLER_NAME)?.trim().orEmpty(),
                    "isVideo" to intent.getBooleanExtra(EXTRA_IS_VIDEO, false),
                )
            }
            else -> null
        }
    }
}
