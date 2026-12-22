package com.cinevagroup.cinevastream

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit

class ReleaseReminderWorker(
    private val context: Context,
    workerParams: WorkerParameters
) : CoroutineWorker(context, workerParams) {

    companion object {
        private const val TAG = "CinevaReleaseWorker"
        const val CHANNEL_ID = "cineva_release_reminders"
        const val PREFS_NAME = "cineva_release_reminder_prefs"
        const val WORK_NAME = "CinevaReleaseReminderWork"

        private const val KEY_ENABLED = "enabled"
        private const val KEY_LANG = "lang"
        private const val KEY_TMDB_TOKEN = "tmdb_token"
        private const val KEY_TMDB_API_KEY = "tmdb_api_key"
        private const val KEY_WATCHLIST_JSON = "watchlist_json"
        private const val KEY_NOTIFIED_KEYS = "notified_keys"

        fun syncConfig(
            context: Context,
            enabled: Boolean,
            lang: String,
            tmdbToken: String,
            tmdbApiKey: String,
            watchlistJson: String,
            notifiedKeys: List<String>
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val mergedNotified = HashSet<String>(prefs.getStringSet(KEY_NOTIFIED_KEYS, emptySet()) ?: emptySet())
            mergedNotified.addAll(notifiedKeys)

            prefs.edit()
                .putBoolean(KEY_ENABLED, enabled)
                .putString(KEY_LANG, lang.ifBlank { "id" })
                .putString(KEY_TMDB_TOKEN, tmdbToken)
                .putString(KEY_TMDB_API_KEY, tmdbApiKey)
                .putString(KEY_WATCHLIST_JSON, watchlistJson)
                .putStringSet(KEY_NOTIFIED_KEYS, pruneOldKeys(mergedNotified))
                .apply()

            if (enabled) {
                schedule(context)
            } else {
                cancel(context)
            }
        }

        fun schedule(context: Context) {
            try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                if (!prefs.getBoolean(KEY_ENABLED, true)) return

                val constraints = Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.CONNECTED)
                    .build()

                val periodic = PeriodicWorkRequestBuilder<ReleaseReminderWorker>(
                    3, TimeUnit.HOURS,
                    30, TimeUnit.MINUTES
                )
                    .setConstraints(constraints)
                    .build()

                WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                    WORK_NAME,
                    ExistingPeriodicWorkPolicy.UPDATE,
                    periodic
                )

                val oneTime = OneTimeWorkRequestBuilder<ReleaseReminderWorker>()
                    .setConstraints(constraints)
                    .setInitialDelay(15, TimeUnit.MINUTES)
                    .build()

                WorkManager.getInstance(context).enqueueUniqueWork(
                    "${WORK_NAME}_OneTime",
                    ExistingWorkPolicy.REPLACE,
                    oneTime
                )
            } catch (t: Throwable) {
                Log.w(TAG, "Failed to schedule release reminder worker: ${t.message}")
            }
        }

        fun cancel(context: Context) {
            try {
                val wm = WorkManager.getInstance(context)
                wm.cancelUniqueWork(WORK_NAME)
                wm.cancelUniqueWork("${WORK_NAME}_OneTime")
            } catch (t: Throwable) {
                Log.w(TAG, "Failed to cancel release reminder worker: ${t.message}")
            }
        }

        fun showReleaseNotification(
            context: Context,
            notifId: Int,
            title: String,
            body: String,
            deepLink: String?,
            dedupKey: String? = null
        ): Boolean {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) {
                return false
            }

            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!dedupKey.isNullOrBlank()) {
                val existing = prefs.getStringSet(KEY_NOTIFIED_KEYS, emptySet()) ?: emptySet()
                if (existing.contains(dedupKey)) return false
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val mgr = context.getSystemService(NotificationManager::class.java)
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Pengingat Rilis Watchlist",
                    NotificationManager.IMPORTANCE_DEFAULT
                ).apply {
                    description = "Notifikasi saat episode baru atau film di Watchlist tayang hari ini"
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
                mgr?.createNotificationChannel(ch)
            }

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                if (!deepLink.isNullOrBlank()) {
                    data = Uri.parse(deepLink)
                }
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }

            val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pendingIntent = PendingIntent.getActivity(context, notifId, launchIntent, pendingFlags)

            val largeIconBitmap = try {
                BitmapFactory.decodeResource(context.resources, R.drawable.logo_cineva)
            } catch (_: Throwable) {
                null
            }

            val builder = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.drawable.logo_cineva)
                .setColor(0xFFE86510.toInt())
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .setContentIntent(pendingIntent)

            if (largeIconBitmap != null) {
                builder.setLargeIcon(largeIconBitmap)
            }

            NotificationManagerCompat.from(context).notify(notifId, builder.build())

            if (!dedupKey.isNullOrBlank()) {
                val updated = HashSet<String>(prefs.getStringSet(KEY_NOTIFIED_KEYS, emptySet()) ?: emptySet())
                updated.add(dedupKey)
                prefs.edit().putStringSet(KEY_NOTIFIED_KEYS, pruneOldKeys(updated)).apply()
            }
            return true
        }

        private fun pruneOldKeys(keys: Set<String>): Set<String> {
            val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val cutoffMs = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(7)
            return keys.filter { key ->
                val last = key.substringAfterLast('_', "")
                try {
                    val d = fmt.parse(last)
                    d == null || d.time >= cutoffMs
                } catch (_: Throwable) {
                    false
                }
            }.toSet()
        }
    }

    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        try {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (!prefs.getBoolean(KEY_ENABLED, true)) return@withContext Result.success()

            val token = prefs.getString(KEY_TMDB_TOKEN, "")?.trim().orEmpty()
            val apiKey = prefs.getString(KEY_TMDB_API_KEY, "")?.trim().orEmpty()
            if (token.isEmpty() && apiKey.isEmpty()) return@withContext Result.success()

            val rawWatchlist = prefs.getString(KEY_WATCHLIST_JSON, "[]") ?: "[]"
            val arr = JSONArray(rawWatchlist)
            if (arr.length() == 0) return@withContext Result.success()

            val tvWatchlist = HashMap<Int, String>()
            val movieWatchlist = HashMap<Int, String>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val id = obj.optInt("id", 0)
                val title = obj.optString("title", "")
                val type = obj.optString("type", "movie")
                if (id > 0) {
                    if (type == "tv") tvWatchlist[id] = title else movieWatchlist[id] = title
                }
            }
            if (tvWatchlist.isEmpty() && movieWatchlist.isEmpty()) return@withContext Result.success()

            val lang = prefs.getString(KEY_LANG, "id") ?: "id"
            val tmdbLang = when (lang) {
                "en" -> "en-US"
                "hi" -> "hi-IN"
                else -> "id-ID"
            }
            val todayStr = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
            val notified = prefs.getStringSet(KEY_NOTIFIED_KEYS, emptySet()) ?: emptySet()

            var postedCount = 0

            if (tvWatchlist.isNotEmpty()) {
                for (page in 1..2) {
                    val json = fetchTmdbJson(
                        "https://api.themoviedb.org/3/tv/airing_today?language=$tmdbLang&page=$page",
                        token,
                        apiKey
                    ) ?: continue
                    val results = json.optJSONArray("results") ?: continue
                    for (i in 0 until results.length()) {
                        if (postedCount >= 3) break
                        val show = results.optJSONObject(i) ?: continue
                        val id = show.optInt("id", 0)
                        val fallbackTitle = tvWatchlist[id] ?: continue
                        val dedupKey = "tv_${id}_$todayStr"
                        if (notified.contains(dedupKey)) continue
                        val name = show.optString("name", "").ifBlank { fallbackTitle }
                        if (showReleaseNotification(
                                context = context,
                                notifId = (id xor "tv".hashCode()) and 0x7FFFFFFF,
                                title = localizedTitle(lang),
                                body = localizedEpisodeBody(lang, name),
                                deepLink = "cineva://tv/$id",
                                dedupKey = dedupKey
                            )
                        ) {
                            postedCount += 1
                        }
                    }
                }
            }

            if (movieWatchlist.isNotEmpty() && postedCount < 3) {
                val json = fetchTmdbJson(
                    "https://api.themoviedb.org/3/discover/movie?language=$tmdbLang&primary_release_date.gte=$todayStr&primary_release_date.lte=$todayStr&page=1",
                    token,
                    apiKey
                )
                val results = json?.optJSONArray("results")
                if (results != null) {
                    for (i in 0 until results.length()) {
                        if (postedCount >= 3) break
                        val movie = results.optJSONObject(i) ?: continue
                        val id = movie.optInt("id", 0)
                        val fallbackTitle = movieWatchlist[id] ?: continue
                        val dedupKey = "movie_${id}_$todayStr"
                        if (notified.contains(dedupKey)) continue
                        val title = movie.optString("title", "").ifBlank { fallbackTitle }
                        if (showReleaseNotification(
                                context = context,
                                notifId = (id xor "movie".hashCode()) and 0x7FFFFFFF,
                                title = localizedTitle(lang),
                                body = localizedMovieBody(lang, title),
                                deepLink = "cineva://movie/$id",
                                dedupKey = dedupKey
                            )
                        ) {
                            postedCount += 1
                        }
                    }
                }
            }

            Result.success()
        } catch (t: Throwable) {
            Log.w(TAG, "Background release reminder check failed: ${t.message}")
            Result.retry()
        }
    }

    private fun fetchTmdbJson(baseUrl: String, token: String, apiKey: String): JSONObject? {
        val urlStr = if (token.isNotEmpty() || apiKey.isEmpty()) baseUrl else "$baseUrl&api_key=$apiKey"
        val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 8000
            readTimeout = 8000
            setRequestProperty("Accept", "application/json")
            if (token.isNotEmpty()) {
                setRequestProperty("Authorization", "Bearer $token")
            }
        }
        return try {
            if (conn.responseCode != 200) return null
            val body = BufferedReader(InputStreamReader(conn.inputStream)).use { it.readText() }
            JSONObject(body)
        } catch (_: Throwable) {
            null
        } finally {
            conn.disconnect()
        }
    }

    private fun localizedTitle(lang: String): String = when (lang) {
        "en" -> "Releasing Today on Watchlist"
        "hi" -> "वॉचलिस्ट में आज रिलीज़"
        else -> "Tayang Hari Ini di Watchlist"
    }

    private fun localizedEpisodeBody(lang: String, title: String): String = when (lang) {
        "en" -> "A new episode of $title airs today."
        "hi" -> "$title का नया एपिसोड आज प्रसारित हो रहा है।"
        else -> "Episode baru $title sudah tayang hari ini."
    }

    private fun localizedMovieBody(lang: String, title: String): String = when (lang) {
        "en" -> "$title releases today."
        "hi" -> "$title आज रिलीज़ हो रही है।"
        else -> "Film $title resmi rilis hari ini."
    }
}
