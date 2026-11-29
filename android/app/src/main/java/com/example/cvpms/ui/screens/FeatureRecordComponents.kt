package com.example.cvpms.ui.screens

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.app.DatePickerDialog
import android.app.TimePickerDialog
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ClipData
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Bundle
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.Logout
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.compose.ui.window.DialogProperties
import com.example.cvpms.core.auth.SecureSessionStore
import com.example.cvpms.core.auth.ResidentRegistrationValidator
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.core.network.CvpmsAccountNotActiveException
import com.example.cvpms.core.network.SessionExpiredException
import com.example.cvpms.core.network.jsonObject
import com.example.cvpms.ui.CvpmsTheme
import com.example.cvpms.ui.theme.CvpmsTokens
import com.google.gson.JsonArray
import com.google.gson.JsonElement
import com.google.gson.JsonObject
import com.google.gson.JsonNull
import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import kotlinx.coroutines.launch
import retrofit2.HttpException
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import com.example.cvpms.*
import com.example.cvpms.*

internal fun JsonObject.displayText(key: String): String? =
    get(key)?.takeUnless { it.isJsonNull }?.let { element ->
        runCatching { if (element.isJsonPrimitive) element.asString else element.toString() }.getOrNull()
    }?.takeIf { it.isNotBlank() }

@Composable
internal fun DataRecordCard(item: JsonObject, route: String, role: String, onAction: (String) -> Unit) {
    val title = when (route) {
        "accounts" -> displayOrDash(item.displayText("display_name") ?: item.displayText("email"))
        "units" -> displayOrDash(item.displayText("unit_code"))
        "residents" -> displayOrDash(item.displayText("display_name") ?: item.displayText("email"))
        "household" -> displayOrDash(item.displayText("display_name"))
        "visitors" -> displayOrDash(item.displayText("visitor_name"))
        "preapprovals" -> displayOrDash(item.displayText("visitor_name"))
        "parcels" -> displayOrDash(item.displayText("parcel_label") ?: item.displayText("description")
            ?: item.displayText("tracking_number") ?: item.displayText("courier_company"))
        "collections" -> displayOrDash(item.displayText("parcel_label") ?: item.displayText("recipient_name"))
        "notifications" -> displayOrDash(item.displayText("title"))
        else -> displayOrDash(item.displayText("display_name"))
    }
    val keys = when (route) {
        "accounts" -> listOf("id", "email", "role", "status")
        "units" -> listOf("id", "block", "unit_number", "status", "member_count")
        "residents" -> listOf("id", "email", "phone", "status", "units")
        "household" -> listOf("unit_code")
        "visitors" -> listOf("unit_code", "vehicle_plate", "purpose", "status", "checked_in_at", "checked_out_at")
        "preapprovals" -> listOf("unit_code", "visitor_phone", "purpose", "status", "expected_at", "expires_at")
        "parcels" -> listOf("recipient_name", "unit_code", "courier_company", "tracking_number", "status", "notification_status", "received_at")
        "collections" -> listOf("unit_code", "recipient_name", "courier_company", "tracking_number", "guard_name", "collected_at")
        "notifications" -> listOf("parcels_id", "message", "status", "created_at")
        else -> item.keySet().toList().take(5)
    }
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface), shape = RoundedCornerShape(14.dp)) {
        Column(Modifier.fillMaxWidth().padding(15.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(title, modifier = Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                val statusValue = item.get("status")?.takeUnless { it.isJsonNull }?.asString
                    ?: item.get("notification_status")?.takeUnless { it.isJsonNull }?.asString
                PremiumStatusBadge(displayOrDash(statusValue))
            }
            keys.filter { it != "status" }.forEach { key ->
                Row(Modifier.fillMaxWidth()) {
                    Text(readable(key), modifier = Modifier.weight(0.42f), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(displayOrDash(item.displayText(key)), modifier = Modifier.weight(0.58f), style = MaterialTheme.typography.bodySmall)
                }
            }
            val state = item.get("status")?.asString ?: ""
            Column(verticalArrangement = Arrangement.spacedBy(0.dp)) {
                // Resident registration is automatic after a valid Unit Access Key.
                // Only a separately created Guard account may require Admin activation.
                if (route == "accounts" && role == "ADMIN" && state == "PENDING_APPROVAL" &&
                    item.get("role")?.asString?.equals("GUARD", ignoreCase = true) == true
                ) {
                    TextButton(onClick = { onAction("approve_guard") }) {
                        Text(tx("Activate Guard account","启用保安账号"))
                    }
                }
                if (route == "accounts" && role == "ADMIN" && state == "ACTIVE") {
                    TextButton(onClick = { onAction("deactivate") }, colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) { Text(tx("Deactivate","停用")) }
                }
                if (route == "accounts" && role == "ADMIN" && state == "SUSPENDED") {
                    TextButton(onClick = { onAction("activate") }) { Text(tx("Reactivate","重新启用")) }
                }
                if (route == "units" && role == "ADMIN" && state == "ACTIVE") {
                    TextButton(onClick = { onAction("unit_deactivate") }, colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)) { Text(tx("Deactivate unit","停用单位")) }
                }
                if (route == "units" && role == "ADMIN" && state == "INACTIVE") {
                    TextButton(onClick = { onAction("unit_activate") }) { Text(tx("Activate unit","启用单位")) }
                }
                if (route == "visitors" && role == "GUARD" && state == "CHECKED_IN") TextButton(onClick = { onAction("checkout") }) { Text(tx("Check out","办理离场")) }
                if (route == "preapprovals" && role == "RESIDENT" && state == "ACTIVE") TextButton(onClick = { onAction("cancel_pass") }) { Text(tx("Cancel pass","取消通行证")) }
                if (route == "collections" && role == "GUARD" && state == "AWAITING_COLLECTION") {
                    TextButton(onClick = { onAction("verify_collection") }) { Text(tx("Verify OTP","验证 OTP")) }
                }
            }
        }
    }
}

@Composable
internal fun StatusLabel(value: String) {
    val normalized = value.uppercase()
    val bg = when {
        normalized in setOf("ACTIVE", "COLLECTED", "CHECKED_OUT", "SENT", "USED", "ACCEPTED") -> MaterialTheme.colorScheme.secondaryContainer
        normalized.contains("PENDING") || normalized == "AWAITING_COLLECTION" || normalized == "CONSOLE" -> MaterialTheme.colorScheme.tertiaryContainer
        normalized.contains("REJECT") || normalized.contains("FAIL") || normalized.contains("EXPIRED") || normalized.contains("CANCEL") -> MaterialTheme.colorScheme.errorContainer
        else -> MaterialTheme.colorScheme.surfaceVariant
    }
    Surface(color = bg, shape = RoundedCornerShape(6.dp)) {
        Text(tx(value.replace('_', ' ').lowercase().replaceFirstChar { it.uppercase() }), modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp), style = MaterialTheme.typography.labelSmall)
    }
}

@Composable
internal fun HouseholdContent(
    response: JsonObject?,
    loading: Boolean,
    message: String,
    onRetry: () -> Unit,
) {
    if (loading) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = CvpmsTokens.Teal)
        }
        return
    }
    val data = response?.getAsJsonObject("data")
    if (data == null) {
        PremiumEmptyState("Unable to load household", message.ifBlank { "Check your Supabase connection and try again." }, onRetry)
        return
    }
    val units = data.getAsJsonArray("units") ?: JsonArray()
    val members = data.getAsJsonArray("members") ?: JsonArray()

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(12.dp),
        contentPadding = PaddingValues(horizontal = 2.dp, vertical = 16.dp),
    ) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Text(tx("RESIDENT SERVICES","住户服务"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold, letterSpacing = 1.sp)
                Text(tx("Your household","我的家庭"), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy)
            }
        }
        if (message.isNotBlank()) item { PremiumMessageStrip(message) }
        item {
            Card(
                colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Navy),
                shape = RoundedCornerShape(18.dp),
                elevation = CardDefaults.cardElevation(0.dp),
            ) {
                Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(tx("HOUSEHOLD ACCESS","家庭共享权限"), style = MaterialTheme.typography.labelSmall, color = Color.White.copy(alpha = 0.78f), fontWeight = FontWeight.Bold, letterSpacing = 1.sp)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                        Column(Modifier.weight(1f)) {
                            Text(units.size().toString(), style = MaterialTheme.typography.headlineMedium, color = Color.White, fontWeight = FontWeight.Bold)
                            Text(tx("Active units","有效住宅单位"), style = MaterialTheme.typography.labelSmall, color = Color.White.copy(alpha = 0.82f))
                        }
                        Column(Modifier.weight(1f)) {
                            Text(members.size().toString(), style = MaterialTheme.typography.headlineMedium, color = Color.White, fontWeight = FontWeight.Bold)
                            Text(tx("Household members","家庭成员"), style = MaterialTheme.typography.labelSmall, color = Color.White.copy(alpha = 0.82f))
                        }
                    }
                }
            }
        }
        item { Text(tx("My units","我的住宅单位"), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy) }
        if (units.size() == 0) item { PremiumEmptyState("No active unit", "No active unit is linked to this account yet.", onRetry) }
        items(units.toList()) { element ->
            if (element.isJsonObject) {
                val unit = element.asJsonObject
                Card(
                    colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface),
                    shape = RoundedCornerShape(16.dp),
                    elevation = CardDefaults.cardElevation(0.dp),
                ) {
                    Row(Modifier.fillMaxWidth().padding(15.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(11.dp)) {
                        Surface(color = CvpmsTokens.SoftBlue, shape = RoundedCornerShape(12.dp), modifier = Modifier.size(40.dp)) {
                            Icon(Icons.Outlined.HomeWork, null, tint = CvpmsTokens.Blue, modifier = Modifier.padding(10.dp))
                        }
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(displayOrDash(unit.get("unit_code")?.takeUnless { it.isJsonNull }?.asString), fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
                        }
                        PremiumStatusBadge(displayOrDash(unit.get("status")?.takeUnless { it.isJsonNull }?.asString))
                    }
                }
            }
        }
        item { Text(tx("Household members"), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy) }
        if (members.size() == 0) item { Text(tx("No active household members found.","没有找到有效的家庭成员。"), style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.SecondaryText) }
        items(members.toList()) { element ->
            if (element.isJsonObject) {
                val member = element.asJsonObject
                Card(
                    colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface),
                    shape = RoundedCornerShape(16.dp),
                    elevation = CardDefaults.cardElevation(0.dp),
                ) {
                    Row(Modifier.fillMaxWidth().padding(15.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(11.dp)) {
                        Surface(color = CvpmsTokens.SoftTeal, shape = RoundedCornerShape(12.dp), modifier = Modifier.size(40.dp)) {
                            Icon(Icons.Outlined.Person, null, tint = CvpmsTokens.Teal, modifier = Modifier.padding(10.dp))
                        }
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(displayOrDash(member.get("display_name")?.takeUnless { it.isJsonNull }?.asString), fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
                            Text(displayOrDash(member.get("unit_code")?.takeUnless { it.isJsonNull }?.asString), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                        }
                    }
                }
            }
        }

    }
}

@Composable
internal fun ChangeUnitDialog(
    api: CvpmsApiClient,
    busy: Boolean,
    errorMessage: String = "",
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    var key by remember { mutableStateOf("") }
    var resolvedUnitLabel by remember { mutableStateOf("") }
    var resolving by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf("") }
    val scope = rememberCoroutineScope()
    val language = LocalCvpmsLanguage.current
    AlertDialog(
        onDismissRequest = { if (!busy && !resolving) onDismiss() },
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("PROFILE SETTINGS","个人资料设置"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                Text(tx("Change residential unit","更改住宅单位"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(11.dp)) {
                OutlinedTextField(
                    value = key,
                    onValueChange = { key = it; resolvedUnitLabel = ""; message = "" },
                    label = { Text(tx("New Unit Access Key","新住宅单位访问密钥")) },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    shape = RoundedCornerShape(13.dp),
                    visualTransformation = PasswordVisualTransformation(),
                )
                OutlinedButton(
                    onClick = {
                        scope.launch {
                            resolving = true
                            message = ""
                            try {
                                val check = api.post("auth/resolve-unit/", jsonObject("unit_access_key" to key.trim()))
                                if (check.get("success")?.asBoolean == true) {
                                    val unit = check.getAsJsonObject("data")
                                    resolvedUnitLabel = listOf(
                                        displayOrDash(unit?.get("block_name")?.takeUnless { it.isJsonNull }?.asString),
                                        displayOrDash(unit?.get("floor_label")?.takeUnless { it.isJsonNull }?.asString),
                                        displayOrDash(unit?.get("unit_number")?.takeUnless { it.isJsonNull }?.asString),
                                    ).joinToString(" · ")
                                } else {
                                    resolvedUnitLabel = ""
                                    message = responseMessage(check)
                                }
                            } catch (e: Exception) {
                                resolvedUnitLabel = ""
                                message = friendlyError(e, language)
                            }
                            resolving = false
                        }
                    },
                    enabled = key.isNotBlank() && !resolving,
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(13.dp),
                ) {
                    if (resolving) CircularProgressIndicator(Modifier.size(17.dp), strokeWidth = 2.dp)
                    else Text(tx("Verify Unit Access Key","验证住宅单位密钥"))
                }
                if (resolvedUnitLabel.isNotBlank()) {
                    Surface(color = CvpmsTokens.SoftTeal, shape = RoundedCornerShape(12.dp), modifier = Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(tx("New Unit confirmed","新住宅单位已确认"), style = MaterialTheme.typography.labelMedium, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                            Text(resolvedUnitLabel, style = MaterialTheme.typography.titleSmall, color = CvpmsTokens.PrimaryText, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
                if (message.isNotBlank()) Text(message, style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Error)
                if (errorMessage.isNotBlank()) Text(errorMessage, style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Error)
            }
        },
        confirmButton = {
            Button(
                enabled = !busy && !resolving && key.isNotBlank() && resolvedUnitLabel.isNotBlank(),
                onClick = { onConfirm(key.trim()) },
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White)
                else Text(tx("Confirm Unit change","确认更改住宅单位"))
            }
        },
        dismissButton = { TextButton(enabled = !busy && !resolving, onClick = onDismiss) { Text(tx("Cancel","取消"), color = CvpmsTokens.SecondaryText) } },
    )
}

@Composable
internal fun ProfileContent(
    data: JsonObject?,
    loading: Boolean,
    message: String,
    onEditProfile: () -> Unit,
    onChangePassword: () -> Unit,
    onChangeUnit: () -> Unit,
    onLogout: () -> Unit,
) {
    if (loading) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = CvpmsTokens.Teal) }
        return
    }
    val obj = data?.getAsJsonObject("data")
    fun field(key: String): String = obj?.get(key)?.takeUnless { it.isJsonNull }?.let { runCatching { it.asString }.getOrDefault(it.toString()) }.orEmpty()
    val displayName = displayOrDash(field("display_name"))
    val email = field("email")
    val role = field("role")
    val status = field("status")
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 2.dp, vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(13.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Text(tx("ACCOUNT SETTINGS"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold, letterSpacing = 1.sp)
            Text(tx("My profile","我的个人资料"), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy)
            }
        Card(colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Navy), shape = RoundedCornerShape(18.dp), elevation = CardDefaults.cardElevation(0.dp)) {
            Row(Modifier.fillMaxWidth().padding(18.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(13.dp)) {
                Surface(color = Color.White.copy(alpha = 0.13f), shape = RoundedCornerShape(15.dp), modifier = Modifier.size(52.dp)) {
                    Box(contentAlignment = Alignment.Center) { Text(displayName.trim().firstOrNull()?.uppercase() ?: "U", color = Color.White, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold) }
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(displayName, color = Color.White, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                    Text(displayOrDash(email), color = Color.White.copy(alpha = 0.8f), style = MaterialTheme.typography.bodySmall)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                        Text(displayOrDash(role.takeIf { it.isNotBlank() }?.replace('_', ' ')?.uppercase()?.let { tx(it) }), color = Color.White.copy(alpha = 0.84f), style = MaterialTheme.typography.labelSmall)
                        PremiumStatusBadge(displayOrDash(status))
                    }
                }
            }
        }
        Text(tx("Personal information","个人资料"), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy)
        listOf("display_name", "email", "phone").forEach { key ->
            val value = field(key)
            Card(colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface), shape = RoundedCornerShape(14.dp), elevation = CardDefaults.cardElevation(0.dp)) {
                Row(Modifier.fillMaxWidth().padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(readable(key), Modifier.weight(0.42f), style = MaterialTheme.typography.labelMedium, color = CvpmsTokens.SecondaryText)
                    Text(displayOrDash(value), Modifier.weight(0.58f), style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = CvpmsTokens.PrimaryText)
                }
            }
        }
        if (role == "RESIDENT") {
            Card(
                colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface),
                shape = RoundedCornerShape(14.dp),
                elevation = CardDefaults.cardElevation(0.dp),
            ) {
                Column(Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
                    Text(tx("Residential unit","住宅单位"), style = MaterialTheme.typography.labelMedium, color = CvpmsTokens.SecondaryText)
                    Text(displayOrDash(field("unit_code")), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
                    OutlinedButton(onClick = onChangeUnit, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp)) {
                        Icon(Icons.Outlined.HomeWork, null)
                        Spacer(Modifier.width(7.dp))
                        Text(tx("Change residential unit","更改住宅单位"))
                    }
                }
            }
        }
        if (message.isNotBlank()) PremiumMessageStrip(message)
        Button(onClick = onEditProfile, modifier = Modifier.fillMaxWidth().height(50.dp), shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy)) {
            Icon(Icons.Outlined.Edit, null); Spacer(Modifier.width(7.dp)); Text(tx("Edit profile","编辑个人资料"))
        }
        OutlinedButton(onClick = onChangePassword, modifier = Modifier.fillMaxWidth().height(50.dp), shape = RoundedCornerShape(12.dp)) {
            Icon(Icons.Outlined.Lock, null); Spacer(Modifier.width(7.dp)); Text(tx("Change password","更改密码"))
        }
        OutlinedButton(
            onClick = onLogout,
            modifier = Modifier.fillMaxWidth().height(50.dp),
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = CvpmsTokens.Error),
        ) {
            Text(tx("Log out","退出登录"))
        }
    }
}

internal fun userField(response: JsonObject?, key: String): String = try {
    response?.getAsJsonObject("data")?.get(key)?.asString.orEmpty()
} catch (_: Exception) { "" }

@Composable
internal fun EditProfileDialog(
    initialName: String,
    initialPhone: String,
    busy: Boolean,
    errorMessage: String = "",
    onDismiss: () -> Unit,
    onConfirm: (String, String) -> Unit,
) {
    var name by remember(initialName) { mutableStateOf(initialName) }
    var phone by remember(initialPhone) { mutableStateOf(initialPhone) }
    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("ACCOUNT SETTINGS"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold, letterSpacing = 1.sp)
                Text(tx("Edit profile"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(11.dp)) {
                if (errorMessage.isNotBlank()) Text(errorMessage, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                OutlinedTextField(name, { name = it }, label = { Text(tx("Display name *", "显示名称 *")) }, modifier = Modifier.fillMaxWidth(), singleLine = true, shape = RoundedCornerShape(13.dp))
                OutlinedTextField(phone, { phone = it }, label = { Text(tx("Phone (optional)", "电话（选填）")) }, modifier = Modifier.fillMaxWidth(), singleLine = true, shape = RoundedCornerShape(13.dp))
            }
        },
        confirmButton = {
            Button(
                enabled = !busy && canSaveProfileName(name),
                onClick = { onConfirm(name.trim(), phone.trim()) },
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White) else Text(tx("Save changes","保存更改"))
            }
        },
        dismissButton = { TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel"), color = CvpmsTokens.SecondaryText) } }
    )
}

@Composable
internal fun ShareParcelDialog(
    members: JsonArray,
    ownerUserId: String,
    unitId: String,
    busy: Boolean,
    errorMessage: String = "",
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    var selectedId by remember(members) { mutableStateOf("") }
    var selectedLabel by remember(members) { mutableStateOf("") }
    var expanded by remember { mutableStateOf(false) }
    val eligible = members.filter {
        it.isJsonObject &&
            it.asJsonObject.get("profiles_id")?.asString != ownerUserId &&
            it.asJsonObject.get("residential_units_id")?.asString == unitId
    }
    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("PARCEL PRIVACY"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                Text(tx("Share this parcel","共享此包裹"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(11.dp)) {
                if (errorMessage.isNotBlank()) Text(errorMessage, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                Box {
                    OutlinedButton(onClick = { expanded = true }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(13.dp)) {
                        Text(selectedLabel.ifBlank { tx("Select household member","选择家庭成员") }, modifier = Modifier.weight(1f))
                        Text(tx("⌄"))
                    }
                    DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                        eligible.forEach { element ->
                            val member = element.asJsonObject
                            val id = member.get("profiles_id")?.asString.orEmpty()
                            val label = displayOrDash(member.get("display_name")?.takeUnless { it.isJsonNull }?.asString)
                            DropdownMenuItem(text = { Text(label) }, onClick = {
                                selectedId = id
                                selectedLabel = label
                                expanded = false
                            })
                        }
                    }
                }
                if (eligible.isEmpty()) Text(tx("No other active household accounts are available.","没有其他有效的家庭账号可供选择。"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Warning)
            }
        },
        confirmButton = {
            Button(enabled = !busy && selectedId.isNotBlank(), onClick = { onConfirm(selectedId) }, shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy)) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White) else Text(tx("Share parcel","共享包裹"))
            }
        },
        dismissButton = { TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel","取消")) } },
    )
}

private fun normalizeUnitSearchText(value: String): String =
    value.lowercase()
        .replace(Regex("[^a-z0-9]+"), " ")
        .trim()
        .replace(Regex("\\s+"), " ")

private fun unitTokenEditDistance(left: String, right: String): Int {
    if (left.isEmpty()) return right.length
    if (right.isEmpty()) return left.length

    var previous = IntArray(right.length + 1) { it }
    for (i in left.indices) {
        val current = IntArray(right.length + 1)
        current[0] = i + 1
        for (j in right.indices) {
            val substitutionCost = if (left[i] == right[j]) 0 else 1
            current[j + 1] = minOf(
                current[j] + 1,
                previous[j + 1] + 1,
                previous[j] + substitutionCost,
            )
        }
        previous = current
    }
    return previous[right.length]
}

private fun scoreUnitMatch(query: String, unitCode: String): Int {
    val normalizedQuery = normalizeUnitSearchText(query)
    val normalizedCode = normalizeUnitSearchText(unitCode)
    if (normalizedQuery.isBlank() || normalizedCode.isBlank()) return 0
    if (normalizedCode == normalizedQuery) return 10_000

    val queryTokens = normalizedQuery.split(" ").filter { it.isNotBlank() }
    val phraseCanMatch = queryTokens.size > 1 || queryTokens.singleOrNull()?.length?.let { it >= 2 } == true
    if (phraseCanMatch) {
        val phrasePosition = normalizedCode.indexOf(normalizedQuery)
        if (phrasePosition >= 0) return 5_000 - (phrasePosition * 10)
    }

    val codeTokens = normalizedCode.split(" ").filter { it.isNotBlank() }
    val matchedScore = queryTokens.sumOf { queryToken ->
        codeTokens.maxOfOrNull { candidateToken ->
            when {
                candidateToken == queryToken -> 120
                queryToken.length == 1 && queryToken.first().isLetter() -> 0
                candidateToken.startsWith(queryToken) -> 96
                queryToken.startsWith(candidateToken) && candidateToken.length >= 2 -> 82
                queryToken.length == 1 && queryToken.first().isDigit() && candidateToken.contains(queryToken) -> 60
                queryToken.length >= 2 && candidateToken.length >= 2 -> {
                    val longest = maxOf(queryToken.length, candidateToken.length)
                    val similarity = 1.0 - unitTokenEditDistance(queryToken, candidateToken).toDouble() / longest
                    if (similarity >= 0.55) (similarity * 72).toInt() else 0
                }
                else -> 0
            }
        } ?: 0
    }

    if (matchedScore == 0) return 0
    val coverageBonus = (matchedScore.toDouble() / (queryTokens.size * 120) * 60).toInt()
    return matchedScore + coverageBonus
}

internal fun findClosestUnits(units: JsonArray, query: String): List<JsonObject> {
    if (query.isBlank()) return emptyList()

    return units.mapNotNull { element ->
        if (!element.isJsonObject) return@mapNotNull null
        val unit = element.asJsonObject
        val id = unit.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        val code = unit.get("unit_code")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        if (id.isBlank() || code.isBlank()) return@mapNotNull null

        val score = scoreUnitMatch(query, code)
        if (score <= 0) null else unit to score
    }
        .sortedWith(
            compareByDescending<Pair<JsonObject, Int>> { it.second }
                .thenBy { it.first.get("unit_code")?.takeUnless { value -> value.isJsonNull }?.asString.orEmpty() },
        )
        .take(3)
        .map { it.first }
}

internal fun findClosestParcels(parcels: JsonArray, query: String): List<JsonObject> {
    val candidates = parcels.mapNotNull { element ->
        if (!element.isJsonObject) return@mapNotNull null
        val parcel = element.asJsonObject
        val id = parcel.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        if (id.isBlank()) return@mapNotNull null
        parcel
    }

    if (query.isBlank()) {
        return candidates
            .sortedByDescending { it.get("received_at")?.takeUnless { value -> value.isJsonNull }?.asString.orEmpty() }
            .take(3)
    }

    return candidates.mapNotNull { parcel ->
        val searchableText = listOf(
            parcel.get("parcel_label")?.takeUnless { it.isJsonNull }?.asString,
            parcel.get("description")?.takeUnless { it.isJsonNull }?.asString,
            parcel.get("recipient_name")?.takeUnless { it.isJsonNull }?.asString,
            parcel.get("unit_code")?.takeUnless { it.isJsonNull }?.asString,
            parcel.get("courier_company")?.takeUnless { it.isJsonNull }?.asString,
            parcel.get("tracking_number")?.takeUnless { it.isJsonNull }?.asString,
        ).filterNotNull().filter { it.isNotBlank() }.joinToString(" ")

        val score = scoreUnitMatch(query, searchableText)
        if (score > 0) parcel to score else null
    }
        .sortedWith(
            compareByDescending<Pair<JsonObject, Int>> { it.second }
                .thenByDescending { it.first.get("received_at")?.takeUnless { value -> value.isJsonNull }?.asString.orEmpty() },
        )
        .take(3)
        .map { it.first }
}


@Composable
internal fun UnitSearchSelector(
    query: String,
    selectedUnitLabel: String,
    matches: List<JsonObject>,
    placeholder: String,
    onQueryChange: (String) -> Unit,
    onSelect: (JsonObject) -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(
            value = query,
            onValueChange = onQueryChange,
            label = { Text(tx("Search Unit", "搜索住宅单位")) },
            placeholder = { Text(if (selectedUnitLabel.isBlank()) placeholder else tx("Search another Unit", "搜索其他住宅单位")) },
            modifier = Modifier.fillMaxWidth(),
            singleLine = true,
            shape = RoundedCornerShape(13.dp),
            trailingIcon = {
                if (query.isBlank()) {
                    Icon(Icons.Outlined.Search, contentDescription = tx("Search Units", "搜索住宅单位"), tint = CvpmsTokens.Teal)
                } else {
                    IconButton(onClick = { onQueryChange("") }) {
                        Icon(Icons.Outlined.Close, contentDescription = tx("Clear search", "清除搜索"))
                    }
                }
            },
        )
        when {
            selectedUnitLabel.isNotBlank() -> {
                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(14.dp),
                    color = CvpmsTokens.Teal.copy(alpha = 0.09f),
                    border = BorderStroke(1.dp, CvpmsTokens.Teal.copy(alpha = 0.55f)),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 11.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Icon(Icons.Outlined.CheckCircle, contentDescription = null, tint = CvpmsTokens.Teal)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(tx("SELECTED UNIT", "已选择住宅单位"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                            Text(selectedUnitLabel, style = MaterialTheme.typography.titleSmall, color = CvpmsTokens.Navy, fontWeight = FontWeight.Bold)
                        }
                        TextButton(onClick = { onQueryChange("") }) { Text(tx("Change", "更换")) }
                    }
                }
            }
            query.isNotBlank() -> {
                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(14.dp),
                    color = MaterialTheme.colorScheme.surface,
                    border = BorderStroke(1.dp, CvpmsTokens.Teal.copy(alpha = 0.65f)),
                    tonalElevation = 1.dp,
                ) {
                    Column(
                        modifier = Modifier.padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(7.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(tx("MATCHING UNITS", "匹配的住宅单位"), style = MaterialTheme.typography.labelMedium, color = CvpmsTokens.Navy, fontWeight = FontWeight.Bold)
                            Spacer(Modifier.weight(1f))
                            Text(
                                tx("${matches.size} closest matches", "最接近的 ${matches.size} 个结果"),
                                style = MaterialTheme.typography.labelSmall,
                                color = CvpmsTokens.Teal,
                                fontWeight = FontWeight.SemiBold,
                            )
                        }
                        if (matches.isEmpty()) {
                            Text(
                                tx("No close match. Try a Block, Floor or Unit number.", "没有找到相近单位。请尝试输入楼栋、楼层或单位号码。"),
                                style = MaterialTheme.typography.bodySmall,
                                color = CvpmsTokens.SecondaryText,
                                modifier = Modifier.padding(vertical = 7.dp),
                            )
                        } else {
                            matches.forEachIndexed { index, unit ->
                                val code = unit.get("unit_code")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                Surface(
                                    modifier = Modifier.fillMaxWidth().clickable { onSelect(unit) },
                                    shape = RoundedCornerShape(11.dp),
                                    color = if (index == 0) CvpmsTokens.Teal.copy(alpha = 0.11f) else MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.55f),
                                ) {
                                    Row(
                                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 12.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(11.dp),
                                    ) {
                                        Surface(
                                            shape = RoundedCornerShape(8.dp),
                                            color = if (index == 0) CvpmsTokens.Teal else CvpmsTokens.Navy.copy(alpha = 0.10f),
                                        ) {
                                            Text(
                                                "${index + 1}",
                                                modifier = Modifier.padding(horizontal = 9.dp, vertical = 5.dp),
                                                color = if (index == 0) Color.White else CvpmsTokens.Navy,
                                                style = MaterialTheme.typography.labelMedium,
                                                fontWeight = FontWeight.Bold,
                                            )
                                        }
                                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                            Text(code, style = MaterialTheme.typography.titleSmall, color = CvpmsTokens.Navy, fontWeight = FontWeight.Bold)
                                            Text(
                                                if (index == 0) tx("Best match · Tap to select", "最符合 · 点击选择") else tx("Tap to select this Unit", "点击选择此住宅单位"),
                                                style = MaterialTheme.typography.labelSmall,
                                                color = CvpmsTokens.SecondaryText,
                                            )
                                        }
                                        Icon(Icons.Outlined.ArrowForward, contentDescription = tx("Select Unit", "选择住宅单位"), tint = CvpmsTokens.Teal)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
