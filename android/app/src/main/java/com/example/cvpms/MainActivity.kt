package com.example.cvpms

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.core.content.ContextCompat
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import com.example.cvpms.core.auth.SecureSessionStore
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.core.network.CvpmsAccountNotActiveException
import com.example.cvpms.core.network.SessionExpiredException
import com.example.cvpms.core.network.jsonObject
import com.example.cvpms.ui.CvpmsTheme
import com.example.cvpms.ui.navigation.CvpmsNativeShell
import com.google.gson.JsonObject
import kotlinx.coroutines.launch
import retrofit2.HttpException
import java.io.IOException

internal const val EXTRA_NOTIFICATION_ENTITY_ID = "cvpms.notification.entity_id"

class MainActivity : ComponentActivity() {
    private var notificationTarget by mutableStateOf("")

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val sessionStore = SecureSessionStore(applicationContext)
        val api = CvpmsApiClient(sessionStore)
        notificationTarget = intent?.getStringExtra(EXTRA_NOTIFICATION_ENTITY_ID).orEmpty()
        CvpmsNotificationCenter.ensureChannel(applicationContext)
        setContent { CvpmsTheme { CvpmsRoot(api, sessionStore, lifecycle, notificationTarget) } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        notificationTarget = intent.getStringExtra(EXTRA_NOTIFICATION_ENTITY_ID).orEmpty()
    }
}

@Composable
private fun CvpmsRoot(
    api: CvpmsApiClient,
    store: SecureSessionStore,
    activityLifecycle: Lifecycle,
    initialNotificationEntityId: String = "",
) {
    var currentUser by remember { mutableStateOf<JsonObject?>(null) }
    var checkingSession by remember { mutableStateOf(true) }
    var globalMessage by remember { mutableStateOf("") }
    var language by remember { mutableStateOf(store.language()) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val authUserId = currentUser?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
    val notificationPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        if (granted && authUserId.isNotBlank()) {
            scope.launch {
                runCatching {
                    syncNotificationsOnAppOpen(context.applicationContext, api, authUserId)
                }
            }
        }
    }

    fun notificationsPermissionGranted(): Boolean =
        Build.VERSION.SDK_INT < 33 ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    fun syncCurrentAccountNotifications() {
        if (authUserId.isBlank() || !notificationsPermissionGranted()) return
        scope.launch {
            runCatching {
                syncNotificationsOnAppOpen(context.applicationContext, api, authUserId)
            }
        }
    }

    LaunchedEffect(authUserId) {
        if (authUserId.isBlank()) return@LaunchedEffect
        if (!notificationsPermissionGranted()) {
            val permissionPreferences = context.getSharedPreferences("cvpms_notification_preferences", android.content.Context.MODE_PRIVATE)
            val alreadyAsked = permissionPreferences.getBoolean("notification_permission_prompted", false)
            if (!alreadyAsked) {
                permissionPreferences.edit().putBoolean("notification_permission_prompted", true).apply()
                notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
            }
            return@LaunchedEffect
        }
        runCatching {
            syncNotificationsOnAppOpen(context.applicationContext, api, authUserId)
        }
    }

    DisposableEffect(authUserId, activityLifecycle) {
        if (authUserId.isBlank()) {
            onDispose { }
        } else {
            var firstResume = true
            val observer = LifecycleEventObserver { _, event ->
                if (event == Lifecycle.Event.ON_RESUME) {
                    if (firstResume) {
                        firstResume = false
                    } else {
                        syncCurrentAccountNotifications()
                    }
                }
            }
            activityLifecycle.addObserver(observer)
            onDispose { activityLifecycle.removeObserver(observer) }
        }
    }

    LaunchedEffect(Unit) {
        val existing = store.accessToken()
        if (!existing.isNullOrBlank()) {
            try {
                val response = api.get("auth/me/")
                if (isSuccess(response)) {
                    val profile = response.getAsJsonObject("data")
                    currentUser = profile
                } else globalMessage = responseMessage(response)
            } catch (e: Exception) {
                // A transient network error must not erase a still-valid encrypted session.
                // Expired / invalid refresh tokens are cleared inside CvpmsApiClient.
                globalMessage = friendlyError(e, language)
            }
        }
        checkingSession = false
    }

    CompositionLocalProvider(LocalCvpmsLanguage provides language) {
        if (checkingSession) {
            Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = MaterialTheme.colorScheme.primary)
            }
        } else if (currentUser == null) {
            PremiumAuthScreen(
                api = api,
                store = store,
                onSignedIn = { signedInUser -> currentUser = signedInUser },
                externalMessage = globalMessage,
                onMessage = { globalMessage = it },
                language = language,
                onLanguageChange = { value -> language = value; store.saveLanguage(value) },
            )
        } else {
            CvpmsNativeShell(
                api = api,
                store = store,
                user = currentUser!!,
                language = language,
                onLanguageChange = { value -> language = value; store.saveLanguage(value) },
                initialNotificationEntityId = initialNotificationEntityId,
                onLogout = {
                    scope.launch {
                        try { api.post("auth/logout/", jsonObject("refresh" to (store.refreshToken() ?: ""))) } catch (_: Exception) { }
                        store.clear()
                        currentUser = null
                    }
                },
            )
        }
    }
}

internal fun isSuccess(response: JsonObject): Boolean = response.get("success")?.asBoolean == true
internal fun responseMessage(response: JsonObject): String = response.get("message")?.asString ?: "Request completed."
internal fun accountAccessMessage(status: String, language: String): String {
    val messages = when (status.uppercase()) {
        "PENDING", "PENDING_APPROVAL" ->
            "This account is awaiting activation. Contact the management office for assistance." to
                "此账号正在等待启用。请联系管理处确认账号状态。"
        "REJECTED" ->
            "This account was not approved. Contact the management office for assistance." to
                "此账号未获批准。请联系管理处确认账号状态。"
        "SUSPENDED" ->
            "This account is suspended. Contact the management office for assistance." to
                "此账号目前已暂停使用。请联系管理处确认账号状态。"
        else ->
            "This account is not active. Contact the management office for assistance." to
                "此账号目前未启用。请联系管理处确认账号状态。"
    }
    return if (language == "zh") messages.second else messages.first
}

internal fun friendlyError(error: Exception, language: String = "en"): String = when (error) {
    is HttpException -> {
        val text = try { error.response()?.errorBody()?.string().orEmpty() } catch (_: Exception) { "" }
        if (text.isNotBlank()) try {
            val obj = com.google.gson.JsonParser.parseString(text).asJsonObject
            listOf("message", "msg", "error_description", "error").firstNotNullOfOrNull { key ->
                obj.get(key)?.takeUnless { it.isJsonNull }?.asString?.takeIf { it.isNotBlank() }
            } ?: "Server returned HTTP ${error.code()}."
        } catch (_: Exception) { "Server returned HTTP ${error.code()}." }
        else "Server returned HTTP ${error.code()}."
    }
    is SessionExpiredException -> error.message ?: "Your session has expired. Please sign in again."
    is CvpmsAccountNotActiveException -> accountAccessMessage(error.status, language)
    is IOException -> "Cannot reach Supabase. Check your internet connection and Supabase project status."
    else -> error.message ?: "Unexpected error."
}
