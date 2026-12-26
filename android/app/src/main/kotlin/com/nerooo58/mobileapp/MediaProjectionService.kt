package com.nerooo58.mobileapp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat

class MediaProjectionService : Service() {
    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStartupError = null
        val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("ENANO")
            .setContentText("Ekran paylaşımı aktif.")
            .setSmallIcon(R.mipmap.ic_launcher)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (securityException: SecurityException) {
            lastStartupError = securityException.message ?: "Ekran paylaşımı ön plan servisi izni reddedildi."
            Log.e(TAG, "MediaProjection foreground security error", securityException)
            stopSelf()
            return START_NOT_STICKY
        } catch (runtimeException: RuntimeException) {
            lastStartupError = runtimeException.message ?: "Ekran paylaşımı servisi başlatılamadı."
            Log.e(TAG, "MediaProjection foreground runtime error", runtimeException)
            stopSelf()
            return START_NOT_STICKY
        }

        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Ekran Paylaşımı",
                NotificationManager.IMPORTANCE_LOW,
            )
            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }

    companion object {
        private const val TAG = "MediaProjectionSvc"
        private const val CHANNEL_ID = "enano_screen_share_channel"
        private const val NOTIFICATION_ID = 1401
        @Volatile
        var lastStartupError: String? = null
    }
}
