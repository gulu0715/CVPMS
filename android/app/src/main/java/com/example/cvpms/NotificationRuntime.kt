package com.example.cvpms

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.repeatOnLifecycle
import com.example.cvpms.core.auth.SecureSessionStore
import com.example.cvpms.core.network.CvpmsApiClient
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import com.google.gson.JsonObject
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import org.json.JSONArray
import java.util.Base64

private const val CVPMS_NOTIFICATION_CHANNEL_ID = "cvpms_general_notifications"
private const val CVPMS_NOTIFICATION_CHANNEL_NAME = "CVPMS updates"
internal const val OPEN_NOTIFICATIONS_SENTINEL = "__cvpms_open_notifications__"

/** Per-account, on-device delivery history shared by the poller and FCM service. */
internal class NotificationDeliveryState(context: Context) {
    private val preferences = context.applicationContext
        .getSharedPreferences("cvpms_notification_delivery", Context.MODE_PRIVATE)

    fun isInitialized(userId: String): Boolean =
        preferences.getBoolean(initializedKey(userId), false)

    fun initializeFromExisting(userId: String, rows: List<JsonObject>) {
        synchronized(LOCK) {
            if (isInitialized(userId)) return
            val key = seenKey(userId)
            val ids = readIds(key)
            // The API returns newest-first. Store oldest-first so trimming from
            // the front keeps the latest IDs and never replays historical alerts.
            rows.asReversed().take(MAX_SEEN_IDS).forEach { row ->
                val id = row.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                if (id.isNotBlank()) ids.put(id)
            }
            preferences.edit()
                .putString(key, ids.toString())
                .putBoolean(initializedKey(userId), true)
                .apply()
        }
    }

    fun markSeen(userId: String, notificationId: String): Boolean = synchronized(LOCK) {
        if (userId.isBlank() || notificationId.isBlank()) return@synchronized false
        val key = seenKey(userId)
        val ids = readIds(key)
        if ((0 until ids.length()).any { ids.optString(it) == notificationId }) return@synchronized false
        ids.put(notificationId)
        while (ids.length() > MAX_SEEN_IDS) ids.remove(0)
        preferences.edit().putString(key, ids.toString()).apply()
        true
    }

    private fun readIds(key: String): JSONArray =
        runCatching { JSONArray(preferences.getString(key, "[]")) }.getOrElse { JSONArray() }

    private fun seenKey(userId: String) = "seen.$userId"
    private fun initializedKey(userId: String) = "initialized.$userId"

    private companion object {
        const val MAX_SEEN_IDS = 500
        val LOCK = Any()
    }
}

internal object CvpmsNotificationCenter {
    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            CVPMS_NOTIFICATION_CHANNEL_ID,
            CVPMS_NOTIFICATION_CHANNEL_NAME,
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Visitor, parcel and account updates from CVPMS"
            enableVibration(true)
        }
        manager.createNotificationChannel(channel)
    }

    fun showIfNew(
        context: Context,
        userId: String,
        notificationId: String,
        title: String,
        message: String,
        relatedEntityId: String,
        source: String,
        notificationType: String,
    ) {
        if (userId.isBlank() || notificationId.isBlank()) return
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        if (!NotificationDeliveryState(context).markSeen(userId, notificationId)) return

        ensureChannel(context)
        val targetId = relatedEntityId.ifBlank { OPEN_NOTIFICATIONS_SENTINEL }
        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
            putExtra(EXTRA_NOTIFICATION_ENTITY_ID, targetId)
            putExtra("notification_source", source)
            putExtra("notification_type", notificationType)
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            notificationId.hashCode(),
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val displayTitle = title.ifBlank { "CVPMS update" }
        val displayMessage = message.ifBlank { "You have a new update. Open CVPMS to view it." }
        val notification = Notification.Builder(context, CVPMS_NOTIFICATION_CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(displayTitle)
            .setContentText(displayMessage)
            .setStyle(Notification.BigTextStyle().bigText(displayMessage))
            .setContentIntent(pendingIntent)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_EVENT)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPriority(Notification.PRIORITY_HIGH)
            .build()
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(notificationId.hashCode(), notification)
    }
}

/**
 * Reads the existing in-app notification feed only while the Activity is started.
 * First load records the current history silently; subsequent inserts become local
 * notifications. FCM and polling use the same IDs to prevent duplicate popups.
 */
@Composable
internal fun NotificationPollingEffect(
    context: Context,
    api: CvpmsApiClient,
    userId: String,
    lifecycle: Lifecycle,
) {
    LaunchedEffect(userId, lifecycle) {
        if (userId.isBlank()) return@LaunchedEffect
        val state = NotificationDeliveryState(context)
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (currentCoroutineContext().isActive) {
                try {
                    val response = api.get("notifications/")
                    val rows = response.get("data")
                        ?.takeIf { it.isJsonArray }
                        ?.asJsonArray
                        ?.filter { it.isJsonObject }
                        ?.map { it.asJsonObject }
                        .orEmpty()

                    if (!state.isInitialized(userId)) {
                        state.initializeFromExisting(userId, rows)
                    } else {
                        // Feed rows are newest first; display older pending records first.
                        rows.asReversed().forEach { row ->
                            CvpmsNotificationCenter.showIfNew(
                                context = context,
                                userId = userId,
                                notificationId = row.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
                                title = row.get("title")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
                                message = row.get("message")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
                                relatedEntityId = row.get("related_entity_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
                                source = row.get("source")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
                                notificationType = row.get("notification_type")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
                            )
                        }
                    }
                } catch (_: Exception) {
                    // Keep monitoring through temporary network or refresh-token failures.
                }
                delay(10_000)
            }
        }
    }
}

/** Receives high-priority FCM data messages in the background and posts system UI. */
class CvpmsFirebaseMessagingService : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        super.onNewToken(token)
        if (token.isBlank()) return
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            val sessions = SecureSessionStore(applicationContext)
            if (sessions.accessToken().isNullOrBlank()) return@launch
            runCatching { CvpmsApiClient(sessions).registerDeviceToken(token) }
        }
    }

    override fun onMessageReceived(message: RemoteMessage) {
        super.onMessageReceived(message)
        val data = message.data
        val notificationId = data["notification_id"].orEmpty()
        val recipientId = data["recipient_user_id"].orEmpty()
        val activeUserId = SecureSessionStore(applicationContext)
            .accessToken()
            ?.let { jwtSubject(it) }
            .orEmpty()

        // A stale FCM token must never display notifications for a different account.
        if (notificationId.isBlank() || recipientId.isBlank() || activeUserId != recipientId) return

        CvpmsNotificationCenter.showIfNew(
            context = applicationContext,
            userId = activeUserId,
            notificationId = notificationId,
            title = data["title"].orEmpty(),
            message = data["message"].orEmpty(),
            relatedEntityId = data["related_entity_id"].orEmpty(),
            source = data["source"].orEmpty(),
            notificationType = data["notification_type"].orEmpty(),
        )
    }

    private fun jwtSubject(jwt: String): String {
        return try {
            val encodedPayload = jwt.split('.').getOrNull(1) ?: return ""
            val bytes = Base64.getUrlDecoder().decode(encodedPayload)
            com.google.gson.JsonParser.parseString(String(bytes, Charsets.UTF_8))
                .asJsonObject.get("sub")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        } catch (_: Exception) {
            ""
        }
    }
}
