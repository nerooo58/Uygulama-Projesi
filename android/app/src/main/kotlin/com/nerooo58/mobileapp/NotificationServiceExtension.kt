package com.nerooo58.mobileapp

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.RingtoneManager
import android.os.Build
import android.text.SpannableString
import android.text.style.ForegroundColorSpan
import androidx.annotation.Keep
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import com.onesignal.notifications.INotificationReceivedEvent
import com.onesignal.notifications.INotificationServiceExtension
import org.json.JSONObject

@Keep
class NotificationServiceExtension : INotificationServiceExtension {

    override fun onNotificationReceived(event: INotificationReceivedEvent) {
        val context = event.context
        val notification = event.notification
        val data: JSONObject? = notification.additionalData
        val type = data?.optString("type")?.trim().orEmpty()

        NotificationBridge.ensureNotificationChannels(context)

        when (type) {
            "call" -> {
                event.preventDefault()
                if (NotificationBridge.isAppInForeground(context)) {
                    // Foreground calls are shown directly inside IncomingCallScreen.
                    return
                }
                showIncomingCallNotification(
                    context = context,
                    title = notification.title,
                    body = notification.body,
                    data = data,
                )
            }
            "dm" -> {
                event.preventDefault()
                showDirectMessageNotification(
                    context = context,
                    title = notification.title,
                    body = notification.body,
                    data = data,
                )
            }
            "server_message" -> {
                event.preventDefault()
                showServerMessageNotification(
                    context = context,
                    title = notification.title,
                    body = notification.body,
                    data = data,
                )
            }
            else -> {
                // Allow unknown future notification types to display via OneSignal defaults.
            }
        }
    }

    private fun showIncomingCallNotification(
        context: Context,
        title: String?,
        body: String?,
        data: JSONObject?,
    ) {
        val callId = data?.optString("callId")?.trim().orEmpty()
        if (callId.isEmpty()) {
            return
        }
        val callerUid = data?.optString("callerUid")?.trim().orEmpty()
        val callerName = data?.optString("callerName")?.trim().orEmpty().ifEmpty {
            title?.trim().orEmpty().ifEmpty { "Gelen Arama" }
        }
        val isVideo = data?.optBoolean("isVideo", false) ?: false
        val bodyText = body?.trim().orEmpty().ifEmpty {
            if (isVideo) "Görüntülü arama" else "Sesli arama"
        }

        val notifId = NotificationBridge.callNotificationId(callId)
        val reqBase = (notifId and 0x0FFFFFFF)

        val openIntent = NotificationBridge.buildOpenCallIntent(
            context = context,
            action = NotificationBridge.ACTION_OPEN_CALL,
            callId = callId,
            callerUid = callerUid,
            callerName = callerName,
            isVideo = isVideo,
        )
        val openPendingIntent = PendingIntent.getActivity(
            context,
            reqBase,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val acceptIntent = NotificationBridge.buildOpenCallIntent(
            context = context,
            action = NotificationBridge.ACTION_ACCEPT_CALL,
            callId = callId,
            callerUid = callerUid,
            callerName = callerName,
            isVideo = isVideo,
        )
        val acceptPendingIntent = PendingIntent.getActivity(
            context,
            reqBase + 1,
            acceptIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val declineIntent = Intent(context, NotificationActionReceiver::class.java).apply {
            action = NotificationBridge.ACTION_DECLINE_CALL
            putExtra(NotificationBridge.EXTRA_CALL_ID, callId)
            putExtra(NotificationBridge.EXTRA_NOTIFICATION_ID, notifId)
        }
        val declinePendingIntent = PendingIntent.getBroadcast(
            context,
            reqBase + 2,
            declineIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val acceptLabel = SpannableString("Aç").apply {
            setSpan(ForegroundColorSpan(0xFF22C55E.toInt()), 0, length, 0)
        }
        val declineLabel = SpannableString("Reddet").apply {
            setSpan(ForegroundColorSpan(0xFFEF4444.toInt()), 0, length, 0)
        }

        val builder = NotificationCompat.Builder(context, NotificationBridge.CALLS_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(callerName)
            .setContentText(bodyText)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(true)
            .setTimeoutAfter(45_000L)
            .setVibrate(longArrayOf(0L, 600L, 300L, 600L, 300L, 600L))
            .setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))
            .setContentIntent(openPendingIntent)
            .setFullScreenIntent(openPendingIntent, true)
            .addAction(0, acceptLabel, acceptPendingIntent)
            .addAction(0, declineLabel, declinePendingIntent)

        NotificationBridge.safeNotify(context, notifId, builder.build())
    }

    private fun showDirectMessageNotification(
        context: Context,
        title: String?,
        body: String?,
        data: JSONObject?,
    ) {
        val peerUid = data?.optString("peerUid")?.trim().orEmpty()
        val peerName = data?.optString("peerName")?.trim().orEmpty().ifEmpty {
            title?.trim().orEmpty().ifEmpty { "Yeni Mesaj" }
        }
        val resolvedTitle = title?.trim().orEmpty().ifEmpty { peerName }
        val resolvedBody = body?.trim().orEmpty().ifEmpty { "Yeni bir mesajınız var" }
        val notifId = if (peerUid.isNotEmpty()) {
            NotificationBridge.dmNotificationId(peerUid)
        } else {
            System.currentTimeMillis().toInt()
        }
        val reqBase = (notifId and 0x0FFFFFFF)

        val openIntent = NotificationBridge.buildOpenChatIntent(
            context = context,
            type = "dm",
            peerUid = peerUid,
            peerName = peerName,
        )
        val openPendingIntent = PendingIntent.getActivity(
            context,
            reqBase,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val person = Person.Builder().setName(resolvedTitle).build()
        val style = NotificationCompat.MessagingStyle(person)
            .addMessage(resolvedBody, System.currentTimeMillis(), person)

        val builder = NotificationCompat.Builder(context, NotificationBridge.MESSAGES_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(resolvedTitle)
            .setContentText(resolvedBody)
            .setStyle(style)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(true)
            .setContentIntent(openPendingIntent)

        if (peerUid.isNotEmpty()) {
            builder.addAction(
                buildInlineReplyAction(
                    context = context,
                    requestCode = reqBase + 1,
                    notifId = notifId,
                    type = "dm",
                    originalTitle = resolvedTitle,
                    originalBody = resolvedBody,
                    peerUid = peerUid,
                    peerName = peerName,
                ),
            )
        }

        NotificationBridge.safeNotify(context, notifId, builder.build())
    }

    private fun showServerMessageNotification(
        context: Context,
        title: String?,
        body: String?,
        data: JSONObject?,
    ) {
        val serverId = data?.optString("serverId")?.trim().orEmpty()
        val channelId = data?.optString("channelId")?.trim().orEmpty()
        val serverName = data?.optString("serverName")?.trim().orEmpty()
        val channelName = data?.optString("channelName")?.trim().orEmpty()

        val fallbackTitle = if (serverName.isNotEmpty() && channelName.isNotEmpty()) {
            "$serverName • #$channelName"
        } else {
            "Sunucu Mesajı"
        }
        val resolvedTitle = title?.trim().orEmpty().ifEmpty { fallbackTitle }
        val resolvedBody = body?.trim().orEmpty().ifEmpty { "Yeni kanal mesajı" }
        val notifId = if (serverId.isNotEmpty() && channelId.isNotEmpty()) {
            NotificationBridge.serverNotificationId(serverId, channelId)
        } else {
            System.currentTimeMillis().toInt()
        }
        val reqBase = (notifId and 0x0FFFFFFF)

        val openIntent = NotificationBridge.buildOpenChatIntent(
            context = context,
            type = "server_message",
            serverId = serverId,
            channelId = channelId,
            serverName = serverName,
            channelName = channelName,
        )
        val openPendingIntent = PendingIntent.getActivity(
            context,
            reqBase,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = NotificationCompat.Builder(context, NotificationBridge.MESSAGES_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(resolvedTitle)
            .setContentText(resolvedBody)
            .setStyle(NotificationCompat.BigTextStyle().bigText(resolvedBody))
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(true)
            .setContentIntent(openPendingIntent)

        if (serverId.isNotEmpty() && channelId.isNotEmpty()) {
            builder.addAction(
                buildInlineReplyAction(
                    context = context,
                    requestCode = reqBase + 1,
                    notifId = notifId,
                    type = "server_message",
                    originalTitle = resolvedTitle,
                    originalBody = resolvedBody,
                    serverId = serverId,
                    channelId = channelId,
                    serverName = serverName,
                    channelName = channelName,
                ),
            )
        }

        NotificationBridge.safeNotify(context, notifId, builder.build())
    }

    private fun buildInlineReplyAction(
        context: Context,
        requestCode: Int,
        notifId: Int,
        type: String,
        originalTitle: String,
        originalBody: String,
        peerUid: String = "",
        peerName: String = "",
        serverId: String = "",
        channelId: String = "",
        serverName: String = "",
        channelName: String = "",
    ): NotificationCompat.Action {
        val remoteInput = RemoteInput.Builder(NotificationBridge.KEY_TEXT_REPLY)
            .setLabel("Yanıt yaz...")
            .build()

        val replyIntent = Intent(context, NotificationActionReceiver::class.java).apply {
            action = NotificationBridge.ACTION_REPLY
            putExtra(NotificationBridge.EXTRA_TYPE, type)
            putExtra(NotificationBridge.EXTRA_NOTIFICATION_ID, notifId)
            putExtra(NotificationBridge.EXTRA_ORIGINAL_TITLE, originalTitle)
            putExtra(NotificationBridge.EXTRA_ORIGINAL_BODY, originalBody)
            if (peerUid.isNotEmpty()) putExtra(NotificationBridge.EXTRA_PEER_UID, peerUid)
            if (peerName.isNotEmpty()) putExtra(NotificationBridge.EXTRA_PEER_NAME, peerName)
            if (serverId.isNotEmpty()) putExtra(NotificationBridge.EXTRA_SERVER_ID, serverId)
            if (channelId.isNotEmpty()) putExtra(NotificationBridge.EXTRA_CHANNEL_ID, channelId)
            if (serverName.isNotEmpty()) putExtra(NotificationBridge.EXTRA_SERVER_NAME, serverName)
            if (channelName.isNotEmpty()) putExtra(NotificationBridge.EXTRA_CHANNEL_NAME, channelName)
        }

        // Android 12+ requires FLAG_MUTABLE on PendingIntent carrying RemoteInput.
        val mutableFlag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
        val replyPendingIntent = PendingIntent.getBroadcast(
            context,
            requestCode,
            replyIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or mutableFlag,
        )

        return NotificationCompat.Action.Builder(0, "Yanıtla", replyPendingIntent)
            .addRemoteInput(remoteInput)
            .setAllowGeneratedReplies(true)
            .build()
    }
}
