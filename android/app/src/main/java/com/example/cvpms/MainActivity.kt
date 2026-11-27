package com.example.cvpms

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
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
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val sessionStore = SecureSessionStore(applicationContext)
        val api = CvpmsApiClient(sessionStore)
        val notificationEntityId = intent?.getStringExtra(EXTRA_NOTIFICATION_ENTITY_ID).orEmpty()
        setContent { CvpmsTheme { CvpmsRoot(api, sessionStore, notificationEntityId) } }
    }
}

@Composable
private fun CvpmsRoot(api: CvpmsApiClient, store: SecureSessionStore, initialNotificationEntityId: String = "") {
    var currentUser by remember { mutableStateOf<JsonObject?>(null) }
    var checkingSession by remember { mutableStateOf(true) }
    var globalMessage by remember { mutableStateOf("") }
    var language by remember { mutableStateOf(store.language()) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(Unit) {
        val existing = store.accessToken()
        if (!existing.isNullOrBlank()) {
            try {
                val response = api.get("auth/me/")
                if (isSuccess(response)) currentUser = response.getAsJsonObject("data")
                else globalMessage = responseMessage(response)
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
                onSignedIn = { currentUser = it },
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
