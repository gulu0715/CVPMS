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
import androidx.core.content.ContextCompat
import com.example.cvpms.core.network.CvpmsApiClient
import com.google.gson.JsonObject
import org.json.JSONArray

private const val CVPMS_NOTIFICATION_CHANNEL_ID = "cvpms_general_notifications"
private const val CVPMS_NOTIFICATION_CHANNEL_NAME = "CVPMS updates"
internal const val OPEN_NOTIFICATIONS_SENTINEL = "__cvpms_open_notifications__"

/** Per-account delivery IDs stored locally so alerts are not repeated on every app opening. */
internal class NotificationDeliveryState(context: Context) {
    private val preferences = context.applicationContext
        .getSharedPreferences("cvpms_notification_delivery", Context.MODE_PRIVATE)

    fun isInitialized(userId: String): Boolean =
        preferences.getBoolean(initializedKey(userId), false)

    /**
     * On first sign-in, preserve unread items for a one-time alert. Existing READ
     * items are treated as old history and are not raised as system notifications.
     */
    fun initializeFromExisting(userId: String, rows: List<JsonObject>) {
        synchronized(LOCK) {
            if (isInitialized(userId)) return
            val key = seenKey(userId)
            val ids = readIds(key)
            rows.asReversed().take(MAX_SEEN_IDS).forEach { row ->
                val status = row.get("status")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                if (status.equals("READ", ignoreCase = true)) {
                    val id = notificationKey(row)
                    if (id.isNotBlank()) ids.put(id)
                }
            }
            while (ids.length() > MAX_SEEN_IDS) ids.remove(0)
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

private fun notificationKey(row: JsonObject): String {
    val id = row.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
    val source = row.get("source")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
    return if (id.isBlank()) "" else "$source:$id"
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

/** One-shot sync after login/session restore and whenever CVPMS returns to foreground. */
internal suspend fun syncNotificationsOnAppOpen(
    context: Context,
    api: CvpmsApiClient,
    userId: String,
) {
    if (userId.isBlank()) return

    val response = api.get("notifications/")
    val rows = response.get("data")
        ?.takeIf { it.isJsonArray }
        ?.asJsonArray
        ?.filter { it.isJsonObject }
        ?.map { it.asJsonObject }
        .orEmpty()

    val state = NotificationDeliveryState(context)
    if (!state.isInitialized(userId)) state.initializeFromExisting(userId, rows)

    // API result is newest-first; show older pending items first.
    rows.asReversed().forEach { row ->
        val status = row.get("status")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        if (!status.equals("UNREAD", ignoreCase = true)) return@forEach
        CvpmsNotificationCenter.showIfNew(
            context = context,
            userId = userId,
            notificationId = notificationKey(row),
            title = row.get("title")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
            message = row.get("message")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
            relatedEntityId = row.get("related_entity_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
            source = row.get("source")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
            notificationType = row.get("notification_type")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
        )
    }
}
