package com.example.cvpms.ui.screens

import android.Manifest
import android.content.Context
import android.app.DatePickerDialog
import android.app.TimePickerDialog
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

@Composable
internal fun FeatureScreen(
    api: CvpmsApiClient,
    route: String,
    role: String,
    displayName: String,
    modifier: Modifier = Modifier,
    onNavigate: (String) -> Unit = {},
    onLogout: () -> Unit = {},
    initialNotificationEntityId: String = "",
    targetEntityRoute: String = "",
    targetEntityId: String = "",
    onTargetEntityHandled: () -> Unit = {},
    onNavigateToEntity: (String, String) -> Unit = { _, _ -> },
) {
    var response by remember(route) { mutableStateOf<JsonObject?>(null) }
    var loading by remember(route) { mutableStateOf(true) }
    var message by remember(route) { mutableStateOf("") }
    var successMessage by remember(route) { mutableStateOf("") }
    var messageIsError by remember(route) { mutableStateOf(false) }
    var searchQuery by remember(route) { mutableStateOf("") }
    var statusFilter by remember(route) { mutableStateOf("All") }
    var parcelTab by remember(route) { mutableStateOf("my") }
    var expandedDetailsRecordId by remember(route) { mutableStateOf("") }
    var focusRecordId by remember(route) { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var refreshKey by remember { mutableIntStateOf(0) }
    var showForm by remember { mutableStateOf(false) }
    var formSpec by remember { mutableStateOf<List<FieldSpec>>(emptyList()) }
    var formTitle by remember { mutableStateOf("") }
    var formEndpoint by remember { mutableStateOf("") }
    var qrPayload by remember { mutableStateOf("") }
    var qrVisitorName by remember { mutableStateOf("") }
    var qrExpiresAt by remember { mutableStateOf("") }
    var secretValue by remember { mutableStateOf("") }
    var secretTitle by remember { mutableStateOf("One-time code") }
    var secretDescription by remember { mutableStateOf("") }
    var actionItem by remember { mutableStateOf<JsonObject?>(null) }
    var actionMode by remember { mutableStateOf("") }
    var availableCollectors by remember { mutableStateOf(JsonArray()) }
    var availableHouseholdMembers by remember { mutableStateOf(JsonArray()) }
    var availableParcelResidents by remember { mutableStateOf(JsonArray()) }
    var availableParcelShares by remember { mutableStateOf(JsonArray()) }
    var showParcelDialog by remember { mutableStateOf(false) }
    var parcelUnits by remember { mutableStateOf(JsonArray()) }
    var showWalkInVisitorDialog by remember { mutableStateOf(false) }
    var visitorUnits by remember { mutableStateOf(JsonArray()) }
    var showCollectionPicker by remember { mutableStateOf(false) }
    var pendingCollectionParcels by remember { mutableStateOf(JsonArray()) }
    val scope = rememberCoroutineScope()
    val language = LocalCvpmsLanguage.current
    val visitorPassIdMissingMessage = tx("The visitor pass ID is missing.", "缺少访客通行证编号。")
    val visitorPassQrPayloadMissingMessage = tx(
        "The server regenerated the pass but did not return its QR payload. Refresh the pass record before continuing.",
        "服务器已重新生成通行证，但没有返回二维码内容。请先刷新通行证记录再继续。",
    )
    val parcelOtpMissingMessage = tx(
        "The server accepted OTP generation but did not return the one-time code. Do not share or guess a code; refresh the parcel and request a new one if needed.",
        "服务器已接受 OTP 生成请求，但没有返回一次性验证码。请勿猜测或分享验证码；如有需要，请刷新包裹后重新申请。",
    )
    val unitAccessKeyMissingMessage = tx(
        "The key was rotated but the response did not include the new key. Use Unit Management to retrieve the current key before sharing it.",
        "访问密钥已轮换，但响应没有包含新密钥。请前往单位管理重新取得当前密钥后再分享。",
    )
    val accountIdMissingMessage = tx("Account ID is missing.", "缺少账号 ID。")
    val residentUnitMissingMessage = tx("Resident or Unit ID is missing.", "缺少住户或住宅单位 ID。")
    val unitIdMissingMessage = tx("Unit ID is missing.", "缺少住宅单位 ID。")
    val context = LocalContext.current

    fun clearInlineMessage() {
        message = ""
        messageIsError = false
    }

    fun clearOperationFeedback() {
        clearInlineMessage()
        successMessage = ""
    }

    fun showInfo(value: String) {
        message = value
        messageIsError = false
    }

    fun showError(value: String) {
        message = value.ifBlank {
            if (language == "zh") "操作失败，请检查资料后重试。" else "The operation failed. Check the details and try again."
        }
        messageIsError = true
    }

    fun showSuccess(value: String) {
        successMessage = value.ifBlank {
            if (language == "zh") "操作成功。" else "Operation completed successfully."
        }
        clearInlineMessage()
    }

    fun appendSuccess(value: String) {
        successMessage = listOf(successMessage, value)
            .filter { it.isNotBlank() }
            .joinToString("\n")
        clearInlineMessage()
    }
    var selectedNotification by remember(route) { mutableStateOf<JsonObject?>(null) }
    var notificationQrLoading by remember { mutableStateOf(false) }
    // Reuse the same loading flow from Dashboard shortcuts and feature-page actions.
    fun openParcelDialog() {
        scope.launch {
            try {
                val unitResponse = api.get("units/")
                parcelUnits = unitResponse.getAsJsonArray("data") ?: JsonArray()
                showParcelDialog = true
            } catch (e: Exception) {
                showError(friendlyError(e, language))
            }
        }
    }

    fun openWalkInVisitorDialog() {
        scope.launch {
            try {
                val unitResponse = api.get("units/")
                visitorUnits = unitResponse.getAsJsonArray("data") ?: JsonArray()
                showWalkInVisitorDialog = true
            } catch (e: Exception) {
                showError(friendlyError(e, language))
            }
        }
    }

    fun openVisitorPassForm() {
        formTitle = "Create visitor pass"
        formEndpoint = "visitor-pre-approvals/"
        formSpec = emptyList()
        showForm = true
    }

    val endpoint = when (route) {
        "dashboard" -> "dashboard/summary/"
        "accounts" -> "admin/accounts/"
        "units" -> "units/"
        "residents" -> "residents/"
        "household" -> "household/overview/"
        "visitors" -> "visitors/"
        "preapprovals" -> "visitor-pre-approvals/"
        "parcels" -> "parcels/"
        "collections" -> "parcel-collections/"
        "notifications" -> "notifications/"
        "profile" -> "auth/me/"
        "qrvalidate" -> "visitors/"
        else -> "dashboard/summary/"
    }

    fun reload() { refreshKey += 1 }

    fun openNotification(item: JsonObject) {
        selectedNotification = item.deepCopy()
        val status = item.get("status")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        val id = item.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        val source = item.get("source")?.takeUnless { it.isJsonNull }?.asString.orEmpty().lowercase()
        if (status == "UNREAD" && id.isNotBlank() && source in setOf("user", "parcel")) {
            clearOperationFeedback()
            scope.launch {
                try {
                    val result = api.post("notifications/$source/$id/read/")
                    if (isSuccess(result)) {
                        selectedNotification = selectedNotification?.deepCopy()?.apply { addProperty("status", "READ") }
                        showSuccess(if (language == "zh") "通知已标为已读。" else "Notification marked as read.")
                        reload()
                    } else {
                        showError(responseMessage(result))
                    }
                } catch (error: Exception) {
                    showError(friendlyError(error, language))
                }
            }
        }
    }

    suspend fun submit(path: String, payload: JsonObject, onDone: (JsonObject) -> Unit = {}): Boolean {
        busy = true
        clearOperationFeedback()
        val parcelWorkflow = path.contains("parcels/") || path == "parcel-shares" || path.startsWith("parcel-shares/")
        fun localized(value: String): String =
            if (parcelWorkflow) localizeParcelOtpMessage(value, language) else value
        return try {
            val res = api.post(path, payload)
            val resultMessage = localized(responseMessage(res))
            if (isSuccess(res)) {
                showSuccess(resultMessage)
                onDone(res.get("data")?.takeIf { it.isJsonObject }?.asJsonObject ?: JsonObject())
                reload()
                true
            } else {
                showError(resultMessage)
                false
            }
        } catch (e: Exception) {
            showError(localized(friendlyError(e, language)))
            if (e is SessionExpiredException) onLogout()
            false
        } finally {
            busy = false
        }
    }

    suspend fun submitPatch(path: String, payload: JsonObject): Boolean {
        busy = true
        clearOperationFeedback()
        return try {
            val res = api.patch(path, payload)
            val resultMessage = responseMessage(res)
            if (isSuccess(res)) {
                showSuccess(resultMessage)
                reload()
                true
            } else {
                showError(resultMessage)
                false
            }
        } catch (e: Exception) {
            showError(friendlyError(e, language))
            if (e is SessionExpiredException) onLogout()
            false
        } finally {
            busy = false
        }
    }

    var consumedInitialNotification by remember(initialNotificationEntityId) { mutableStateOf(false) }

    LaunchedEffect(route, refreshKey) {
        loading = true
        clearInlineMessage()
        response = try {
            api.get(endpoint)
        } catch (e: Exception) {
            showError(friendlyError(e, language))
            if (e is SessionExpiredException) onLogout()
            null
        }
        loading = false
    }

    LaunchedEffect(route, loading, response, targetEntityRoute, targetEntityId) {
        if (route != targetEntityRoute || loading || targetEntityId.isBlank()) return@LaunchedEffect
        val rows = response?.get("data")?.takeIf { it.isJsonArray }?.asJsonArray
        val matching = rows?.firstOrNull { row ->
            row.isJsonObject && row.asJsonObject.get("id")?.takeUnless { it.isJsonNull }?.asString == targetEntityId
        }?.takeIf { it.isJsonObject }?.asJsonObject
        if (matching != null) {
            focusRecordId = targetEntityId
            expandedDetailsRecordId = targetEntityId
            statusFilter = "All"
            if (route == "parcels" && role == "RESIDENT") {
                parcelTab = if (matching.get("is_owner")?.asBoolean == true) "my" else "shared"
            }
        } else {
            showError("This record is no longer available. / 这条记录已不存在或你目前无权查看。")
        }
        onTargetEntityHandled()
    }

    LaunchedEffect(route, loading, response, initialNotificationEntityId) {
        if (route != "notifications" || loading || consumedInitialNotification || initialNotificationEntityId.isBlank()) return@LaunchedEffect
        val rows = response?.get("data")?.takeIf { it.isJsonArray }?.asJsonArray ?: return@LaunchedEffect
        val matching = rows.firstOrNull { row ->
            row.isJsonObject && row.asJsonObject.get("related_entity_id")?.takeUnless { it.isJsonNull }?.asString == initialNotificationEntityId
        }?.takeIf { it.isJsonObject }?.asJsonObject
        if (matching != null) {
            consumedInitialNotification = true
            openNotification(matching)
        }
    }

    LaunchedEffect(actionMode, actionItem) {
        clearInlineMessage()
        if (actionMode == "verify_collection" && actionItem != null) {
            try {
                availableCollectors = api.parcelCollectors(actionItem!!.get("id").asString)
            } catch (e: Exception) {
                availableCollectors = JsonArray()
                showError(friendlyError(e, language))
            }
        } else if (actionMode == "share_parcel") {
            try {
                val householdResponse = api.get("household/overview/")
                availableHouseholdMembers = householdResponse.getAsJsonObject("data")?.getAsJsonArray("members") ?: JsonArray()
            } catch (e: Exception) {
                availableHouseholdMembers = JsonArray()
                showError(friendlyError(e, language))
            }
        } else if (actionMode == "assign_parcel_owner" && actionItem != null) {
            try {
                availableParcelResidents = api.unitResidents(actionItem!!.get("residential_units_id")?.asString.orEmpty())
            } catch (e: Exception) {
                availableParcelResidents = JsonArray()
                showError(friendlyError(e, language))
            }
        } else if (actionMode == "manage_parcel_shares" && actionItem != null) {
            try {
                val shareResponse = api.get("parcels/${actionItem!!.get("id").asString}/shares/")
                availableParcelShares = shareResponse.getAsJsonArray("data") ?: JsonArray()
            } catch (e: Exception) {
                availableParcelShares = JsonArray()
                showError(friendlyError(e, language))
            }
        }
    }

    val createAction: (() -> Unit)? = when (route) {
        "accounts" -> null
        "units" -> if (role == "ADMIN") ({ formTitle = "Create residential unit"; formEndpoint = "units/"; formSpec = listOf(FieldSpec("block", "Block / Building"), FieldSpec("floor_label", "Floor label (optional)", required = false), FieldSpec("unit_number", "Unit number")); showForm = true }) else null
        "household" -> null
        "visitors" -> if (role == "GUARD") ({ openWalkInVisitorDialog() }) else null
        "preapprovals" -> if (role == "RESIDENT") ({
            formTitle = "Create visitor pass"
            formEndpoint = "visitor-pre-approvals/"
            formSpec = emptyList()
            showForm = true
        }) else null
        "parcels" -> if (role == "GUARD") ({ openParcelDialog() }) else null
        else -> null
    }

    Column(modifier.background(MaterialTheme.colorScheme.background).padding(horizontal = 16.dp, vertical = 14.dp)) {
        if (successMessage.isNotBlank()) {
            PremiumMessageStrip(successMessage, isSuccess = true)
            Spacer(Modifier.height(8.dp))
        }
        when (route) {
            "dashboard" -> DashboardScreen(
                response, role, displayName, loading, message,
                messageIsError = messageIsError,
                onRetry = { reload() },
                onNavigate = { target ->
                    when (target) {
                        "action_receive_parcel" -> openParcelDialog()
                        "action_register_walk_in" -> openWalkInVisitorDialog()
                        "action_verify_collection" -> {
                            scope.launch {
                                try {
                                    val collectionResponse = api.get("collections/")
                                    val rows = collectionResponse.getAsJsonArray("data") ?: JsonArray()
                                    pendingCollectionParcels = JsonArray().apply {
                                        rows.filter { it.isJsonObject && it.asJsonObject.get("status")?.asString == "AWAITING_COLLECTION" }
                                            .forEach { add(it.deepCopy()) }
                                    }
                                    when (pendingCollectionParcels.size()) {
                                        0 -> showInfo("No parcels are currently awaiting collection.")
                                        1 -> {
                                            actionItem = pendingCollectionParcels[0].asJsonObject
                                            actionMode = "verify_collection"
                                        }
                                        else -> showCollectionPicker = true
                                    }
                                } catch (e: Exception) { showError(friendlyError(e, language)) }
                            }
                        }
                        "action_create_visitor_pass" -> openVisitorPassForm()
                        else -> onNavigate(target)
                    }
                },
            )
            "qrvalidate" -> PremiumQrValidationScreen(
                api = api,
                message = message,
                messageIsError = messageIsError,
                onMessage = { showInfo(it) },
                onError = { clearOperationFeedback(); showError(it) },
                onSuccess = { showSuccess(it) },
                onRefresh = { reload() },
            )
            "profile" -> ProfileContent(
                response, loading, message,
                onEditProfile = { actionMode = "edit_profile"; actionItem = JsonObject() },
                onChangePassword = { actionMode = "change_password"; actionItem = JsonObject() },
                onChangeUnit = { actionMode = "change_unit"; actionItem = JsonObject() },
                onLogout = onLogout,
            )
            "household" -> HouseholdContent(
                response = response,
                loading = loading,
                message = message,
                onRetry = { reload() },
            )
            else -> {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(routeTitle(route, role), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy)
                        routeSubtitle(route, role).takeIf { it.isNotBlank() }?.let {
                            Text(it, style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.SecondaryText)
                        }
                    }
                    if (role == "ADMIN" && route in setOf("units", "residents")) {
                        val targetRoute = if (route == "units") "residents" else "units"
                        val targetLabel = if (route == "units") tx("Residents", "住户") else tx("Units", "住宅单位")
                        OutlinedButton(onClick = { onNavigate(targetRoute) }, shape = RoundedCornerShape(12.dp)) {
                            Text(targetLabel)
                        }
                    }
                    if (route == "notifications") {
                        TextButton(onClick = {
                            scope.launch { submit("notifications/read-all/", JsonObject()) }
                        }) { Text(tx("Mark all read","全部标为已读")) }
                    }
                    createAction?.let {
                        Button(onClick = it, shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy), contentPadding = PaddingValues(horizontal = 13.dp, vertical = 10.dp)) {
                            Icon(Icons.Outlined.Add, null, modifier = Modifier.size(18.dp)); Spacer(Modifier.width(5.dp)); Text(tx("Add","新增"))
                        }
                    }
                }
                Spacer(Modifier.height(12.dp))
                if (message.isNotBlank()) PremiumMessageStrip(message, isError = messageIsError)
                when {
                    loading -> Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = CvpmsTokens.Teal) }
                    response == null -> PremiumEmptyState("Unable to load records", message.ifBlank { "Check your Supabase connection and try again." }, onRetry = { reload() })
                    else -> {
                        val data = response?.get("data")
                        val rows = data?.takeIf { it.isJsonArray }?.asJsonArray ?: JsonArray()
                        if (route == "profile") ProfileContent(response, false, message, onEditProfile = { actionMode = "edit_profile"; actionItem = JsonObject() }, onChangePassword = { actionMode = "change_password"; actionItem = JsonObject() }, onChangeUnit = { actionMode = "change_unit"; actionItem = JsonObject() }, onLogout = onLogout)
                        else if (rows.size() == 0) PremiumEmptyState(
                            when {
                                route == "collections" && role == "GUARD" -> "No parcels to verify"
                                route == "collections" && role == "RESIDENT" -> "No collection history"
                                route == "notifications" -> "No notifications yet"
                                else -> "No records yet"
                            },
                            emptyDescription(route, role),
                            onRetry = { reload() },
                        )
                        else {
                            OutlinedTextField(
                                value = searchQuery,
                                onValueChange = { searchQuery = it; focusRecordId = "" },
                                modifier = Modifier.fillMaxWidth(),
                                singleLine = true,
                                shape = RoundedCornerShape(13.dp),
                                leadingIcon = { Icon(Icons.Outlined.Search, null, tint = CvpmsTokens.SecondaryText) },
                                placeholder = {
                                    Text(when {
                                        route == "collections" && role == "GUARD" ->
                                            tx("Search parcel, Resident, Unit or tracking number", "搜索包裹名称、住户、单位或物流单号")
                                        route == "collections" ->
                                            tx("Search collection records", "搜索领取记录")
                                        route == "units" ->
                                            tx("Search Units", "搜索住宅单位")
                                        route == "residents" ->
                                            tx("Search Residents", "搜索住户资料")
                                        else -> tx("Search ") + routeTitle(route, role).lowercase()
                                    })
                                },
                                colors = OutlinedTextFieldDefaults.colors(
                                    focusedBorderColor = CvpmsTokens.Blue,
                                    unfocusedBorderColor = CvpmsTokens.Border,
                                    focusedContainerColor = CvpmsTokens.Surface,
                                    unfocusedContainerColor = CvpmsTokens.Surface,
                                ),
                            )
                            val filterOptions = when (route) {
                                "notifications" -> listOf("All", "Unread", "Read")
                                "accounts", "residents" -> listOf("All", "Pending Approval", "Active", "Inactive", "Rejected")
                                "units" -> listOf("All", "Active", "Inactive")
                                "visitors" -> listOf("All", "Checked In", "Checked Out")
                                "preapprovals" -> listOf("All", "Pending", "Active", "Used", "Expired", "Cancelled", "Rejected")
                                "parcels" -> if (role == "RESIDENT") {
                                    listOf("All", "Awaiting Collection", "Collected")
                                } else {
                                    listOf("All", "Awaiting Collection", "Collected", "Returned")
                                }
                                "collections" -> if (role == "GUARD") {
                                    listOf("All", "Awaiting Collection")
                                } else {
                                    listOf("All", "Collected")
                                }
                                else -> emptyList()
                            }
                            if (filterOptions.isNotEmpty()) {
                                Row(
                                    modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    filterOptions.forEach { option ->
                                        FilterChip(
                                            selected = statusFilter == option,
                                            onClick = { statusFilter = option },
                                            label = { Text(tx(option)) },
                                            shape = RoundedCornerShape(50),
                                            colors = FilterChipDefaults.filterChipColors(
                                                selectedContainerColor = CvpmsTokens.Navy,
                                                selectedLabelColor = Color.White,
                                            ),
                                        )
                                    }
                                }
                            }
                            if (focusRecordId.isNotBlank()) {
                                TextButton(
                                    onClick = { focusRecordId = ""; expandedDetailsRecordId = "" },
                                    contentPadding = PaddingValues(horizontal = 4.dp, vertical = 0.dp),
                                ) { Text(tx("Show all records", "显示全部记录")) }
                            }
                            if (route == "parcels" && role == "RESIDENT") {
                                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    FilterChip(
                                        selected = parcelTab == "my",
                                        onClick = { parcelTab = "my" },
                                        label = { Text(tx("My Parcels","我的包裹")) },
                                        shape = RoundedCornerShape(50),
                                    )
                                    FilterChip(
                                        selected = parcelTab == "shared",
                                        onClick = { parcelTab = "shared" },
                                        label = { Text(tx("Shared With Me","与我共享")) },
                                        shape = RoundedCornerShape(50),
                                    )
                                }
                            }
                            val filteredRows = rows.toList().filter { element ->
                                if (!element.isJsonObject) false
                                else {
                                    val item = element.asJsonObject
                                    val searchableText = when {
                                        route == "notifications" ->
                                            listOf("title", "message", "created_at").mapNotNull { key -> item.displayText(key) }.joinToString(" ")
                                        route == "parcels" && role == "RESIDENT" ->
                                            listOf("parcel_label", "courier_company", "tracking_number", "description", "unit_code", "status")
                                                .mapNotNull { key -> item.displayText(key) }.joinToString(" ")
                                        else -> item.toString()
                                    }
                                    val matchesQuery = if (focusRecordId.isNotBlank()) {
                                        item.get("id")?.takeUnless { it.isJsonNull }?.asString == focusRecordId
                                    } else {
                                        searchQuery.isBlank() || searchableText.contains(searchQuery.trim(), ignoreCase = true)
                                    }
                                    val matchesParcelTab = route != "parcels" || role != "RESIDENT" ||
                                        if (parcelTab == "my") item.get("is_owner")?.asBoolean == true
                                        else item.get("is_shared_with_me")?.asBoolean == true
                                    val status = item.get("status")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                    val matchesStatus = matchesRecordStatusFilter(route, role, statusFilter, status)
                                    matchesQuery && matchesStatus && matchesParcelTab
                                }
                            }
                            if (filteredRows.isEmpty()) {
                                PremiumEmptyState(
                                    when {
                                        route == "collections" -> "No matching parcels"
                                        route == "notifications" -> "No matching notifications"
                                        else -> "No matching records"
                                    },
                                    when {
                                        route == "collections" -> "Try another parcel name, Resident, Unit or tracking number."
                                        route == "notifications" -> "Try another notification title or message."
                                        else -> "Try a different search term or select another status filter."
                                    },
                                    onRetry = { searchQuery = ""; statusFilter = "All"; focusRecordId = "" },
                                )
                            } else LazyColumn(
                                Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(10.dp),
                                contentPadding = PaddingValues(bottom = 20.dp),
                            ) {
                                items(filteredRows, key = { row ->
                                    if (row.isJsonObject) row.asJsonObject.get("id")?.asString ?: row.hashCode().toString()
                                    else row.hashCode().toString()
                                }) { element ->
                                    if (element.isJsonObject) {
                                        val item = element.asJsonObject
                                        PremiumDataRecordCard(
                                            item = item,
                                            route = route,
                                            role = role,
                                            detailsExpanded = isDetailsRecordExpanded(route, item, expandedDetailsRecordId),
                                            onToggleDetails = {
                                                expandedDetailsRecordId = toggleDetailsRecordKey(route, item, expandedDetailsRecordId)
                                            },
                                            onLoadUnitMembers = { unitId, onLoaded ->
                                                scope.launch { onLoaded(runCatching { api.unitResidentsForDetails(unitId) }) }
                                            },
                                            onLoadParcelShares = { parcelId, onLoaded ->
                                                scope.launch { onLoaded(runCatching { api.parcelShares(parcelId) }) }
                                            },
                                            onAction = { mode -> actionItem = item; actionMode = mode },
                                            onClick = { if (route == "notifications") openNotification(item) },
                                            onRevealUnitKey = { unitId, onKeyLoaded ->
                                                scope.launch {
                                                    val keyValue = try {
                                                        val keyResponse = api.get("units/$unitId/access-key/")
                                                        keyResponse.getAsJsonObject("data")
                                                            ?.get("unit_access_key")
                                                            ?.takeUnless { it.isJsonNull }
                                                            ?.asString.orEmpty()
                                                    } catch (error: Exception) {
                                                        showError(friendlyError(error, language))
                                                        ""
                                                    }
                                                    onKeyLoaded(keyValue)
                                                }
                                            },
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                if (route == "accounts" && role == "ADMIN") {
                    }
                if (route == "parcels" && role == "GUARD") {
                    }
                        if (route == "notifications") {
                    }
            }
        }
    }

    if (showCollectionPicker) {
        PendingCollectionPickerDialog(
            parcels = pendingCollectionParcels,
            onDismiss = { showCollectionPicker = false },
            onSelect = { parcel ->
                actionItem = parcel
                actionMode = "verify_collection"
                showCollectionPicker = false
            },
        )
    }

    if (showWalkInVisitorDialog) {
        WalkInVisitorDialog(
            units = visitorUnits,
            busy = busy,
            errorMessage = message,
            onDismiss = { showWalkInVisitorDialog = false; clearInlineMessage() },
            onSubmit = { payload ->
                scope.launch {
                    if (submit("visitors/", payload)) {
                        showWalkInVisitorDialog = false
                        clearInlineMessage()
                    }
                }
            },
        )
    }

    if (showParcelDialog) {
        ParcelReceiveDialog(
            units = parcelUnits,
            busy = busy,
            loadResidents = { unitId -> api.unitResidents(unitId) },
            errorMessage = message,
            onDismiss = { showParcelDialog = false; clearInlineMessage() },
            onSubmit = { payload ->
                scope.launch {
                    if (submit("parcels/", payload)) {
                        showParcelDialog = false
                        clearInlineMessage()
                    }
                }
            },
        )
    }

    if (showForm && formEndpoint == "visitor-pre-approvals/") {
        VisitorPassFormDialog(
            busy = busy,
            errorMessage = message,
            onDismiss = { showForm = false; clearInlineMessage() },
            onSubmit = { payload ->
                scope.launch {
                    val submitted = submit(formEndpoint, payload) { data ->
                        qrPayload = data.get("pass_payload")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        qrVisitorName = data.get("visitor_name")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        qrExpiresAt = formatVisitorDateTime(data.get("expires_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty())
                    }
                    if (submitted) { showForm = false; clearInlineMessage() }
                }
            },
        )
    } else if (showForm) {
        CvpmsFormDialog(title = formTitle, fields = formSpec, busy = busy, errorMessage = message, onDismiss = { showForm = false; clearInlineMessage() }, onSubmit = { payload ->
            scope.launch {
                val submitted = submit(formEndpoint, payload) { data ->
                    if (formEndpoint == "units/" && data.has("unit_access_key")) {
                        secretTitle = "New Unit Access Key"
                        secretDescription = "Stored in the private server-side key store with a verification hash. Only Admins can reveal it in Unit Management; share it only with this Unit's Residents."
                        secretValue = data.get("unit_access_key").asString
                    }
                    if (formEndpoint == "parcels/" && data.get("collection_otp")?.takeUnless { it.isJsonNull } != null) {
                        secretTitle = "Parcel collection OTP"
                        secretDescription = "The Resident generates and keeps their own collection OTP."
                        secretValue = data.get("collection_otp").asString
                    }
                }
                if (submitted) {
                    showForm = false
                    clearInlineMessage()
                }
            }
        })
    }

    if (actionItem != null && actionMode.isNotBlank()) {
        when (actionMode) {
            "approve_guard" -> ConfirmActionDialog(
                "Approve as Guard?",
                "This account will gain Guard access and will not be linked to a Unit.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    val authUserId = actionItem?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    if (authUserId.isBlank()) {
                        showError(accountIdMissingMessage)
                    } else if (submit("admin/accounts/$authUserId/approval/", jsonObject("action" to "approve_guard"))) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "remove_resident_from_unit" -> ConfirmActionDialog(
                "Remove Resident from this Unit?",
                "Ends this Unit membership; the account and history remain. Pending parcels become unassigned, shares and unused OTPs are revoked, and the Unit Access Key is rotated.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    val residentId = actionItem?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    val unitId = actionItem?.get("residential_units_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    if (residentId.isBlank() || unitId.isBlank()) {
                        showError(residentUnitMissingMessage)
                    } else {
                        val completed = submit("residents/$residentId/remove-from-unit/", jsonObject("residential_units_id" to unitId)) { data ->
                            val newKey = data.get("unit_access_key")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                            val unassigned = data.get("unassigned_parcels")?.takeUnless { it.isJsonNull }?.asInt ?: 0
                            if (newKey.isNotBlank()) {
                                secretTitle = "New Unit Access Key"
                                secretDescription = "Old key invalid. Save the new key and share it only with remaining Unit Residents. Parcels returned to staff: $unassigned."
                                secretValue = newKey
                            } else {
                                appendSuccess("Resident removed. The Unit is inactive, so its existing key was revoked; no new key was generated.")
                            }
                        }
                        if (completed) {
                            actionItem = null
                            actionMode = ""
                        }
                    }
                }
            }
            "block_resident" -> ConfirmActionDialog(
                tx("Block this Resident?", "封锁此住户？"),
                tx(
                    "This Resident will no longer be able to sign in or access CVPMS. Their Unit membership and existing records will remain.",
                    "此住户将无法登录或使用 CVPMS，但会保留原有住宅单位关联及记录。"
                ),
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    val residentId = actionItem?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    if (residentId.isBlank()) {
                        showError(accountIdMissingMessage)
                    } else if (submit("admin/accounts/$residentId/status/", jsonObject("action" to "deactivate", "role" to "RESIDENT"))) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "unblock_resident" -> ConfirmActionDialog(
                tx("Unblock this Resident?", "解除此住户的封锁？"),
                tx(
                    "This Resident will regain access to CVPMS using the existing Unit membership.",
                    "此住户将恢复 CVPMS 访问权限，并保留原有住宅单位关联。"
                ),
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    val residentId = actionItem?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    if (residentId.isBlank()) {
                        showError(accountIdMissingMessage)
                    } else if (submit("admin/accounts/$residentId/status/", jsonObject("action" to "activate", "role" to "RESIDENT"))) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "deactivate" -> ConfirmActionDialog(
                "Deactivate this account?",
                "This user will no longer be able to access protected API functions.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    val authUserId = actionItem?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    val accountRole = actionItem?.get("role")?.takeUnless { it.isJsonNull }?.asString ?: "RESIDENT"
                    if (authUserId.isBlank()) {
                        showError(accountIdMissingMessage)
                    } else if (submit("admin/accounts/$authUserId/status/", jsonObject("action" to "deactivate", "role" to accountRole))) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "activate" -> ConfirmActionDialog(
                "Reactivate this account?",
                "The account will regain access according to its assigned role.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    val authUserId = actionItem?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    val accountRole = actionItem?.get("role")?.takeUnless { it.isJsonNull }?.asString ?: "RESIDENT"
                    if (authUserId.isBlank()) {
                        showError(accountIdMissingMessage)
                    } else if (submit("admin/accounts/$authUserId/status/", jsonObject("action" to "activate", "role" to accountRole))) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "unit_deactivate", "unit_activate" -> {
                val targetStatus = if (actionMode == "unit_deactivate") "INACTIVE" else "ACTIVE"
                val deactivating = targetStatus == "INACTIVE"
                ConfirmActionDialog(
                    tx(
                        if (deactivating) "Deactivate this Unit?" else "Activate this Unit?",
                        if (deactivating) "停用此住宅单位？" else "启用此住宅单位？",
                    ),
                    tx(
                        if (deactivating) {
                            "Deactivating this Unit cancels all outstanding Visitor PreApprovals and QR passes for the Unit, and stops new visitor passes and parcel intake. Existing Resident memberships are kept."
                        } else {
                            "Reactivating this Unit allows eligible Residents to create new visitor passes and Guards to register parcels again. Previously cancelled QR passes are not restored."
                        },
                        if (deactivating) {
                            "停用此单位会取消该单位所有尚未完成的访客预批准及二维码通行证，并停止新访客通行证和包裹登记。现有住户成员关系会保留。"
                        } else {
                            "重新启用单位后，符合条件的住户可再次创建访客通行证，保安也可登记新包裹。此前已取消的二维码通行证不会恢复。"
                        },
                    ),
                    onDismiss = { actionItem = null; actionMode = "" },
                    busy = busy,
                    message = message,
                ) {
                    scope.launch {
                        val unitId = actionItem?.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        if (unitId.isBlank()) {
                            showError(unitIdMissingMessage)
                        } else {
                            val completed = submitPatch("units/$unitId/", JsonObject().apply {
                                addProperty("status", targetStatus)
                                addProperty("block", actionItem?.get("block")?.asString.orEmpty())
                                addProperty("unit_number", actionItem?.get("unit_number")?.asString.orEmpty())
                                addProperty("floor_label", actionItem?.get("floor_label")?.asString.orEmpty())
                            })
                            if (completed) {
                                actionItem = null
                                actionMode = ""
                            }
                        }
                    }
                }
            }
            "checkout" -> ConfirmActionDialog(
                "Check visitor out?",
                "This records the visitor's departure time.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    val completed = submit("visitors/${actionItem!!.get("id").asString}/check-out/", JsonObject())
                    if (completed) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "show_visitor_qr" -> {
                qrPayload = actionItem?.get("qr_payload")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                qrVisitorName = actionItem?.get("visitor_name")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                qrExpiresAt = formatVisitorDateTime(actionItem?.get("expires_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty())
                actionItem = null
                actionMode = ""
            }
            "regenerate_visitor_qr" -> ConfirmActionDialog(
                "Regenerate visitor pass QR?",
                "The current QR token will be replaced; the previous QR must no longer be used.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    val passId = actionItem?.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    val visitorName = actionItem?.get("visitor_name")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    if (passId.isBlank()) {
                        showError(visitorPassIdMissingMessage)
                    } else {
                        var regeneratedPayload = ""
                        val completed = submit("visitor-pre-approvals/$passId/regenerate/", JsonObject()) { data ->
                            regeneratedPayload = data.get("pass_payload")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                            if (regeneratedPayload.isNotBlank()) {
                                qrPayload = regeneratedPayload
                                qrVisitorName = visitorName
                                qrExpiresAt = formatVisitorDateTime(data.get("expires_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty())
                            }
                        }
                        if (completed && regeneratedPayload.isNotBlank()) {
                            actionItem = null
                            actionMode = ""
                        } else if (completed) {
                            showError(visitorPassQrPayloadMissingMessage)
                        }
                    }
                }
            }
            "cancel_pass" -> ConfirmActionDialog(
                "Cancel visitor pass?",
                "A cancelled QR pass can no longer be used.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    val completed = submit("visitor-pre-approvals/${actionItem!!.get("id").asString}/cancel/", JsonObject())
                    if (completed) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "manage_parcel_shares" -> ManageParcelSharesDialog(
                shares = availableParcelShares,
                busy = busy,
                errorMessage = message,
                onDismiss = { actionItem = null; actionMode = "" },
                onRevoke = { shareId ->
                    scope.launch {
                        if (submit("parcel-shares/$shareId/revoke/", JsonObject())) {
                            clearInlineMessage()
                            val currentParcelId = actionItem?.get("id")?.asString.orEmpty()
                            if (currentParcelId.isNotBlank()) {
                                try {
                                    val shareResponse = api.get("parcels/$currentParcelId/shares/")
                                    if (isSuccess(shareResponse)) {
                                        availableParcelShares = shareResponse.getAsJsonArray("data") ?: JsonArray()
                                    } else {
                                        showError(responseMessage(shareResponse))
                                    }
                                } catch (error: Exception) {
                                    showError(friendlyError(error, language))
                                }
                            }
                        }
                    }
                },
            )
            "assign_parcel_owner" -> AssignParcelOwnerDialog(
                residents = availableParcelResidents,
                busy = busy,
                errorMessage = message,
                onDismiss = { actionItem = null; actionMode = "" },
            ) { residentId ->
                scope.launch {
                    if (submit("parcels/${actionItem!!.get("id").asString}/assign-owner/", jsonObject("recipient_profiles_id" to residentId))) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "generate_parcel_otp" -> ConfirmActionDialog(
                "Generate your personal collection code?",
                "Replaces any unused code. Only you can view this new OTP.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    var generatedOtp = ""
                    val completed = submit("parcels/${actionItem!!.get("id").asString}/generate-otp/", JsonObject()) { data ->
                        generatedOtp = data.get("collection_otp")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        if (generatedOtp.isNotBlank()) {
                            secretTitle = "Your parcel collection OTP"
                            secretDescription = "Only you can use this OTP. It expires after 15 minutes and is invalidated when refreshed, revoked or collected. It is shown once here and is never stored in Notifications."
                            secretValue = generatedOtp
                        }
                    }
                    if (completed && generatedOtp.isNotBlank()) {
                        actionItem = null
                        actionMode = ""
                    } else if (completed) {
                        showError(parcelOtpMissingMessage)
                    }
                }
            }
            "rotate_unit_key" -> ConfirmActionDialog(
                "Generate a new Unit Access Key?",
                "The old key stops working immediately. Existing Residents remain active; reveal the new key in Unit Management.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    var generatedKey = ""
                    val completed = submit("units/${actionItem!!.get("id").asString}/rotate-key/", JsonObject()) { data ->
                        generatedKey = data.get("unit_access_key")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        if (generatedKey.isNotBlank()) {
                            secretTitle = "New Unit Access Key"
                            secretDescription = "Save this new key for Unit Residents. The previous key is no longer valid."
                            secretValue = generatedKey
                        }
                    }
                    if (completed && generatedKey.isNotBlank()) {
                        actionItem = null
                        actionMode = ""
                    } else if (completed) {
                        showError(unitAccessKeyMissingMessage)
                    }
                }
            }
            "revoke_unit_key" -> ConfirmActionDialog(
                "Revoke this Unit Access Key?",
                "New Residents cannot join until a new key is generated. Existing memberships remain active.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    if (submit("units/${actionItem!!.get("id").asString}/revoke-key/", JsonObject())) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "share_parcel" -> ShareParcelDialog(
                members = availableHouseholdMembers,
                ownerUserId = actionItem?.get("recipient_profiles_id")?.asString.orEmpty(),
                unitId = actionItem?.get("residential_units_id")?.asString.orEmpty(),
                busy = busy,
                errorMessage = message,
                onDismiss = { actionItem = null; actionMode = "" },
            ) { memberId ->
                scope.launch {
                    if (submit("parcel-shares/", jsonObject(
                        "parcels_id" to actionItem!!.get("id").asString,
                        "shared_with_profiles_id" to memberId,
                    ))) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "revoke_parcel_share" -> ConfirmActionDialog(
                "Revoke parcel access?",
                "This member immediately loses parcel access; unused delegated OTPs are revoked.",
                onDismiss = { actionItem = null; actionMode = "" },
                busy = busy,
                message = message,
            ) {
                scope.launch {
                    if (submit("parcel-shares/${actionItem!!.get("share_id").asString}/revoke/", JsonObject())) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "verify_collection" -> VerifyCollectionDialog(
                parcel = actionItem,
                collectors = availableCollectors,
                busy = busy,
                message = message,
                onDismiss = { actionItem = null; actionMode = "" },
            ) { collectorId, code ->
                scope.launch {
                    val completed = submit("parcels/${actionItem!!.get("id").asString}/verify-collection/", jsonObject("collector_profiles_id" to collectorId, "code" to code))
                    if (completed) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "change_password" -> ChangePasswordDialog(busy = busy, errorMessage = message, onDismiss = { actionItem = null; actionMode = "" }) { old, new ->
                scope.launch {
                    if (submit("auth/change-password/", jsonObject("old_password" to old, "new_password" to new))) {
                        actionItem = null
                        actionMode = ""
                    }
                }
            }
            "change_unit" -> ChangeUnitDialog(
                api = api,
                busy = busy,
                errorMessage = message,
                onDismiss = { actionItem = null; actionMode = "" },
                onConfirm = { key ->
                    scope.launch {
                        if (submit("resident/change-unit/", jsonObject("unit_access_key" to key))) {
                            actionItem = null
                            actionMode = ""
                        }
                    }
                },
            )
            "edit_profile" -> EditProfileDialog(
                initialName = userField(response, "display_name"),
                initialPhone = userField(response, "phone"),
                busy = busy,
                errorMessage = message,
                onDismiss = { actionItem = null; actionMode = "" },
                onConfirm = { name, phone ->
                    scope.launch {
                        if (submitPatch("auth/me/", jsonObject("display_name" to name, "phone" to phone))) {
                            actionItem = null
                            actionMode = ""
                        }
                    }
                }
            )
        }
    }

    if (selectedNotification != null) {
        val notification = selectedNotification!!
        val notificationType = notification.get("notification_type")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        val relatedEntityId = notification.get("related_entity_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        val notificationSource = notification.get("source")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
        val destinationRoute = notificationDestination(notificationSource, notificationType)
        val visitorPassNotification = notificationType.startsWith("visitor_pass_")
        val qrUnavailableMessage = tx("This QR pass is no longer available or cannot be recovered.", "此二维码已不可用或无法恢复。")
        AlertDialog(
            onDismissRequest = { selectedNotification = null },
            title = { Text(displayOrDash(notification.get("title")?.takeUnless { it.isJsonNull }?.asString ?: tx("Notification details", "通知详情"))) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(displayOrDash(notification.get("message")?.takeUnless { it.isJsonNull }?.asString))
                    val createdAt = notification.get("created_at")?.takeUnless { it.isJsonNull }?.asString
                    val status = notification.get("status")?.takeUnless { it.isJsonNull }?.asString
                    Text(tx("Notification time", "通知时间") + ": " + displayOrDash(createdAt), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(tx("Status", "状态") + ": " + displayOrDash(status), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (notificationQrLoading) LinearProgressIndicator(Modifier.fillMaxWidth())
                }
            },
            confirmButton = {
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    if (visitorPassNotification && relatedEntityId.isNotBlank()) {
                        TextButton(
                            enabled = !notificationQrLoading,
                            onClick = {
                                scope.launch {
                                    notificationQrLoading = true
                                    try {
                                        val passResponse = api.get("visitor-pre-approvals/")
                                        val passes = passResponse.get("data")?.takeIf { it.isJsonArray }?.asJsonArray ?: JsonArray()
                                        val pass = passes.firstOrNull { row ->
                                            row.isJsonObject && row.asJsonObject.get("id")?.takeUnless { it.isJsonNull }?.asString == relatedEntityId
                                        }?.takeIf { it.isJsonObject }?.asJsonObject
                                        var token = pass?.get("qr_payload")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                        val visitorName = pass?.get("visitor_name")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                        var expiry = pass?.get("expires_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                        var regenerationError = ""
                                        if (token.isBlank() && pass?.get("can_regenerate_qr")?.asBoolean == true) {
                                            clearOperationFeedback()
                                            val refreshed = api.post("visitor-pre-approvals/$relatedEntityId/regenerate/")
                                            if (isSuccess(refreshed)) {
                                                val data = refreshed.get("data")?.takeIf { it.isJsonObject }?.asJsonObject
                                                token = data?.get("pass_payload")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                                if (expiry.isBlank()) expiry = data?.get("expires_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                                if (token.isNotBlank()) {
                                                    showSuccess(responseMessage(refreshed))
                                                } else {
                                                    regenerationError = qrUnavailableMessage
                                                }
                                            } else {
                                                regenerationError = responseMessage(refreshed).ifBlank { qrUnavailableMessage }
                                            }
                                        }
                                        if (token.isBlank()) {
                                            showError(regenerationError.ifBlank { qrUnavailableMessage })
                                        } else {
                                            qrPayload = token
                                            qrVisitorName = visitorName
                                            qrExpiresAt = formatVisitorDateTime(expiry)
                                            selectedNotification = null
                                        }
                                    } catch (error: Exception) {
                                        showError(friendlyError(error, language))
                                    } finally {
                                        notificationQrLoading = false
                                    }
                                }
                            },
                        ) { Text(tx("Show QR code", "显示二维码")) }
                    }
                    if (destinationRoute != null && relatedEntityId.isNotBlank()) {
                        TextButton(
                            onClick = {
                                selectedNotification = null
                                onNavigateToEntity(destinationRoute, relatedEntityId)
                            },
                        ) {
                            Text(tx(
                                if (destinationRoute == "parcels") "Open parcel" else "Open related record",
                                if (destinationRoute == "parcels") "打开包裹" else "查看相关记录",
                            ))
                        }
                    }
                }
            },
            dismissButton = { TextButton(onClick = { selectedNotification = null }) { Text(tx("Close", "关闭")) } },
        )
    }

    if (qrPayload.isNotBlank()) {
        val context = LocalContext.current
        QrPassDialog(
            qrPayload = qrPayload,
            visitorName = qrVisitorName,
            expiresAt = qrExpiresAt,
            onSave = { bitmap -> saveVisitorQrImage(context, bitmap, qrVisitorName) },
            onShare = { bitmap -> shareVisitorQrImage(context, bitmap, qrVisitorName) },
            onDismiss = { qrPayload = "" },
        )
    }
    if (secretValue.isNotBlank()) {
        OneTimeSecretDialog(
            title = secretTitle,
            description = secretDescription,
            value = secretValue,
            onDismiss = { secretValue = "" },
        )
    }
}

