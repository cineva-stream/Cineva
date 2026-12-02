package com.cinevagroup.cinevastream

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.IBinder
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.media.app.NotificationCompat.MediaStyle
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * Native Android Foreground Service providing a default music-style MediaStyle notification
 * (with album art thumbnail, title, channel name, and Rewind / Play-Pause / Forward / Stop controls)
 * whenever the user plays a YouTube video in the background.
 */
class YouTubeMediaPlaybackService : Service() {

    companion object {
        private const val TAG = "CinevaYTMediaNotif"
        const val CHANNEL_ID = "cineva_youtube_playback"
        const val NOTIFICATION_ID = 4201

        const val ACTION_SHOW_OR_UPDATE = "com.cinevagroup.cinevastream.YT_MEDIA_SHOW"
        const val ACTION_DISMISS = "com.cinevagroup.cinevastream.YT_MEDIA_DISMISS"
        const val ACTION_PLAY_PAUSE = "com.cinevagroup.cinevastream.YT_MEDIA_PLAY_PAUSE"
        const val ACTION_REWIND_10 = "com.cinevagroup.cinevastream.YT_MEDIA_REWIND_10"
        const val ACTION_FORWARD_10 = "com.cinevagroup.cinevastream.YT_MEDIA_FORWARD_10"
        const val ACTION_STOP = "com.cinevagroup.cinevastream.YT_MEDIA_STOP"

        const val EXTRA_TITLE = "title"
        const val EXTRA_CHANNEL_NAME = "channelName"
        const val EXTRA_THUMBNAIL_URL = "thumbnailUrl"
        const val EXTRA_IS_PLAYING = "isPlaying"
        const val EXTRA_POSITION_MS = "positionMs"
        const val EXTRA_DURATION_MS = "durationMs"

        @Volatile
        var actionListener: ((String) -> Unit)? = null

        fun startOrUpdate(
            context: Context,
            title: String,
            channelName: String,
            thumbnailUrl: String?,
            isPlaying: Boolean,
            positionMs: Long,
            durationMs: Long,
        ) {
            val intent = Intent(context, YouTubeMediaPlaybackService::class.java).apply {
                action = ACTION_SHOW_OR_UPDATE
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_CHANNEL_NAME, channelName)
                putExtra(EXTRA_THUMBNAIL_URL, thumbnailUrl ?: "")
                putExtra(EXTRA_IS_PLAYING, isPlaying)
                putExtra(EXTRA_POSITION_MS, positionMs)
                putExtra(EXTRA_DURATION_MS, durationMs)
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (t: Throwable) {
                Log.w(TAG, "startForegroundService fallback: ${t.message}")
                try {
                    context.startService(intent)
                } catch (inner: Throwable) {
                    Log.w(TAG, "Unable to start media service: ${inner.message}")
                }
            }
        }

        fun dismiss(context: Context) {
            try {
                val intent = Intent(context, YouTubeMediaPlaybackService::class.java).apply {
                    action = ACTION_DISMISS
                }
                context.stopService(intent)
                NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
            } catch (t: Throwable) {
                Log.w(TAG, "Dismiss error: ${t.message}")
            }
        }
    }

    private var mediaSession: MediaSessionCompat? = null
    private var currentTitle: String = "YouTube"
    private var currentChannelName: String = "Cineva"
    private var currentThumbnailUrl: String = ""
    private var currentIsPlaying: Boolean = true
    private var currentPositionMs: Long = 0L
    private var currentDurationMs: Long = 0L
    private var cachedBitmapUrl: String = ""
    private var cachedBitmap: Bitmap? = null

    override fun onCreate() {
        super.onCreate()
        ensureNotificationChannel()
        initMediaSession()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            val existing = nm?.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "YouTube Background Playback",
                    NotificationManager.IMPORTANCE_LOW
                ).apply {
                    description = "Media playback controls when playing YouTube videos in the background"
                    setShowBadge(false)
                    setSound(null, null)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
                nm?.createNotificationChannel(channel)
            }
        }
    }

    private fun initMediaSession() {
        mediaSession = MediaSessionCompat(this, "CinevaYouTubeMediaSession").apply {
            setCallback(object : MediaSessionCompat.Callback() {
                override fun onPlay() {
                    actionListener?.invoke("play")
                }

                override fun onPause() {
                    actionListener?.invoke("pause")
                }

                override fun onRewind() {
                    actionListener?.invoke("rewind10")
                }

                override fun onFastForward() {
                    actionListener?.invoke("forward10")
                }

                override fun onStop() {
                    actionListener?.invoke("stop")
                    stopForegroundAndSelf()
                }
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_SHOW_OR_UPDATE -> {
                currentTitle = intent.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }
                    ?: "YouTube"
                currentChannelName = intent.getStringExtra(EXTRA_CHANNEL_NAME)?.takeIf { it.isNotBlank() }
                    ?: "YouTube"
                val newThumb = intent.getStringExtra(EXTRA_THUMBNAIL_URL) ?: ""
                currentIsPlaying = intent.getBooleanExtra(EXTRA_IS_PLAYING, true)
                currentPositionMs = intent.getLongExtra(EXTRA_POSITION_MS, 0L)
                currentDurationMs = intent.getLongExtra(EXTRA_DURATION_MS, 0L)

                if (newThumb != currentThumbnailUrl) {
                    currentThumbnailUrl = newThumb
                    if (newThumb.isNotEmpty() && newThumb != cachedBitmapUrl) {
                        fetchArtworkAsync(newThumb)
                    }
                }

                updateMediaSessionMetadataAndState()
                val notification = buildMediaNotification()
                promoteToForeground(notification)
            }

            ACTION_PLAY_PAUSE -> {
                actionListener?.invoke("togglePlayPause")
                currentIsPlaying = !currentIsPlaying
                updateMediaSessionMetadataAndState()
                promoteToForeground(buildMediaNotification())
            }

            ACTION_REWIND_10 -> {
                actionListener?.invoke("rewind10")
            }

            ACTION_FORWARD_10 -> {
                actionListener?.invoke("forward10")
            }

            ACTION_STOP -> {
                actionListener?.invoke("stop")
                stopForegroundAndSelf()
            }

            ACTION_DISMISS -> {
                stopForegroundAndSelf()
            }
        }
        return START_NOT_STICKY
    }

    private fun fetchArtworkAsync(urlStr: String) {
        thread(isDaemon = true) {
            try {
                val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 5000
                    readTimeout = 5000
                    instanceFollowRedirects = true
                }
                conn.inputStream.use { stream ->
                    val bmp = BitmapFactory.decodeStream(stream)
                    if (bmp != null && urlStr == currentThumbnailUrl) {
                        cachedBitmapUrl = urlStr
                        cachedBitmap = bmp
                        updateMediaSessionMetadataAndState()
                        try {
                            NotificationManagerCompat.from(this@YouTubeMediaPlaybackService)
                                .notify(NOTIFICATION_ID, buildMediaNotification())
                        } catch (_: Throwable) {}
                    }
                }
                conn.disconnect()
            } catch (t: Throwable) {
                Log.w(TAG, "Artwork fetch skipped: ${t.message}")
            }
        }
    }

    private fun updateMediaSessionMetadataAndState() {
        val session = mediaSession ?: return
        val metadataBuilder = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, currentChannelName)
            .putLong(MediaMetadataCompat.METADATA_KEY_DURATION, currentDurationMs)
        if (cachedBitmap != null && cachedBitmapUrl == currentThumbnailUrl) {
            metadataBuilder.putBitmap(MediaMetadataCompat.METADATA_KEY_ALBUM_ART, cachedBitmap)
        }
        session.setMetadata(metadataBuilder.build())

        val stateCode = if (currentIsPlaying) {
            PlaybackStateCompat.STATE_PLAYING
        } else {
            PlaybackStateCompat.STATE_PAUSED
        }
        val playbackState = PlaybackStateCompat.Builder()
            .setActions(
                PlaybackStateCompat.ACTION_PLAY or
                    PlaybackStateCompat.ACTION_PAUSE or
                    PlaybackStateCompat.ACTION_PLAY_PAUSE or
                    PlaybackStateCompat.ACTION_REWIND or
                    PlaybackStateCompat.ACTION_FAST_FORWARD or
                    PlaybackStateCompat.ACTION_STOP
            )
            .setState(stateCode, currentPositionMs, if (currentIsPlaying) 1.0f else 0.0f)
            .build()
        session.setPlaybackState(playbackState)
    }

    private fun buildMediaNotification(): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val rewindAction = NotificationCompat.Action(
            android.R.drawable.ic_media_rew,
            "Rewind 10s",
            servicePendingIntent(ACTION_REWIND_10, 1)
        )
        val playPauseAction = NotificationCompat.Action(
            if (currentIsPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
            if (currentIsPlaying) "Pause" else "Play",
            servicePendingIntent(ACTION_PLAY_PAUSE, 2)
        )
        val forwardAction = NotificationCompat.Action(
            android.R.drawable.ic_media_ff,
            "Forward 10s",
            servicePendingIntent(ACTION_FORWARD_10, 3)
        )
        val stopAction = NotificationCompat.Action(
            android.R.drawable.ic_menu_close_clear_cancel,
            "Close",
            servicePendingIntent(ACTION_STOP, 4)
        )

        val style = MediaStyle()
            .setMediaSession(mediaSession?.sessionToken)
            .setShowActionsInCompactView(0, 1, 2)

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(currentTitle)
            .setContentText(currentChannelName)
            .setSubText("YouTube")
            .setContentIntent(contentPendingIntent)
            .setDeleteIntent(servicePendingIntent(ACTION_STOP, 5))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setOngoing(currentIsPlaying)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setStyle(style)
            .addAction(rewindAction)
            .addAction(playPauseAction)
            .addAction(forwardAction)
            .addAction(stopAction)

        if (cachedBitmap != null && cachedBitmapUrl == currentThumbnailUrl) {
            builder.setLargeIcon(cachedBitmap)
        }

        return builder.build()
    }

    private fun servicePendingIntent(actionName: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, YouTubeMediaPlaybackService::class.java).apply {
            action = actionName
        }
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun promoteToForeground(notification: Notification) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (t: Throwable) {
            Log.w(TAG, "startForeground fallback to notify: ${t.message}")
            try {
                NotificationManagerCompat.from(this).notify(NOTIFICATION_ID, notification)
            } catch (_: Throwable) {}
        }
    }

    private fun stopForegroundAndSelf() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {}
        try {
            NotificationManagerCompat.from(this).cancel(NOTIFICATION_ID)
        } catch (_: Throwable) {}
        stopSelf()
    }

    override fun onDestroy() {
        mediaSession?.isActive = false
        mediaSession?.release()
        mediaSession = null
        super.onDestroy()
    }
}
