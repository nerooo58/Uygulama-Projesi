package com.nerooo58.mobileapp

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.RemoteInput
import java.util.concurrent.atomic.AtomicBoolean

class NotificationActionReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            NotificationBridge.ACTION_DECLINE_CALL -> handleDeclineCall(context, intent)
            NotificationBridge.ACTION_REPLY -> handleInlineReply(context, intent)
        }
    }

    private fun handleDeclineCall(context: Context, intent: Intent) {
        val callId = intent.getStringExtra(NotificationBridge.EXTRA_CALL_ID)?.trim().orEmpty()
        val notifId = intent.getIntExtra(
            NotificationBridge.EXTRA_NOTIFICATION_ID,
            if (callId.isNotEmpty()) NotificationBridge.callNotificationId(callId) else 0,
        )
        if (notifId != 0) {
            NotificationBridge.cancelCallNotification(context, callId)
        }
        if (callId.isNotEmpty()) {
            val dispatched = NotificationBridge.declineCallViaEngine(callId)
            if (!dispatched) {
                NotificationBridge.savePendingDeclineCall(context, callId)
            }
        }
    }

    private fun handleInlineReply(context: Context, intent: Intent) {
        val replyText = RemoteInput.getResultsFromIntent(intent)
            ?.getCharSequence(NotificationBridge.KEY_TEXT_REPLY)
            ?.toString()
            ?.trim()
            .orEmpty()

        val type = intent.getStringExtra(NotificationBridge.EXTRA_TYPE)?.trim().orEmpty()
        val peerUid = intent.getStringExtra(NotificationBridge.EXTRA_PEER_UID)?.trim().orEmpty()
        val peerName = intent.getStringExtra(NotificationBridge.EXTRA_PEER_NAME)?.trim().orEmpty()
        val serverId = intent.getStringExtra(NotificationBridge.EXTRA_SERVER_ID)?.trim().orEmpty()
        val channelId = intent.getStringExtra(NotificationBridge.EXTRA_CHANNEL_ID)?.trim().orEmpty()
        val serverName = intent.getStringExtra(NotificationBridge.EXTRA_SERVER_NAME)?.trim().orEmpty()
        val channelName = intent.getStringExtra(NotificationBridge.EXTRA_CHANNEL_NAME)?.trim().orEmpty()
        val originalTitle = intent.getStringExtra(NotificationBridge.EXTRA_ORIGINAL_TITLE)
            ?.trim()
            .orEmpty()
            .ifEmpty { "ENANO" }
        val notifId = intent.getIntExtra(
            NotificationBridge.EXTRA_NOTIFICATION_ID,
            System.currentTimeMillis().toInt(),
        )

        val openPendingIntent = PendingIntent.getActivity(
            context,
            (notifId and 0x0FFFFFFF),
            NotificationBridge.buildOpenChatIntent(
                context = context,
                type = type,
                peerUid = peerUid,
                peerName = peerName,
                serverId = serverId,
                channelId = channelId,
                serverName = serverName,
                channelName = channelName,
            ),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        if (replyText.isEmpty()) {
            updateReplyStatusNotification(
                context = context,
                notifId = notifId,
                title = originalTitle,
                text = "Boş yanıt gönderilemedi.",
                openPendingIntent = openPendingIntent,
                timeoutMs = 2_500L,
            )
            return
        }

        if (!NotificationBridge.hasActiveEngine()) {
            // App process was completely closed: we never embed Firebase credentials
            // in the APK, so update the notification cleanly instead of hanging.
            updateReplyStatusNotification(
                context = context,
                notifId = notifId,
                title = originalTitle,
                text = "Uygulama kapalıyken yanıt için dokunup sohbeti açın.",
                openPendingIntent = openPendingIntent,
                timeoutMs = null,
            )
            return
        }

        val pendingResult = goAsync()
        val finished = AtomicBoolean(false)
        val timeoutHandler = Handler(Looper.getMainLooper())
        val timeoutRunnable = Runnable {
            if (finished.compareAndSet(false, true)) {
                updateReplyStatusNotification(
                    context = context,
                    notifId = notifId,
                    title = originalTitle,
                    text = "Yanıt zaman aşımına uğradı. Dokunup sohbeti açın.",
                    openPendingIntent = openPendingIntent,
                    timeoutMs = null,
                )
                pendingResult.finish()
            }
        }
        timeoutHandler.postDelayed(timeoutRunnable, 8_500L)

        val args = mapOf(
            "type" to type,
            "text" to replyText,
            "peerUid" to peerUid,
            "peerName" to peerName,
            "serverId" to serverId,
            "channelId" to channelId,
            "serverName" to serverName,
            "channelName" to channelName,
        )

        NotificationBridge.sendInlineReply(args) { success, error ->
            timeoutHandler.removeCallbacks(timeoutRunnable)
            if (finished.compareAndSet(false, true)) {
                val statusText = when {
                    success -> "Yanıt gönderildi: $replyText"
                    error == "APP_CLOSED" -> "Uygulama kapalıyken yanıt için dokunup sohbeti açın."
                    else -> "Yanıt gönderilemedi. Dokunup tekrar deneyin."
                }
                updateReplyStatusNotification(
                    context = context,
                    notifId = notifId,
                    title = originalTitle,
                    text = statusText,
                    openPendingIntent = openPendingIntent,
                    timeoutMs = if (success) 3_000L else null,
                )
                pendingResult.finish()
            }
        }
    }

    private fun updateReplyStatusNotification(
        context: Context,
        notifId: Int,
        title: String,
        text: String,
        openPendingIntent: PendingIntent,
        timeoutMs: Long?,
    ) {
        NotificationBridge.ensureNotificationChannels(context)
        val builder = NotificationCompat.Builder(context, NotificationBridge.MESSAGES_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setAutoCancel(true)
            .setContentIntent(openPendingIntent)
        if (timeoutMs != null) {
            builder.setTimeoutAfter(timeoutMs)
        }
        NotificationBridge.safeNotify(context, notifId, builder.build())
    }
}
