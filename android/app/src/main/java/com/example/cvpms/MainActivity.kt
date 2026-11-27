package com.example.cvpms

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
import com.example.cvpms.ui.screens.DashboardScreen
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

private const val EXTRA_NOTIFICATION_ENTITY_ID = "cvpms.notification.entity_id"

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val sessionStore = SecureSessionStore(applicationContext)
        val api = CvpmsApiClient(sessionStore)
        val notificationEntityId = intent?.getStringExtra(EXTRA_NOTIFICATION_ENTITY_ID).orEmpty()
        setContent { CvpmsTheme { CvpmsRoot(api, sessionStore, notificationEntityId) } }
    }
}

internal data class NavItem(val route: String, val title: String, val subtitle: String, val icon: androidx.compose.ui.graphics.vector.ImageVector)
private data class FieldSpec(val key: String, val label: String, val initial: String = "", val secret: Boolean = false)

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

@Composable
private fun AuthScreen(
    api: CvpmsApiClient,
    store: SecureSessionStore,
    onSignedIn: (JsonObject) -> Unit,
    externalMessage: String,
    onMessage: (String) -> Unit,
) {
    var registerMode by remember { mutableStateOf(false) }
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    var phone by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf(externalMessage) }
    val scope = rememberCoroutineScope()

    Column(
        modifier = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).verticalScroll(rememberScrollState()).padding(horizontal = 24.dp),
        verticalArrangement = Arrangement.Center,
    ) {
        Text(tx("CVPMS"), fontSize = 32.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
        Spacer(Modifier.height(6.dp))
        Text(tx("Community Visitor & Parcel Management"), color = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(28.dp))
        Card(shape = RoundedCornerShape(18.dp), colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface)) {
            Column(Modifier.fillMaxWidth().padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(if (registerMode) tx("Resident registration") else tx("Welcome back"), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold)
                Text(if (registerMode) tx("Create your account and join your Unit with its Access Key.") else tx("Sign in to continue to your community workspace."), color = MaterialTheme.colorScheme.onSurfaceVariant)
                if (registerMode) {
                    OutlinedTextField(name, { name = it }, label = { Text(tx("Full name")) }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                    OutlinedTextField(phone, { phone = it }, label = { Text(tx("Phone (optional)")) }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                }
                OutlinedTextField(email, { email = it }, label = { Text(tx("Email")) }, modifier = Modifier.fillMaxWidth(), singleLine = true)
                OutlinedTextField(password, { password = it }, label = { Text(tx("Password")) }, modifier = Modifier.fillMaxWidth(), singleLine = true, visualTransformation = PasswordVisualTransformation(), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password))
                if (message.isNotBlank()) Text(message, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                Button(
                    enabled = !busy,
                    modifier = Modifier.fillMaxWidth().height(50.dp),
                    onClick = {
                        scope.launch {
                            busy = true
                            message = ""
                            try {
                                if (registerMode) {
                                    val response = api.post("auth/register/", jsonObject("email" to email, "password" to password, "display_name" to name, "phone" to phone))
                                    if (isSuccess(response)) {
                                        message = "Registration complete. Your account is active and linked to your Unit."
                                        registerMode = false
                                    } else message = responseMessage(response)
                                } else {
                                    val response = api.post("auth/login/", jsonObject("email" to email, "password" to password))
                                    if (isSuccess(response)) {
                                        val data = response.getAsJsonObject("data")
                                        store.save(data.get("access").asString, data.get("refresh").asString)
                                        val me = api.get("auth/me/")
                                        if (isSuccess(me)) onSignedIn(me.getAsJsonObject("data")) else {
                                            store.clear(); message = responseMessage(me)
                                        }
                                    } else message = responseMessage(response)
                                }
                            } catch (e: Exception) { message = friendlyError(e) }
                            busy = false
                        }
                    }
                ) {
                    if (busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp, color = MaterialTheme.colorScheme.onPrimary)
                    else Text(tx(if (registerMode) "Submit registration" else "Sign in"))
                }
                TextButton(onClick = { registerMode = !registerMode; message = "" }) {
                    Text(tx(if (registerMode) "Already registered? Sign in" else "New resident? Register here"))
                }
            }
        }
        Spacer(Modifier.height(16.dp))
        Text(tx("For residents, security guards and administrators"), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun CvpmsShell(api: CvpmsApiClient, store: SecureSessionStore, user: JsonObject, onLogout: () -> Unit) {
    val role = user.get("role")?.asString ?: "RESIDENT"
    val displayName = displayOrDash(user.get("display_name")?.takeUnless { it.isJsonNull }?.asString)
    val items = navigationFor(role)
    val initialRoute = "dashboard"
    var selected by remember(role, initialRoute) { mutableStateOf(initialRoute) }
    val drawerState = rememberDrawerState(DrawerValue.Closed)
    val drawerScope = rememberCoroutineScope()

    ModalNavigationDrawer(
        drawerState = drawerState,
        gesturesEnabled = true,
        drawerContent = {
            ModalDrawerSheet(modifier = Modifier.widthIn(max = 320.dp)) {
                Column(Modifier.fillMaxWidth().padding(20.dp)) {
                    Text(tx("CVPMS"), style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                    Text(displayName, style = MaterialTheme.typography.titleMedium)
                    Text(roleLabel(role), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.secondary)
                }
                HorizontalDivider()
                items.forEach { item ->
                    NavigationDrawerItem(
                        label = { Text(item.title) },
                        selected = selected == item.route,
                        onClick = { selected = item.route; drawerScope.launch { drawerState.close() } },
                        icon = { Icon(item.icon, contentDescription = null) },
                        modifier = Modifier.padding(NavigationDrawerItemDefaults.ItemPadding)
                    )
                }
                Spacer(Modifier.weight(1f))
                NavigationDrawerItem(
                    label = { Text(tx("Sign out")) }, selected = false, onClick = onLogout,
                    icon = { Icon(Icons.AutoMirrored.Outlined.Logout, contentDescription = null) },
                    modifier = Modifier.padding(NavigationDrawerItemDefaults.ItemPadding)
                )
            }
        }
    ) {
        Scaffold(
            topBar = {
                TopAppBar(
                    title = { Column { Text(tx(items.firstOrNull { it.route == selected }?.title ?: "Dashboard"), fontWeight = FontWeight.SemiBold); Text(tx("Community Visitor & Parcel Management"), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant) } },
                    navigationIcon = { IconButton(onClick = { drawerScope.launch { drawerState.open() } }) { Icon(Icons.Outlined.Menu, contentDescription = tx("Open menu")) } },
                    actions = { Text(roleLabel(role), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.secondary, modifier = Modifier.padding(end = 16.dp)) },
                )
            },
            containerColor = MaterialTheme.colorScheme.background
        ) { padding ->
            FeatureScreen(
                api = api,
                route = selected,
                role = role,
                displayName = displayName,
                modifier = Modifier.padding(padding).fillMaxSize(),
                onLogout = onLogout,
            )
        }
    }
}

internal fun navigationFor(role: String): List<NavItem> = when (role) {
    "ADMIN" -> listOf(
        NavItem("dashboard", "Dashboard", "Overview", Icons.Outlined.Dashboard),
        NavItem("accounts", "User Account Management", "Account access and roles", Icons.Outlined.PeopleAlt),
        NavItem("units", "Unit Management", "Create and manage residential units", Icons.Outlined.HomeWork),
        NavItem("residents", "Resident Management", "Manage Resident accounts and Unit memberships", Icons.Outlined.PeopleAlt),
        NavItem("visitors", "Community Visitor Records", "Review visitor entry history across the community", Icons.Outlined.Badge),
        NavItem("preapprovals", "Visitor Pre-Approval", "Visitor passes", Icons.Outlined.QrCode2),
        NavItem("parcels", "Parcel Receiving Management", "Received parcels", Icons.Outlined.Inventory2),
        NavItem("collections", "Parcel Collection Management", "Verified collections", Icons.Outlined.Verified),
        NavItem("notifications", "Notifications", "Visitor and parcel alerts", Icons.Outlined.Notifications),
        NavItem("profile", "Profile", "Account settings", Icons.Outlined.AccountCircle),
    )
    "GUARD" -> listOf(
        NavItem("dashboard", "Dashboard", "Gate operations", Icons.Outlined.Dashboard),
        NavItem("units", "Residential Units", "Find the destination unit ID", Icons.Outlined.HomeWork),
        NavItem("visitors", "Visitor Record Management", "Walk-in and visitor history", Icons.Outlined.Badge),
        NavItem("qrvalidate", "Visitor QR Validation", "Scan one-time pass", Icons.Outlined.QrCodeScanner),
        NavItem("parcels", "Parcel Receiving Management", "Receive parcel", Icons.Outlined.Inventory2),
        NavItem("collections", "Parcel Collection Management", "Verify collection code", Icons.Outlined.Verified),
        NavItem("profile", "Profile", "Account settings", Icons.Outlined.AccountCircle),
    )
    else -> listOf(
        NavItem("dashboard", "Home", "Your community", Icons.Outlined.Dashboard),
        NavItem("units", "My Unit", "Your residential unit", Icons.Outlined.HomeWork),
        NavItem("household", "Household Members", "Independent accounts linked to your Unit", Icons.Outlined.PeopleAlt),
        NavItem("preapprovals", "My Visitor Passes", "Create passes for your visitors", Icons.Outlined.QrCode2),
        NavItem("visitors", "Unit Visitor Records", "View visitor history for your Unit", Icons.Outlined.Badge),
        NavItem("parcels", "My Parcels", "Your parcels and shared parcels", Icons.Outlined.Inventory2),
        NavItem("collections", "My Collection Records", "Completed parcel collections", Icons.Outlined.Verified),
        NavItem("notifications", "Notifications", "Visitor and parcel alerts", Icons.Outlined.Notifications),
        NavItem("profile", "Profile", "Account settings", Icons.Outlined.AccountCircle),
    )
}

private fun roleLabel(role: String) = when (role) {
    "ADMIN" -> "ADMINISTRATOR"
    "GUARD" -> "SECURITY GUARD"
    else -> "RESIDENT"
}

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
    val context = LocalContext.current
    var selectedNotification by remember(route) { mutableStateOf<JsonObject?>(null) }
    var notificationQrLoading by remember { mutableStateOf(false) }
    var pendingPhoneNotification by remember { mutableStateOf<Pair<String, String>?>(null) }
    val phoneNotificationPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        val pending = pendingPhoneNotification
        pendingPhoneNotification = null
        if (granted && pending != null) showVisitorPassPhoneNotification(context, pending.first, pending.second)
    }

    fun notifyPhoneAboutVisitorPass(visitorName: String, preapprovalId: String) {
        if (preapprovalId.isBlank()) return
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            pendingPhoneNotification = visitorName to preapprovalId
            phoneNotificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            showVisitorPassPhoneNotification(context, visitorName, preapprovalId)
        }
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
            scope.launch {
                try {
                    api.post("notifications/$source/$id/read/")
                    reload()
                } catch (error: Exception) {
                    message = friendlyError(error, language)
                }
            }
        }
    }

    suspend fun submit(path: String, payload: JsonObject, onDone: (JsonObject) -> Unit = {}): Boolean {
        busy = true
        message = ""
        val parcelWorkflow = path.contains("parcels/") || path == "parcel-shares" || path.startsWith("parcel-shares/")
        fun localized(value: String): String =
            if (parcelWorkflow) localizeParcelOtpMessage(value, language) else value
        return try {
            val res = api.post(path, payload)
            if (isSuccess(res)) {
                message = localized(responseMessage(res))
                onDone(res.get("data")?.takeIf { it.isJsonObject }?.asJsonObject ?: JsonObject())
                reload()
                true
            } else {
                message = localized(responseMessage(res))
                false
            }
        } catch (e: Exception) {
            message = localized(friendlyError(e, language))
            if (e is SessionExpiredException) onLogout()
            false
        } finally {
            busy = false
        }
    }
    suspend fun submitPatch(path: String, payload: JsonObject) {
        busy = true
        message = ""
        try {
            val res = api.patch(path, payload)
            message = responseMessage(res)
            if (isSuccess(res)) reload()
        } catch (e: Exception) {
            message = friendlyError(e, language)
            if (e is SessionExpiredException) onLogout()
        }
        busy = false
    }

    var consumedInitialNotification by remember(initialNotificationEntityId) { mutableStateOf(false) }

    LaunchedEffect(route, refreshKey) {
        loading = true
        message = ""
        response = try {
            api.get(endpoint)
        } catch (e: Exception) {
            message = friendlyError(e, language)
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
            message = "This record is no longer available. / 这条记录已不存在或你目前无权查看。"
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
        if (actionMode == "verify_collection" && actionItem != null) {
            try {
                availableCollectors = api.parcelCollectors(actionItem!!.get("id").asString)
            } catch (e: Exception) {
                availableCollectors = JsonArray()
                message = friendlyError(e, language)
            }
        } else if (actionMode == "share_parcel") {
            try {
                val householdResponse = api.get("household/overview/")
                availableHouseholdMembers = householdResponse.getAsJsonObject("data")?.getAsJsonArray("members") ?: JsonArray()
            } catch (e: Exception) {
                availableHouseholdMembers = JsonArray()
                message = friendlyError(e, language)
            }
        } else if (actionMode == "assign_parcel_owner" && actionItem != null) {
            try {
                availableParcelResidents = api.unitResidents(actionItem!!.get("residential_units_id")?.asString.orEmpty())
            } catch (e: Exception) {
                availableParcelResidents = JsonArray()
                message = friendlyError(e, language)
            }
        } else if (actionMode == "manage_parcel_shares" && actionItem != null) {
            try {
                val shareResponse = api.get("parcels/${actionItem!!.get("id").asString}/shares/")
                availableParcelShares = shareResponse.getAsJsonArray("data") ?: JsonArray()
            } catch (e: Exception) {
                availableParcelShares = JsonArray()
                message = friendlyError(e, language)
            }
        }
    }

    val createAction: (() -> Unit)? = when (route) {
        "accounts" -> null
        "units" -> if (role == "ADMIN") ({ formTitle = "Create residential unit"; formEndpoint = "units/"; formSpec = listOf(FieldSpec("block", "Block / Building"), FieldSpec("floor_label", "Floor label"), FieldSpec("unit_number", "Unit number")); showForm = true }) else null
        "household" -> null
        "visitors" -> if (role == "GUARD") ({
            scope.launch {
                try {
                    val unitResponse = api.get("units/")
                    visitorUnits = unitResponse.getAsJsonArray("data") ?: JsonArray()
                    showWalkInVisitorDialog = true
                } catch (e: Exception) { message = friendlyError(e, language) }
            }
        }) else null
        "preapprovals" -> if (role == "RESIDENT") ({
            formTitle = "Create visitor pass"
            formEndpoint = "visitor-pre-approvals/"
            formSpec = emptyList()
            showForm = true
        }) else null
        "parcels" -> if (role == "GUARD") ({
            scope.launch {
                try {
                    val unitResponse = api.get("units/")
                    parcelUnits = unitResponse.getAsJsonArray("data") ?: JsonArray()
                    showParcelDialog = true
                } catch (e: Exception) { message = friendlyError(e, language) }
            }
        }) else null
        else -> null
    }

    Column(modifier.background(MaterialTheme.colorScheme.background).padding(horizontal = 16.dp, vertical = 14.dp)) {
        when (route) {
            "dashboard" -> DashboardScreen(
                response, role, displayName, loading, message,
                onRetry = { reload() },
                onNavigate = { target ->
                    when (target) {
                        "action_receive_parcel" -> {
                            scope.launch {
                                try {
                                    val unitResponse = api.get("units/")
                                    parcelUnits = unitResponse.getAsJsonArray("data") ?: JsonArray()
                                    showParcelDialog = true
                                } catch (e: Exception) { message = friendlyError(e, language) }
                            }
                        }
                        "action_register_walk_in" -> {
                            scope.launch {
                                try {
                                    val unitResponse = api.get("units/")
                                    visitorUnits = unitResponse.getAsJsonArray("data") ?: JsonArray()
                                    showWalkInVisitorDialog = true
                                } catch (e: Exception) { message = friendlyError(e, language) }
                            }
                        }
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
                                        0 -> message = "No parcels are currently awaiting collection."
                                        1 -> {
                                            actionItem = pendingCollectionParcels[0].asJsonObject
                                            actionMode = "verify_collection"
                                        }
                                        else -> showCollectionPicker = true
                                    }
                                } catch (e: Exception) { message = friendlyError(e, language) }
                            }
                        }
                        "action_create_visitor_pass" -> {
                            formTitle = "Create visitor pass"
                            formEndpoint = "visitor-pre-approvals/"
                            formSpec = emptyList()
                            showForm = true
                        }
                        else -> onNavigate(target)
                    }
                },
            )
            "qrvalidate" -> PremiumQrValidationScreen(api, message = message, onMessage = { message = it }, onRefresh = { reload() })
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
                if (message.isNotBlank()) PremiumMessageStrip(message)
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
                                            detailsExpanded = expandedDetailsRecordId == item.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
                                            onToggleDetails = {
                                                val recordId = item.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                                expandedDetailsRecordId = if (expandedDetailsRecordId == recordId) "" else recordId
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
                                                        message = friendlyError(error, language)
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
            onDismiss = { showWalkInVisitorDialog = false; message = "" },
            onSubmit = { payload ->
                scope.launch {
                    if (submit("visitors/", payload)) {
                        showWalkInVisitorDialog = false
                        message = ""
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
            onDismiss = { showParcelDialog = false; message = "" },
            onSubmit = { payload ->
                scope.launch {
                    if (submit("parcels/", payload)) {
                        showParcelDialog = false
                        message = ""
                    }
                }
            },
        )
    }

    if (showForm && formEndpoint == "visitor-pre-approvals/") {
        VisitorPassFormDialog(
            busy = busy,
            errorMessage = message,
            onDismiss = { showForm = false; message = "" },
            onSubmit = { payload ->
                scope.launch {
                    val submitted = submit(formEndpoint, payload) { data ->
                        qrPayload = data.get("pass_payload")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        qrVisitorName = data.get("visitor_name")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        qrExpiresAt = formatVisitorDateTime(data.get("expires_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty())
                        notifyPhoneAboutVisitorPass(
                            qrVisitorName,
                            data.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty(),
                        )
                    }
                    if (submitted) { showForm = false; message = "" }
                }
            },
        )
    } else if (showForm) {
        CvpmsFormDialog(title = formTitle, fields = formSpec, busy = busy, errorMessage = message, onDismiss = { showForm = false; message = "" }, onSubmit = { payload ->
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
                    message = ""
                }
            }
        })
    }

    if (actionItem != null && actionMode.isNotBlank()) {
        when (actionMode) {
            "approve_guard" -> ConfirmActionDialog("Approve as Guard?", "This account will gain Guard access and will not be linked to a Unit.", { actionItem = null; actionMode = "" }) {
                scope.launch { submit("admin/accounts/${actionItem!!.get("auth_user_id").asString}/approval/", jsonObject("action" to "approve_guard")); actionItem = null; actionMode = "" }
            }
            "remove_resident_from_unit" -> ConfirmActionDialog(
                "Remove Resident from this Unit?",
                "Ends this Unit membership; the account and history remain. Pending parcels become unassigned, shares and unused OTPs are revoked, and the Unit Access Key is rotated.",
                { actionItem = null; actionMode = "" },
            ) {
                scope.launch {
                    val residentId = actionItem?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    val unitId = actionItem?.get("residential_units_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    if (residentId.isNotBlank() && unitId.isNotBlank()) {
                        submit("residents/$residentId/remove-from-unit/", jsonObject("residential_units_id" to unitId)) { data ->
                            val newKey = data.get("unit_access_key")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                            val unassigned = data.get("unassigned_parcels")?.takeUnless { it.isJsonNull }?.asInt ?: 0
                            if (newKey.isNotBlank()) {
                                secretTitle = "New Unit Access Key"
                                secretDescription = "Old key invalid. Save the new key and share it only with remaining Unit Residents. Parcels returned to staff: $unassigned."
                                secretValue = newKey
                            } else {
                                message = "Resident removed. The Unit is inactive, so its existing key was revoked; no new key was generated."
                            }
                        }
                    }
                    actionItem = null
                    actionMode = ""
                }
            }
            "block_resident" -> ConfirmActionDialog(
                tx("Block this Resident?", "封锁此住户？"),
                tx(
                    "This Resident will no longer be able to sign in or access CVPMS. Their Unit membership and existing records will remain.",
                    "此住户将无法登录或使用 CVPMS，但会保留原有住宅单位关联及记录。"
                ),
                { actionItem = null; actionMode = "" },
            ) {
                scope.launch {
                    val residentId = actionItem?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    if (residentId.isBlank()) {
                        message = if (language == "zh") "缺少住户账号 ID。" else "Resident ID is missing."
                    } else {
                        submit("admin/accounts/$residentId/status/", jsonObject("action" to "deactivate", "role" to "RESIDENT"))
                    }
                    actionItem = null
                    actionMode = ""
                }
            }
            "unblock_resident" -> ConfirmActionDialog(
                tx("Unblock this Resident?", "解除此住户的封锁？"),
                tx(
                    "This Resident will regain access to CVPMS using the existing Unit membership.",
                    "此住户将恢复 CVPMS 访问权限，并保留原有住宅单位关联。"
                ),
                { actionItem = null; actionMode = "" },
            ) {
                scope.launch {
                    val residentId = actionItem?.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                    if (residentId.isBlank()) {
                        message = if (language == "zh") "缺少住户账号 ID。" else "Resident ID is missing."
                    } else {
                        submit("admin/accounts/$residentId/status/", jsonObject("action" to "activate", "role" to "RESIDENT"))
                    }
                    actionItem = null
                    actionMode = ""
                }
            }
            "deactivate" -> ConfirmActionDialog("Deactivate this account?", "This user will no longer be able to access protected API functions.", { actionItem = null; actionMode = "" }) {
                scope.launch { submit("admin/accounts/${actionItem!!.get("auth_user_id").asString}/status/", jsonObject("action" to "deactivate", "role" to (actionItem!!.get("role")?.asString ?: "RESIDENT"))); actionItem = null; actionMode = "" }
            }
            "activate" -> ConfirmActionDialog("Reactivate this account?", "The account will regain access according to its assigned role.", { actionItem = null; actionMode = "" }) {
                scope.launch { submit("admin/accounts/${actionItem!!.get("auth_user_id").asString}/status/", jsonObject("action" to "activate", "role" to (actionItem!!.get("role")?.asString ?: "RESIDENT"))); actionItem = null; actionMode = "" }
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
                    { actionItem = null; actionMode = "" },
                ) {
                    scope.launch {
                        submitPatch("units/${actionItem!!.get("id").asString}/", JsonObject().apply {
                            addProperty("status", targetStatus)
                            addProperty("block", actionItem!!.get("block")?.asString.orEmpty())
                            addProperty("unit_number", actionItem!!.get("unit_number")?.asString.orEmpty())
                            addProperty("floor_label", actionItem!!.get("floor_label")?.asString.orEmpty())
                        })
                        actionItem = null; actionMode = ""
                    }
                }
            }
            "checkout" -> ConfirmActionDialog("Check visitor out?", "This records the visitor's departure time.", { actionItem = null; actionMode = "" }) {
                scope.launch { submit("visitors/${actionItem!!.get("id").asString}/check-out/", JsonObject()); actionItem = null; actionMode = "" }
            }
            "show_visitor_qr" -> {
                qrPayload = actionItem?.get("qr_payload")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                qrVisitorName = actionItem?.get("visitor_name")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                qrExpiresAt = formatVisitorDateTime(actionItem?.get("expires_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty())
                actionItem = null
                actionMode = ""
            }
            "regenerate_visitor_qr" -> {
                val passId = actionItem?.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                val visitorName = actionItem?.get("visitor_name")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                scope.launch {
                    if (passId.isNotBlank()) {
                        submit("visitor-pre-approvals/$passId/regenerate/", JsonObject()) { data ->
                            qrPayload = data.get("pass_payload")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                            qrVisitorName = visitorName
                            qrExpiresAt = formatVisitorDateTime(data.get("expires_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty())
                        }
                    }
                    actionItem = null
                    actionMode = ""
                }
            }
            "cancel_pass" -> ConfirmActionDialog("Cancel visitor pass?", "A cancelled QR pass can no longer be used.", { actionItem = null; actionMode = "" }) {
                scope.launch { submit("visitor-pre-approvals/${actionItem!!.get("id").asString}/cancel/", JsonObject()); actionItem = null; actionMode = "" }
            }
            "manage_parcel_shares" -> ManageParcelSharesDialog(
                shares = availableParcelShares,
                onDismiss = { actionItem = null; actionMode = "" },
                onRevoke = { shareId ->
                    scope.launch {
                        submit("parcel-shares/$shareId/revoke/", JsonObject())
                        val currentParcelId = actionItem?.get("id")?.asString.orEmpty()
                        if (currentParcelId.isNotBlank()) {
                            runCatching {
                                val shareResponse = api.get("parcels/$currentParcelId/shares/")
                                availableParcelShares = shareResponse.getAsJsonArray("data") ?: JsonArray()
                            }
                        }
                    }
                },
            )
            "assign_parcel_owner" -> AssignParcelOwnerDialog(
                residents = availableParcelResidents,
                busy = busy,
                onDismiss = { actionItem = null; actionMode = "" },
            ) { residentId ->
                scope.launch {
                    submit("parcels/${actionItem!!.get("id").asString}/assign-owner/", jsonObject("recipient_profiles_id" to residentId))
                    actionItem = null
                    actionMode = ""
                }
            }
            "generate_parcel_otp" -> ConfirmActionDialog(
                "Generate your personal collection code?",
                "Replaces any unused code. Only you can view this new OTP.",
                { actionItem = null; actionMode = "" },
            ) {
                scope.launch {
                    submit("parcels/${actionItem!!.get("id").asString}/generate-otp/", JsonObject()) { data ->
                        val otp = data.get("collection_otp")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        if (otp.isNotBlank()) {
                            secretTitle = "Your parcel collection OTP"
                            secretDescription = "Only the selected Resident can use this OTP. It is also saved in your private Notifications inbox, expires after 15 minutes, and is invalidated when refreshed, revoked or collected."
                            secretValue = otp
                        }
                    }
                    actionItem = null
                    actionMode = ""
                }
            }
            "rotate_unit_key" -> ConfirmActionDialog(
                "Generate a new Unit Access Key?",
                "The old key stops working immediately. Existing Residents remain active; reveal the new key in Unit Management.",
                { actionItem = null; actionMode = "" },
            ) {
                scope.launch {
                    submit("units/${actionItem!!.get("id").asString}/rotate-key/", JsonObject()) { data ->
                        val key = data.get("unit_access_key")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        if (key.isNotBlank()) {
                            secretTitle = "New Unit Access Key"
                            secretDescription = "Save this new key for Unit Residents. The previous key is no longer valid."
                            secretValue = key
                        }
                    }
                    actionItem = null
                    actionMode = ""
                }
            }
            "revoke_unit_key" -> ConfirmActionDialog(
                "Revoke this Unit Access Key?",
                "New Residents cannot join until a new key is generated. Existing memberships remain active.",
                { actionItem = null; actionMode = "" },
            ) {
                scope.launch {
                    submit("units/${actionItem!!.get("id").asString}/revoke-key/", JsonObject())
                    actionItem = null
                    actionMode = ""
                }
            }
            "share_parcel" -> ShareParcelDialog(
                members = availableHouseholdMembers,
                ownerUserId = actionItem?.get("recipient_profiles_id")?.asString.orEmpty(),
                unitId = actionItem?.get("residential_units_id")?.asString.orEmpty(),
                busy = busy,
                onDismiss = { actionItem = null; actionMode = "" },
            ) { memberId ->
                scope.launch {
                    submit("parcel-shares/", jsonObject(
                        "parcels_id" to actionItem!!.get("id").asString,
                        "shared_with_profiles_id" to memberId,
                    ))
                    actionItem = null
                    actionMode = ""
                }
            }
            "revoke_parcel_share" -> ConfirmActionDialog(
                "Revoke parcel access?",
                "This member immediately loses parcel access; unused delegated OTPs are revoked.",
                { actionItem = null; actionMode = "" },
            ) {
                scope.launch {
                    submit("parcel-shares/${actionItem!!.get("share_id").asString}/revoke/", JsonObject())
                    actionItem = null
                    actionMode = ""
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
            "change_password" -> ChangePasswordDialog(busy = busy, onDismiss = { actionItem = null; actionMode = "" }) { old, new ->
                scope.launch { submit("auth/change-password/", jsonObject("old_password" to old, "new_password" to new)); actionItem = null; actionMode = "" }
            }
            "change_unit" -> ChangeUnitDialog(
                api = api,
                busy = busy,
                onDismiss = { actionItem = null; actionMode = "" },
                onConfirm = { key ->
                    scope.launch {
                        submit("resident/change-unit/", jsonObject("unit_access_key" to key))
                        actionItem = null
                        actionMode = ""
                    }
                },
            )
            "edit_profile" -> EditProfileDialog(
                initialName = userField(response, "display_name"),
                initialPhone = userField(response, "phone"),
                busy = busy,
                onDismiss = { actionItem = null; actionMode = "" },
                onConfirm = { name, phone ->
                    scope.launch {
                        submitPatch("auth/me/", jsonObject("display_name" to name, "phone" to phone))
                        actionItem = null; actionMode = ""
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
                                        if (token.isBlank() && pass?.get("can_regenerate_qr")?.asBoolean == true) {
                                            val refreshed = api.post("visitor-pre-approvals/$relatedEntityId/regenerate/")
                                            val data = refreshed.get("data")?.takeIf { it.isJsonObject }?.asJsonObject
                                            token = data?.get("pass_payload")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                            if (expiry.isBlank()) expiry = data?.get("expires_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                        }
                                        if (token.isBlank()) {
                                            message = qrUnavailableMessage
                                        } else {
                                            qrPayload = token
                                            qrVisitorName = visitorName
                                            qrExpiresAt = formatVisitorDateTime(expiry)
                                            selectedNotification = null
                                        }
                                    } catch (error: Exception) {
                                        message = friendlyError(error, language)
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

private fun JsonObject.displayText(key: String): String? =
    get(key)?.takeUnless { it.isJsonNull }?.let { element ->
        runCatching { if (element.isJsonPrimitive) element.asString else element.toString() }.getOrNull()
    }?.takeIf { it.isNotBlank() }

@Composable
private fun DataRecordCard(item: JsonObject, route: String, role: String, onAction: (String) -> Unit) {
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
private fun StatusLabel(value: String) {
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
private fun QrValidationContent(api: CvpmsApiClient, message: String, onMessage: (String) -> Unit, onRefresh: () -> Unit) {
    var token by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val language = LocalCvpmsLanguage.current
    val launcher = rememberLauncherForActivityResult(ScanContract()) { result ->
        if (result.contents != null) token = result.contents
        else onMessage(
            if (language == "zh") "已取消 QR 扫描。你仍可手动输入一次性通行令牌。"
            else "QR scan cancelled. You can enter the one-time pass token manually."
        )
    }
    val launchScanner = {
        val options = ScanOptions().apply {
            setDesiredBarcodeFormats(ScanOptions.QR_CODE)
            setPrompt(if (language == "zh") "扫描 CVPMS 访客通行证" else "Scan CVPMS visitor pass")
            setBeepEnabled(false)
            setOrientationLocked(false)
        }
        launcher.launch(options)
    }
    val cameraPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            launchScanner()
        } else {
            onMessage(
                if (language == "zh") "相机权限被拒绝。请手动输入代码，或到设置启用相机权限。"
                else "Camera permission denied. Enter the code manually or enable Camera in Settings."
            )
        }
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(tx("Validate visitor pass","验证访客通行证"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
        if (message.isNotBlank()) PremiumMessageStrip(message)
        OutlinedTextField(token, { token = it }, label = { Text(tx("QR token / manual code","QR 令牌 / 手动输入代码")) }, modifier = Modifier.fillMaxWidth(), minLines = 2)
        OutlinedButton(modifier = Modifier.fillMaxWidth(), onClick = {
            val granted = ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
            if (granted) launchScanner()
            else cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
        }) { Icon(Icons.Outlined.QrCodeScanner, null); Spacer(Modifier.width(8.dp)); Text(tx("Scan QR with camera","使用相机扫描 QR")) }
        Button(enabled = token.isNotBlank() && !busy, modifier = Modifier.fillMaxWidth().height(50.dp), onClick = {
            scope.launch {
                busy = true
                try {
                    val response = api.post("visitor-passes/validate/", jsonObject("token" to token.trim()))
                    onMessage(localizeQrValidationMessage(responseMessage(response), language))
                    if (isSuccess(response)) { token = ""; onRefresh() }
                } catch (e: Exception) { onMessage(localizeQrValidationMessage(friendlyError(e, language), language)) }
                busy = false
            }
        }) {
            if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) else Text(tx("Validate and check in","验证并登记入场"))
        }
    }
}

@Composable
private fun HouseholdContent(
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
private fun ChangeUnitDialog(
    api: CvpmsApiClient,
    busy: Boolean,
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
        onDismissRequest = onDismiss,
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
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel","取消"), color = CvpmsTokens.SecondaryText) } },
    )
}

@Composable
private fun ProfileContent(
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

private fun userField(response: JsonObject?, key: String): String = try {
    response?.getAsJsonObject("data")?.get(key)?.asString.orEmpty()
} catch (_: Exception) { "" }

@Composable
private fun EditProfileDialog(
    initialName: String,
    initialPhone: String,
    busy: Boolean,
    onDismiss: () -> Unit,
    onConfirm: (String, String) -> Unit,
) {
    var name by remember(initialName) { mutableStateOf(initialName) }
    var phone by remember(initialPhone) { mutableStateOf(initialPhone) }
    AlertDialog(
        onDismissRequest = onDismiss,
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
                OutlinedTextField(name, { name = it }, label = { Text(tx("Display name")) }, modifier = Modifier.fillMaxWidth(), singleLine = true, shape = RoundedCornerShape(13.dp))
                OutlinedTextField(phone, { phone = it }, label = { Text(tx("Phone")) }, modifier = Modifier.fillMaxWidth(), singleLine = true, shape = RoundedCornerShape(13.dp))
            }
        },
        confirmButton = {
            Button(
                enabled = !busy && name.isNotBlank(),
                onClick = { onConfirm(name.trim(), phone.trim()) },
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White) else Text(tx("Save changes","保存更改"))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel"), color = CvpmsTokens.SecondaryText) } }
    )
}

@Composable
private fun ShareParcelDialog(
    members: JsonArray,
    ownerUserId: String,
    unitId: String,
    busy: Boolean,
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
        onDismissRequest = onDismiss,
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
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel","取消")) } },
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

private fun findClosestUnits(units: JsonArray, query: String): List<JsonObject> {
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

private fun findClosestParcels(parcels: JsonArray, query: String): List<JsonObject> {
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
private fun UnitSearchSelector(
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

@Composable
private fun ParcelReceiveDialog(
    units: JsonArray,
    busy: Boolean,
    loadResidents: suspend (String) -> JsonArray,
    errorMessage: String,
    onDismiss: () -> Unit,
    onSubmit: (JsonObject) -> Unit,
) {
    var selectedUnitId by remember { mutableStateOf("") }
    var selectedUnitLabel by remember { mutableStateOf("") }
    var unitQuery by remember { mutableStateOf("") }
    var selectedResidentId by remember { mutableStateOf("") }
    var selectedResidentLabel by remember { mutableStateOf("") }
    var unassignedRecipient by remember { mutableStateOf(false) }
    var residents by remember { mutableStateOf(JsonArray()) }
    var residentExpanded by remember { mutableStateOf(false) }
    var courierExpanded by remember { mutableStateOf(false) }
    var courier by remember { mutableStateOf("") }
    var courierOther by remember { mutableStateOf("") }
    var parcelLabel by remember { mutableStateOf("") }
    var tracking by remember { mutableStateOf("") }
    var description by remember { mutableStateOf("") }
    var loadingResidents by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val courierOptions = listOf("J&T Express", "DHL eCommerce", "Ninja Van", "Shopee Xpress", "Pos Laju", "Flash Express", "City-Link Express", "FedEx", "UPS", "Other")
    val matchingUnits = findClosestUnits(units, unitQuery)
    val courierValue = if (courier == "Other") courierOther.trim() else courier
    val unassignedRecipientLabel = tx("Unassigned (staff only)", "暂未分配（仅工作人员可见）")

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("PARCEL RECEIVING"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                Text(tx("Receive a parcel", "登记收到包裹"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(Modifier.heightIn(max = 520.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(11.dp)) {
                if (errorMessage.isNotBlank()) {
                    Text(errorMessage, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                }
                UnitSearchSelector(
                    query = unitQuery,
                    selectedUnitLabel = selectedUnitLabel,
                    matches = matchingUnits,
                    placeholder = tx("e.g. Block B F1-U2", "例如 Block B F1-U2"),
                    onQueryChange = { value ->
                        unitQuery = value
                        selectedUnitId = ""
                        selectedUnitLabel = ""
                        selectedResidentId = ""
                        selectedResidentLabel = ""
                        residents = JsonArray()
                        loadingResidents = false
                    },
                    onSelect = { unit ->
                        val code = unit.get("unit_code")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        selectedUnitId = unit.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        selectedUnitLabel = code
                        unitQuery = ""
                        selectedResidentId = ""
                        selectedResidentLabel = ""
                        unassignedRecipient = false
                        residents = JsonArray()
                        loadingResidents = true
                        val requestedUnitId = selectedUnitId
                        scope.launch {
                            val loadedResidents = try { loadResidents(requestedUnitId) } catch (_: Exception) { JsonArray() }
                            if (selectedUnitId == requestedUnitId) {
                                residents = loadedResidents
                                loadingResidents = false
                                if (loadedResidents.size() == 1 && loadedResidents[0].isJsonObject) {
                                    val onlyResident = loadedResidents[0].asJsonObject
                                    selectedResidentId = onlyResident.get("profiles_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                    selectedResidentLabel = displayOrDash(onlyResident.get("full_name")?.takeUnless { it.isJsonNull }?.asString)
                                }
                            }
                        }
                    },
                )
                Box {
                    OutlinedButton(
                        onClick = { residentExpanded = true },
                        enabled = selectedUnitId.isNotBlank() && !loadingResidents,
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(13.dp),
                    ) {
                        Text(
                            when {
                                loadingResidents -> tx("Loading Residents…", "正在加载住户…")
                                selectedResidentLabel.isNotBlank() -> selectedResidentLabel
                                unassignedRecipient -> tx("Unassigned (staff only)", "暂未分配（仅工作人员可见）")
                                else -> tx("Select parcel recipient", "选择包裹收件人")
                            },
                            modifier = Modifier.weight(1f),
                        )
                        Text(tx("⌄"))
                    }
                    DropdownMenu(expanded = residentExpanded, onDismissRequest = { residentExpanded = false }) {
                        DropdownMenuItem(
                            text = { Column {
                                Text(tx("Unassigned — staff only", "暂未分配 — 仅工作人员可见"))
                                Text(tx("Resident notified after assignment", "指定收件人后通知住户"),
                                    style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                            } },
                            onClick = {
                                selectedResidentId = ""
                                selectedResidentLabel = unassignedRecipientLabel
                                unassignedRecipient = true
                                residentExpanded = false
                            },
                        )
                        residents.forEach { element ->
                            if (element.isJsonObject) {
                                val resident = element.asJsonObject
                                DropdownMenuItem(
                                    text = { Text(displayOrDash(resident.get("full_name")?.takeUnless { it.isJsonNull }?.asString)) },
                                    onClick = {
                                        selectedResidentId = resident.get("profiles_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                        selectedResidentLabel = displayOrDash(resident.get("full_name")?.takeUnless { it.isJsonNull }?.asString)
                                        unassignedRecipient = false
                                        residentExpanded = false
                                    },
                                )
                            }
                        }
                    }
                }
                Box {
                    OutlinedButton(onClick = { courierExpanded = true }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(13.dp)) {
                        Text(courier.ifBlank { tx("Select courier company", "选择快递公司") }, modifier = Modifier.weight(1f))
                        Text(tx("⌄"))
                    }
                    DropdownMenu(expanded = courierExpanded, onDismissRequest = { courierExpanded = false }) {
                        courierOptions.forEach { option ->
                            DropdownMenuItem(text = { Text(option) }, onClick = {
                                courier = option
                                courierExpanded = false
                            })
                        }
                    }
                }
                if (courier == "Other") {
                    OutlinedTextField(
                        value = courierOther,
                        onValueChange = { courierOther = it },
                        label = { Text(tx("Enter courier company", "输入快递公司名称")) },
                        modifier = Modifier.fillMaxWidth(),
                        singleLine = true,
                        shape = RoundedCornerShape(13.dp),
                    )
                }
                OutlinedTextField(
                    value = parcelLabel,
                    onValueChange = { parcelLabel = it },
                    label = { Text(tx("Parcel name / identifier *", "包裹名称 / 识别名称 *")) },
                    placeholder = { Text(tx("e.g. Black backpack / Document envelope", "例如：黑色背包 / 文件信封")) },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    shape = RoundedCornerShape(13.dp),
                )
                OutlinedTextField(tracking, { tracking = it }, label = { Text(tx("Tracking number (optional)", "物流单号（选填）")) },
                    modifier = Modifier.fillMaxWidth(), singleLine = true, shape = RoundedCornerShape(13.dp))
                OutlinedTextField(description, { description = it }, label = { Text(tx("Description / condition notes (optional)", "包裹说明 / 状况（选填）")) },
                    modifier = Modifier.fillMaxWidth(), minLines = 2, shape = RoundedCornerShape(13.dp))
            }
        },
        confirmButton = {
            Button(
                enabled = !busy && !loadingResidents && selectedUnitId.isNotBlank() &&
                    (selectedResidentId.isNotBlank() || unassignedRecipient) &&
                    courierValue.isNotBlank() && parcelLabel.isNotBlank(),
                onClick = {
                    onSubmit(JsonObject().apply {
                        addProperty("residential_units_id", selectedUnitId)
                        if (unassignedRecipient) add("recipient_profiles_id", JsonNull.INSTANCE)
                        else addProperty("recipient_profiles_id", selectedResidentId)
                        addProperty("courier_company", courierValue)
                        addProperty("parcel_label", parcelLabel.trim())
                        if (tracking.isNotBlank()) addProperty("tracking_number", tracking.trim())
                        if (description.isNotBlank()) addProperty("description", description.trim())
                    })
                },
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White)
                else Text(tx("Register parcel", "登记包裹"))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel")) } },
    )
}

@Composable
private fun VisitorPassFormDialog(
    busy: Boolean,
    errorMessage: String,
    onDismiss: () -> Unit,
    onSubmit: (JsonObject) -> Unit,
) {
    val context = LocalContext.current
    var visitorName by remember { mutableStateOf("") }
    var visitorPhone by remember { mutableStateOf("") }
    var vehiclePlate by remember { mutableStateOf("") }
    var purpose by remember { mutableStateOf("") }
    var showOptionalDetails by remember { mutableStateOf(false) }
    var expectedAt by remember { mutableStateOf(LocalDateTime.now().plusMinutes(30).withSecond(0).withNano(0)) }
    var durationMinutes by remember { mutableIntStateOf(120) }
    val displayFormat = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm")
    val expiryAt = expectedAt.plusMinutes(durationMinutes.toLong())
    val expectedIsValid = !expectedAt.isBefore(LocalDateTime.now().minusMinutes(1))

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Text(
                tx("Create visitor pass", "建立访客通行证"),
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
            )
        },
        text = {
            Column(
                Modifier.heightIn(max = 470.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (errorMessage.isNotBlank()) {
                    Text(
                        errorMessage,
                        color = MaterialTheme.colorScheme.error,
                        style = MaterialTheme.typography.bodySmall,
                    )
                }

                OutlinedTextField(
                    value = visitorName,
                    onValueChange = { visitorName = it },
                    label = { Text(tx("Visitor name *", "访客姓名 *")) },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    shape = RoundedCornerShape(13.dp),
                )

                Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
                    Text(
                        tx("Expected arrival", "预计抵达时间"),
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold,
                        color = CvpmsTokens.PrimaryText,
                    )
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(9.dp),
                    ) {
                        OutlinedButton(
                            modifier = Modifier.weight(1f).height(46.dp),
                            onClick = {
                                DatePickerDialog(
                                    context,
                                    { _, year, month, day ->
                                        expectedAt = expectedAt.withDate(LocalDate.of(year, month + 1, day))
                                    },
                                    expectedAt.year,
                                    expectedAt.monthValue - 1,
                                    expectedAt.dayOfMonth,
                                ).show()
                            },
                            contentPadding = PaddingValues(horizontal = 7.dp, vertical = 4.dp),
                        ) {
                            Icon(Icons.Outlined.CalendarMonth, null, modifier = Modifier.size(17.dp))
                            Spacer(Modifier.width(5.dp))
                            Text(expectedAt.format(DateTimeFormatter.ofPattern("yyyy-MM-dd")), maxLines = 1)
                        }
                        OutlinedButton(
                            modifier = Modifier.weight(1f).height(46.dp),
                            onClick = {
                                TimePickerDialog(
                                    context,
                                    { _, hour, minute ->
                                        expectedAt = expectedAt.withTime(LocalTime.of(hour, minute))
                                    },
                                    expectedAt.hour,
                                    expectedAt.minute,
                                    true,
                                ).show()
                            },
                            contentPadding = PaddingValues(horizontal = 7.dp, vertical = 4.dp),
                        ) {
                            Icon(Icons.Outlined.Schedule, null, modifier = Modifier.size(17.dp))
                            Spacer(Modifier.width(5.dp))
                            Text(expectedAt.format(DateTimeFormatter.ofPattern("HH:mm")), maxLines = 1)
                        }
                    }
                }

                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        tx("Pass validity", "通行证有效时长"),
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.SemiBold,
                        color = CvpmsTokens.PrimaryText,
                    )
                    listOf(listOf(30, 60), listOf(120, 240)).forEach { optionRow ->
                        Row(
                            Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(9.dp),
                        ) {
                            optionRow.forEach { minutes ->
                                FilterChip(
                                    selected = durationMinutes == minutes,
                                    onClick = { durationMinutes = minutes },
                                    label = {
                                        Text(
                                            when (minutes) {
                                                30 -> tx("30 min", "30 分钟")
                                                60 -> tx("1 hour", "1 小时")
                                                120 -> tx("2 hours", "2 小时")
                                                else -> tx("4 hours", "4 小时")
                                            },
                                            maxLines = 1,
                                        )
                                    },
                                    modifier = Modifier.weight(1f),
                                )
                            }
                        }
                    }
                }

                Surface(
                    color = CvpmsTokens.SoftBlue,
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column(
                        Modifier.fillMaxWidth().padding(horizontal = 13.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Text(
                            tx("Expires at", "有效至"),
                            style = MaterialTheme.typography.labelSmall,
                            color = CvpmsTokens.SecondaryText,
                        )
                        Text(
                            expiryAt.format(displayFormat),
                            style = MaterialTheme.typography.titleSmall,
                            color = CvpmsTokens.Navy,
                            fontWeight = FontWeight.Bold,
                        )
                    }
                }

                TextButton(
                    onClick = { showOptionalDetails = !showOptionalDetails },
                    contentPadding = PaddingValues(horizontal = 2.dp, vertical = 2.dp),
                ) {
                    Text(
                        if (showOptionalDetails) {
                            tx("Hide optional details", "收起选填资料")
                        } else {
                            tx("Add optional details", "添加选填资料")
                        },
                        fontWeight = FontWeight.SemiBold,
                    )
                }

                if (showOptionalDetails) {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        OutlinedTextField(
                            value = visitorPhone,
                            onValueChange = { visitorPhone = it },
                            label = { Text(tx("Visitor phone (optional)", "访客电话（选填）")) },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            shape = RoundedCornerShape(13.dp),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                        )
                        OutlinedTextField(
                            value = vehiclePlate,
                            onValueChange = { vehiclePlate = it },
                            label = { Text(tx("Vehicle plate (optional)", "车牌（选填）")) },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            shape = RoundedCornerShape(13.dp),
                        )
                        OutlinedTextField(
                            value = purpose,
                            onValueChange = { purpose = it },
                            label = { Text(tx("Visit purpose (optional)", "来访目的（选填）")) },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            shape = RoundedCornerShape(13.dp),
                        )
                    }
                }

                if (!expectedIsValid) {
                    Text(
                        tx("Expected arrival cannot be in the past.", "预计抵达时间不能早于现在。"),
                        color = MaterialTheme.colorScheme.error,
                        style = MaterialTheme.typography.bodySmall,
                    )
                }
            }
        },
        confirmButton = {
            Button(
                enabled = !busy && visitorName.isNotBlank() && expectedIsValid,
                onClick = {
                    val zone = ZoneId.systemDefault()
                    val expectedIso = expectedAt.atZone(zone).toOffsetDateTime().format(DateTimeFormatter.ISO_OFFSET_DATE_TIME)
                    val expiryIso = expiryAt.atZone(zone).toOffsetDateTime().format(DateTimeFormatter.ISO_OFFSET_DATE_TIME)
                    onSubmit(JsonObject().apply {
                        addProperty("visitor_name", visitorName.trim())
                        if (visitorPhone.isNotBlank()) addProperty("visitor_phone", visitorPhone.trim())
                        if (vehiclePlate.isNotBlank()) addProperty("vehicle_plate", vehiclePlate.trim())
                        if (purpose.isNotBlank()) addProperty("purpose", purpose.trim())
                        addProperty("expected_at", expectedIso)
                        addProperty("expires_at", expiryIso)
                    })
                },
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White)
                else Text(tx("Create visitor pass", "建立通行证"))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel", "取消")) } },
    )
}
private fun LocalDateTime.withDate(date: LocalDate): LocalDateTime =
    LocalDateTime.of(date, toLocalTime())

private fun LocalDateTime.withTime(time: LocalTime): LocalDateTime =
    LocalDateTime.of(toLocalDate(), time)

@Composable
private fun CvpmsFormDialog(title: String, fields: List<FieldSpec>, busy: Boolean, errorMessage: String, onDismiss: () -> Unit, onSubmit: (JsonObject) -> Unit) {
    val values = remember(fields) { fields.associate { it.key to mutableStateOf(it.initial) } }
    val requiredFields = fields.filter { !it.label.contains("optional", true) }
    val canSubmit = requiredFields.all { values[it.key]?.value?.isNotBlank() == true }
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("COMMUNITY SERVICES"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold, letterSpacing = 1.sp)
                Text(tx(title), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(Modifier.heightIn(max = 500.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(11.dp)) {
                if (errorMessage.isNotBlank()) {
                    Text(errorMessage, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                }
                fields.forEach { field ->
                    val state = values[field.key]!!
                    OutlinedTextField(
                        value = state.value,
                        onValueChange = { state.value = it },
                        label = { Text(tx(field.label)) },
                        modifier = Modifier.fillMaxWidth(),
                        singleLine = !field.key.contains("purpose") && !field.key.contains("description") && !field.key.contains("notes"),
                        minLines = if (field.key.contains("purpose") || field.key.contains("description") || field.key.contains("notes")) 2 else 1,
                        visualTransformation = if (field.secret) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
                        shape = RoundedCornerShape(13.dp),
                        keyboardOptions = if (field.key.contains("phone") || field.key.contains("plate")) KeyboardOptions(keyboardType = KeyboardType.Text) else KeyboardOptions.Default,
                    )
                }
            }
        },
        confirmButton = {
            Button(
                enabled = !busy && canSubmit,
                onClick = {
                    val payload = JsonObject()
                    fields.forEach { field ->
                        val value = values[field.key]?.value?.trim().orEmpty()
                        if (value.isNotBlank()) payload.addProperty(field.key, value)
                    }
                    onSubmit(payload)
                },
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White) else Text(tx("Review and submit","确认并提交"))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel"), color = CvpmsTokens.SecondaryText) } }
    )
}

@Composable
private fun ConfirmInputDialog(title: String, description: String, label: String, onDismiss: () -> Unit, onConfirm: (String) -> Unit) {
    var value by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = { Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(11.dp)) {
                Text(tx(description), style = MaterialTheme.typography.bodySmall)
                OutlinedTextField(value, { value = it }, label = { Text(label) }, singleLine = true, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(13.dp))
            }
        },
        confirmButton = {
            Button(enabled = value.isNotBlank(), onClick = { onConfirm(value.trim()) }, shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy)) { Text(tx("Continue","继续")) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel")) } }
    )
}

@Composable
private fun ConfirmActionDialog(title: String, description: String, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = { Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold) },
        text = { Text(description, style = MaterialTheme.typography.bodySmall) },
        confirmButton = {
            Button(onClick = onConfirm, shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy)) { Text(tx("Confirm","确认")) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel")) } }
    )
}

@Composable
private fun VerifyCollectionDialog(
    parcel: JsonObject?,
    collectors: JsonArray,
    busy: Boolean,
    message: String,
    onDismiss: () -> Unit,
    onConfirm: (String, String) -> Unit,
) {
    val soleCollector = if (collectors.size() == 1 && collectors[0].isJsonObject) collectors[0].asJsonObject else null
    val soleCollectorId = soleCollector?.get("profiles_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
    val soleCollectorName = displayOrDash(soleCollector?.get("full_name")?.takeUnless { it.isJsonNull }?.asString)
    val soleCollectorType = displayOrDash(soleCollector?.get("authorization_type")?.takeUnless { it.isJsonNull }?.asString)
    var selectedCollectorId by remember(collectors) { mutableStateOf(soleCollectorId) }
    var selectedCollectorLabel by remember(collectors) {
        mutableStateOf(if (soleCollector != null) "$soleCollectorName · $soleCollectorType" else "")
    }
    var menuExpanded by remember { mutableStateOf(false) }
    var code by remember { mutableStateOf("") }

    val parcelLabel = displayOrDash(
        parcel?.get("parcel_label")?.takeUnless { it.isJsonNull }?.asString?.takeIf { it.isNotBlank() }
            ?: parcel?.get("description")?.takeUnless { it.isJsonNull }?.asString?.takeIf { it.isNotBlank() }
            ?: parcel?.get("tracking_number")?.takeUnless { it.isJsonNull }?.asString?.takeIf { it.isNotBlank() }
            ?: parcel?.get("courier_company")?.takeUnless { it.isJsonNull }?.asString,
    )
    val unitCode = displayOrDash(parcel?.get("unit_code")?.takeUnless { it.isJsonNull }?.asString)
    val recipientName = displayOrDash(parcel?.get("recipient_name")?.takeUnless { it.isJsonNull }?.asString)
    val courier = displayOrDash(parcel?.get("courier_company")?.takeUnless { it.isJsonNull }?.asString)
    val tracking = displayOrDash(parcel?.get("tracking_number")?.takeUnless { it.isJsonNull }?.asString)
    val description = displayOrDash(parcel?.get("description")?.takeUnless { it.isJsonNull }?.asString)

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("PARCEL COLLECTION"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold, letterSpacing = 1.sp)
                Text(tx("Verify collection", "验证包裹领取"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(11.dp)) {
                Card(
                    colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Navy.copy(alpha = 0.04f)),
                    shape = RoundedCornerShape(14.dp),
                    border = androidx.compose.foundation.BorderStroke(1.dp, CvpmsTokens.Border),
                    elevation = CardDefaults.cardElevation(0.dp),
                ) {
                    Column(Modifier.fillMaxWidth().padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(parcelLabel, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy)
                        Text(listOf(recipientName, unitCode).joinToString(" · "),
                            style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.SecondaryText)
                        val trackingLabel = if (tracking.isBlank()) tx("No tracking number", "没有物流单号")
                            else "${tx("Tracking")}: $tracking"
                        Text("$courier · $trackingLabel",
                            style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                        Text(if (description == parcelLabel) "-" else description,
                            style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                    }
                }
                when {
                    collectors.size() == 1 && selectedCollectorId.isNotBlank() -> {
                        Card(
                            colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Navy.copy(alpha = 0.04f)),
                            shape = RoundedCornerShape(12.dp),
                            elevation = CardDefaults.cardElevation(0.dp),
                        ) {
                            Row(Modifier.fillMaxWidth().padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Outlined.Person, null, tint = CvpmsTokens.Teal)
                                Spacer(Modifier.width(8.dp))
                                Column {
                                    Text(selectedCollectorLabel, fontWeight = FontWeight.SemiBold)
                                    Text(tx("Auto-selected", "已自动选择"),
                                        style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                                }
                            }
                        }
                    }
                    collectors.size() > 1 -> {
                        Box {
                            OutlinedButton(onClick = { menuExpanded = true }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(13.dp)) {
                                Text(selectedCollectorLabel.ifBlank { tx("Select authorized collector", "选择获授权的领取人") }, modifier = Modifier.weight(1f))
                                Text(tx("⌄"))
                            }
                            DropdownMenu(expanded = menuExpanded, onDismissRequest = { menuExpanded = false }) {
                                collectors.forEach { element ->
                                    if (element.isJsonObject) {
                                        val collector = element.asJsonObject
                                        val id = collector.get("profiles_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                        val label = "${displayOrDash(collector.get("full_name")?.takeUnless { it.isJsonNull }?.asString)} · ${displayOrDash(collector.get("authorization_type")?.takeUnless { it.isJsonNull }?.asString)}"
                                        DropdownMenuItem(text = { Text(label) }, onClick = {
                                            selectedCollectorId = id
                                            selectedCollectorLabel = label
                                            menuExpanded = false
                                        })
                                    }
                                }
                            }
                        }
                    }
                    else -> Text(tx("No active authorized collector is available for this parcel.", "此包裹目前没有有效的获授权领取人。"),
                        color = CvpmsTokens.Warning, style = MaterialTheme.typography.bodySmall)
                }
                if (message.isNotBlank()) PremiumMessageStrip(message)
                OutlinedTextField(
                    value = code,
                    onValueChange = { code = normalizeOtpInput(it) },
                    label = { Text(tx("6-digit OTP", "6 位 OTP")) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(13.dp),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                )
            }
        },
        confirmButton = {
            Button(enabled = !busy && selectedCollectorId.isNotBlank() && isCompleteOtp(code), onClick = { onConfirm(selectedCollectorId, code) },
                shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy)) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White)
                else Text(tx("Verify and collect", "验证并完成领取"))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel")) } }
    )
}

@Composable
private fun ChangePasswordDialog(busy: Boolean, onDismiss: () -> Unit, onConfirm: (String, String) -> Unit) {
    var old by remember { mutableStateOf("") }
    var new by remember { mutableStateOf("") }
    val newPasswordStrong = ResidentRegistrationValidator.isPasswordStrong(new)
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = { Text(tx("Change password","更改密码"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                OutlinedTextField(old, { old = it }, label = { Text(tx("Current password","当前密码")) }, modifier = Modifier.fillMaxWidth(), singleLine = true, visualTransformation = PasswordVisualTransformation(), shape = RoundedCornerShape(13.dp))
                OutlinedTextField(
                    value = new,
                    onValueChange = { new = it },
                    label = { Text(tx("New password","新密码")) },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    shape = RoundedCornerShape(13.dp),
                    isError = new.isNotEmpty() && !newPasswordStrong,
                    supportingText = {
                        Text(
                            tx("At least 8 characters, including uppercase, lowercase, number and symbol.",
                                "至少 8 个字符，并包含大写字母、小写字母、数字和符号。"),
                            color = if (new.isBlank() || newPasswordStrong) CvpmsTokens.SecondaryText else CvpmsTokens.Error,
                        )
                    },
                )
            }
        },
        confirmButton = {
            Button(enabled = !busy && old.isNotBlank() && newPasswordStrong, onClick = { onConfirm(old, new) }, shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy)) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White) else Text(tx("Update password","更新密码"))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel","取消")) } }
    )
}

@Composable
private fun OneTimeSecretDialog(title: String, description: String, value: String, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("SECURE CREDENTIAL"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold, letterSpacing = 0.8.sp)
                Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(11.dp)) {
                Text(description, style = MaterialTheme.typography.bodySmall)
                Surface(color = CvpmsTokens.SoftBlue, shape = RoundedCornerShape(16.dp)) {
                    Text(value, modifier = Modifier.fillMaxWidth().padding(18.dp), style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy)
                }
                Text(tx("Shown once. Save it before closing.", "此代码只显示一次，关闭前请保存。"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
            }
        },
        confirmButton = {
            Button(onClick = onDismiss, shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy)) { Text(tx("Done")) }
        }
    )
}

@Composable
private fun QrPassDialog(
    qrPayload: String,
    visitorName: String,
    expiresAt: String,
    onSave: (Bitmap) -> Unit,
    onShare: (Bitmap) -> Unit,
    onDismiss: () -> Unit,
) {
    val bitmap = remember(qrPayload) { makeQrBitmap(qrPayload) }
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("VISITOR PRE-APPROVAL"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold, letterSpacing = 0.9.sp)
                Text(tx("Visitor pass created","访客通行证已建立"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(11.dp)) {
                if (bitmap != null) {
                    Surface(color = Color.White, shape = RoundedCornerShape(16.dp)) {
                        Image(bitmap.asImageBitmap(), contentDescription = tx("One-time visitor QR pass"), modifier = Modifier.padding(10.dp).size(208.dp))
                    }
                }
                Text(displayOrDash(visitorName), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy)
                Text(tx("Valid until: ", "有效至：") + displayOrDash(expiresAt), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                Text(tx("Keep this QR private.", "请勿公开此 QR。"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Warning)
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedButton(
                        modifier = Modifier.weight(1f),
                        enabled = bitmap != null,
                        onClick = { bitmap?.let(onSave) },
                        shape = RoundedCornerShape(12.dp),
                    ) { Icon(Icons.Outlined.Download, null); Spacer(Modifier.width(5.dp)); Text(tx("Save QR", "保存 QR")) }
                    OutlinedButton(
                        modifier = Modifier.weight(1f),
                        enabled = bitmap != null,
                        onClick = { bitmap?.let(onShare) },
                        shape = RoundedCornerShape(12.dp),
                    ) { Icon(Icons.Outlined.Share, null); Spacer(Modifier.width(5.dp)); Text(tx("Share", "分享")) }
                }
            }
        },
        confirmButton = {
            Button(onClick = onDismiss, shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy)) { Text(tx("Done")) }
        }
    )
}

private fun formatVisitorDateTime(value: String): String =
    if (value.isBlank()) "-" else runCatching {
        OffsetDateTime.parse(value).format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm"))
    }.getOrDefault(value).ifBlank { "-" }

private fun saveVisitorQrImage(context: Context, bitmap: Bitmap, visitorName: String) {
    val fileName = "CVPMS_Visitor_QR_${System.currentTimeMillis()}.png"
    try {
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/CVPMS")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val uri = context.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IOException("Unable to create image in Photos.")
            context.contentResolver.openOutputStream(uri)?.use { output ->
                if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) throw IOException("Unable to encode QR image.")
            } ?: throw IOException("Unable to write QR image.")
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            context.contentResolver.update(uri, values, null, null)
        } else {
            val directory = context.getExternalFilesDir(Environment.DIRECTORY_PICTURES) ?: context.filesDir
            val file = File(directory, fileName)
            FileOutputStream(file).use { output ->
                if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) throw IOException("Unable to encode QR image.")
            }
        }
        Toast.makeText(context, context.getString(android.R.string.ok) + " — " + visitorName + " QR saved", Toast.LENGTH_LONG).show()
    } catch (error: Exception) {
        Toast.makeText(context, "Unable to save QR: ${error.message ?: "unknown error"}", Toast.LENGTH_LONG).show()
    }
}

private fun shareVisitorQrImage(context: Context, bitmap: Bitmap, visitorName: String) {
    try {
        val directory = File(context.cacheDir, "shared_visitor_qr").apply { mkdirs() }
        val file = File(directory, "visitor_qr_${System.currentTimeMillis()}.png")
        FileOutputStream(file).use { output ->
            if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) throw IOException("Unable to encode QR image.")
        }
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "CVPMS visitor pass — $visitorName")
            clipData = ClipData.newUri(context.contentResolver, "Visitor QR", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(intent, context.getString(android.R.string.untitled)))
    } catch (error: Exception) {
        Toast.makeText(context, "Unable to share QR: ${error.message ?: "unknown error"}", Toast.LENGTH_LONG).show()
    }
}

@Composable
private fun MessageStrip(message: String) {
    Surface(color = MaterialTheme.colorScheme.secondaryContainer, shape = RoundedCornerShape(10.dp)) {
        Text(message, modifier = Modifier.fillMaxWidth().padding(12.dp), style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
private fun EmptyState(title: String, detail: String, onRetry: () -> Unit) {
    Column(Modifier.fillMaxWidth().padding(vertical = 34.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Icons.Outlined.Inbox, contentDescription = null, modifier = Modifier.size(36.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        TextButton(onClick = onRetry) { Text(tx("Refresh","刷新")) }
    }
}

@Composable
private fun routeTitle(route: String, role: String) = tx(
    when (route) {
        "accounts" -> "User Account Management"
        "units" -> when (role) {
            "ADMIN" -> "Unit Management"
            "GUARD" -> "Residential Units"
            else -> "My Unit"
        }
        "residents" -> "Resident Management"
        "visitors" -> when (role) { "RESIDENT" -> "Unit Visitor Records"; "ADMIN" -> "Community Visitor Records"; else -> "Visitor Record Management" }
        "preapprovals" -> if (role == "RESIDENT") "My Visitor Passes" else "Visitor Pre-Approval Management"
        "parcels" -> if (role == "RESIDENT") "My Parcels" else "Parcel Receiving Management"
        "collections" -> when (role) {
            "GUARD" -> "Parcel Collection Verification"
            "RESIDENT" -> "My Collection Records"
            else -> "Parcel Collection Management"
        }
        "notifications" -> "Notifications"
        else -> "CVPMS"
    },
    when (route) {
        "accounts" -> "用户账号管理"
        "units" -> when (role) {
            "ADMIN" -> "住宅单位管理"
            "GUARD" -> "住宅单位"
            else -> "我的住宅单位"
        }
        "residents" -> "住户管理"
        "visitors" -> when (role) { "RESIDENT" -> "住宅单位访客记录"; "ADMIN" -> "社区访客记录"; else -> "访客记录管理" }
        "preapprovals" -> if (role == "RESIDENT") "我的访客通行证" else "访客预先批准管理"
        "parcels" -> if (role == "RESIDENT") "我的包裹" else "包裹接收管理"
        "collections" -> when (role) {
            "GUARD" -> "包裹领取核验"
            "RESIDENT" -> "我的包裹领取记录"
            else -> "包裹领取管理"
        }
        "notifications" -> "通知"
        else -> "CVPMS"
    }
)

@Composable
private fun routeSubtitle(route: String, role: String) = tx(
    when (route) {
        "accounts" -> "Manage account roles and access status."
        "units" -> when (role) {
            "RESIDENT" -> "View your active residential unit."
            "GUARD" -> "Find the destination residential Unit."
            else -> "Create and manage residential units."
        }
        "residents" -> "View and manage Resident accounts and Unit memberships."
        "household" -> "View Residents with independent accounts linked to your Unit."
        "visitors" -> when (role) {
            "GUARD" -> "Register walk-in visitors and record departures."
            "RESIDENT" -> "Review visitor entry records for your shared Unit."
            "ADMIN" -> "Review visitor entry history across the community."
            else -> "Review visitor entry history for your unit."
        }
        "preapprovals" -> if (role == "RESIDENT") "Create and review passes for your visitors." else "Create, review and cancel one-time visitor passes."
        "parcels" -> when (role) {
            "GUARD" -> "Register parcels received at the gate."
            "RESIDENT" -> "View parcels assigned to you or shared with you."
            else -> "Track parcels awaiting collection."
        }
        "collections" -> when (role) {
            "GUARD" -> "Match the parcel and collector. Verify the 6-digit OTP before handover."
            "RESIDENT" -> "View completed parcel collection records."
            else -> "Review parcel collection records."
        }
        "notifications" -> ""
        else -> "Review current records and status."
    },
    when (route) {
        "accounts" -> "管理账号角色与访问状态。"
        "units" -> when (role) {
            "RESIDENT" -> "查看已关联的住宅单位。"
            "GUARD" -> "查找访客要前往的住宅单位。"
            else -> "建立及管理住宅单位。"
        }
        "residents" -> "查看及管理住户账号与住宅单位关联。"
        "household" -> "查看关联到同一住宅单位的独立住户账号。"
        "visitors" -> when (role) {
            "GUARD" -> "登记临时访客及离场记录。"
            "RESIDENT" -> "查看同一住宅单位的访客出入记录。"
            "ADMIN" -> "查看整个社区的访客出入记录。"
            else -> "查看本单位访客出入记录。"
        }
        "preapprovals" -> if (role == "RESIDENT") "建立并查看访客通行证。" else "建立、查看及取消一次性访客通行证。"
        "parcels" -> when (role) {
            "GUARD" -> "登记门岗接收的包裹。"
            "RESIDENT" -> "查看分配给你或与你共享的包裹。"
            else -> "追踪等待领取的包裹。"
        }
        "collections" -> when (role) {
            "GUARD" -> "核对包裹与领取人，并在交付前验证 6 位 OTP。"
            "RESIDENT" -> "查看已完成的包裹领取记录。"
            else -> "查看包裹领取记录。"
        }
        "notifications" -> ""
        else -> "查看当前记录与状态。"
    }
)

@Composable
private fun emptyDescription(route: String, role: String) = tx(
    when (route) {
        "accounts" -> "No accounts are available yet."
        "units" -> "No units found. Create a residential unit first."
        "residents" -> "No resident accounts found."
        "household" -> "No active Residents are linked to this Unit yet."
        "visitors" -> if (role == "RESIDENT") "No visitor records found for your Unit." else "No visitor records found."
        "preapprovals" -> "No visitor passes yet. Create a pass before your guest arrives."
        "parcels" -> "No parcels found."
        "collections" -> if (role == "GUARD")
            "No parcels are waiting for verification. New parcels assigned to a Resident will appear here."
        else "No completed collections yet."
        "notifications" -> "No notifications yet."
        else -> "Nothing to show yet."
    },
    when (route) {
        "accounts" -> "目前没有账号资料。"
        "units" -> "目前没有住宅单位，请先建立住宅单位。"
        "residents" -> "目前没有住户账号。"
        "household" -> "目前没有其他有效住户关联到此住宅单位。"
        "visitors" -> if (role == "RESIDENT") "本住宅单位目前没有访客记录。" else "目前没有访客记录。"
        "preapprovals" -> "目前没有访客通行证。请在访客抵达前建立通行证。"
        "parcels" -> "目前没有包裹记录。"
        "collections" -> if (role == "GUARD")
            "目前没有等待核验的包裹。指定收件住户的新包裹会显示在这里。"
        else "目前还没有已完成的包裹领取记录。"
        "notifications" -> "目前没有通知。"
        else -> "目前没有可显示的资料。"
    }
)

@Composable
private fun readable(key: String): String = tx(
    key.replace('_', ' ').replaceFirstChar { it.uppercase() },
    when (key) {
        "display_name" -> "显示名称"
        "email" -> "电子邮箱"
        "phone" -> "电话"
        "role" -> "角色"
        "status" -> "状态"
        "unit_code" -> "住宅单位"
        "unit_number" -> "单位编号"
        "block" -> "楼栋"
        "floor_label" -> "楼层"
        "member_count" -> "成员数量"
        "vehicle_plate" -> "车牌号码"
        "purpose" -> "访客目的"
        "checked_in_at" -> "入场时间"
        "checked_out_at" -> "离场时间"
        "visitor_phone" -> "访客电话"
        "expected_at" -> "预计到访时间"
        "expires_at" -> "有效期限"
        "parcel_label" -> "包裹识别名称"
        "courier_company" -> "快递公司"
        "tracking_number" -> "物流单号"
        "description" -> "说明"
        "notification_status" -> "通知状态"
        "received_at" -> "接收时间"
        "parcels_id" -> "包裹编号"
        "collected_at" -> "领取时间"
        "guard_name" -> "保安姓名"
        "created_at" -> "建立时间"
        else -> key.replace('_', ' ').replaceFirstChar { it.uppercase() }
    }
)
private fun JsonElement.asStringOrValue(): String = try { if (isJsonPrimitive) asString else toString() } catch (_: Exception) { toString() }
private fun isSuccess(response: JsonObject): Boolean = response.get("success")?.asBoolean == true
private fun responseMessage(response: JsonObject): String = response.get("message")?.asString ?: "Request completed."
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

private fun friendlyError(error: Exception, language: String = "en"): String = when (error) {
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

private fun makeQrBitmap(payload: String): Bitmap? = try {
    val matrix = QRCodeWriter().encode(payload, BarcodeFormat.QR_CODE, 640, 640)
    val bitmap = Bitmap.createBitmap(640, 640, Bitmap.Config.ARGB_8888)
    for (x in 0 until 640) for (y in 0 until 640) bitmap.setPixel(x, y, if (matrix[x, y]) android.graphics.Color.BLACK else android.graphics.Color.WHITE)
    bitmap
} catch (_: Exception) { null }


@Composable
private fun WalkInVisitorDialog(
    units: JsonArray,
    busy: Boolean,
    errorMessage: String,
    onDismiss: () -> Unit,
    onSubmit: (JsonObject) -> Unit,
) {
    var selectedUnitId by remember { mutableStateOf("") }
    var selectedUnitLabel by remember { mutableStateOf("") }
    var unitQuery by remember { mutableStateOf("") }
    val matchingUnits = findClosestUnits(units, unitQuery)
    var visitorName by remember { mutableStateOf("") }
    var visitorPhone by remember { mutableStateOf("") }
    var vehiclePlate by remember { mutableStateOf("") }
    var purpose by remember { mutableStateOf("") }

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("VISITOR RECORD MANAGEMENT"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                Text(tx("Register walk-in visitor", "登记临时访客"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(
                Modifier.heightIn(max = 520.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(11.dp),
            ) {
                if (errorMessage.isNotBlank()) {
                    Text(errorMessage, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                }
                UnitSearchSelector(
                    query = unitQuery,
                    selectedUnitLabel = selectedUnitLabel,
                    matches = matchingUnits,
                    placeholder = tx("e.g. Block A F4-U2", "例如 Block A F4-U2"),
                    onQueryChange = { value ->
                        unitQuery = value
                        selectedUnitId = ""
                        selectedUnitLabel = ""
                    },
                    onSelect = { unit ->
                        selectedUnitId = unit.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        selectedUnitLabel = unit.get("unit_code")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        unitQuery = ""
                    },
                )
                OutlinedTextField(
                    value = visitorName,
                    onValueChange = { visitorName = it },
                    label = { Text(tx("Visitor name", "访客姓名")) },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    shape = RoundedCornerShape(13.dp),
                )
                OutlinedTextField(
                    value = visitorPhone,
                    onValueChange = { visitorPhone = it },
                    label = { Text(tx("Phone (optional)", "电话（选填）")) },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                    shape = RoundedCornerShape(13.dp),
                )
                OutlinedTextField(
                    value = vehiclePlate,
                    onValueChange = { vehiclePlate = it },
                    label = { Text(tx("Vehicle plate (optional)", "车牌号码（选填）")) },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    shape = RoundedCornerShape(13.dp),
                )
                OutlinedTextField(
                    value = purpose,
                    onValueChange = { purpose = it },
                    label = { Text(tx("Purpose of visit", "访客目的")) },
                    modifier = Modifier.fillMaxWidth(),
                    minLines = 2,
                    shape = RoundedCornerShape(13.dp),
                )
            }
        },
        confirmButton = {
            Button(
                enabled = !busy && selectedUnitId.isNotBlank() && visitorName.isNotBlank(),
                onClick = {
                    onSubmit(JsonObject().apply {
                        addProperty("residential_units_id", selectedUnitId)
                        addProperty("visitor_name", visitorName.trim())
                        if (visitorPhone.isNotBlank()) addProperty("visitor_phone", visitorPhone.trim())
                        if (vehiclePlate.isNotBlank()) addProperty("vehicle_plate", vehiclePlate.trim())
                        if (purpose.isNotBlank()) addProperty("purpose", purpose.trim())
                    })
                },
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White)
                else Text(tx("Register visitor", "登记访客"))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(tx("Cancel", "取消")) }
        },
    )
}


@Composable
private fun PendingCollectionPickerDialog(
    parcels: JsonArray,
    onDismiss: () -> Unit,
    onSelect: (JsonObject) -> Unit,
) {
    var parcelQuery by remember(parcels) { mutableStateOf("") }
    val matchingParcels = findClosestParcels(parcels, parcelQuery)

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("PARCEL COLLECTION"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                Text(tx("Select parcel to verify", "选择要核验的包裹"), style = MaterialTheme.typography.titleLarge, color = CvpmsTokens.Navy, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(
                Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(9.dp),
            ) {
                OutlinedTextField(
                    value = parcelQuery,
                    onValueChange = { parcelQuery = it },
                    label = { Text(tx("Search parcel", "搜索包裹")) },
                    placeholder = { Text(tx("Name / recipient / tracking", "名称 / 收件人 / 物流编号")) },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    shape = RoundedCornerShape(13.dp),
                    trailingIcon = {
                        if (parcelQuery.isBlank()) {
                            Icon(Icons.Outlined.Search, contentDescription = tx("Search parcels", "搜索包裹"), tint = CvpmsTokens.Teal)
                        } else {
                            IconButton(onClick = { parcelQuery = "" }) {
                                Icon(Icons.Outlined.Close, contentDescription = tx("Clear search", "清除搜索"))
                            }
                        }
                    },
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        tx(if (parcelQuery.isBlank()) "RECENT PARCELS" else "MATCHING PARCELS",
                            if (parcelQuery.isBlank()) "最新包裹" else "匹配的包裹"),
                        style = MaterialTheme.typography.labelMedium,
                        color = CvpmsTokens.Navy,
                        fontWeight = FontWeight.Bold,
                    )
                    Spacer(Modifier.weight(1f))
                    Text(
                        tx("${matchingParcels.size} results", "${matchingParcels.size} 个结果"),
                        style = MaterialTheme.typography.labelSmall,
                        color = CvpmsTokens.Teal,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
                if (matchingParcels.isEmpty()) {
                    Text(
                        tx(if (parcels.size() == 0) "No pending parcels." else "No matching parcels.",
                            if (parcels.size() == 0) "目前没有待领取的包裹。" else "没有找到匹配的包裹。"),
                        style = MaterialTheme.typography.bodySmall,
                        color = CvpmsTokens.SecondaryText,
                        modifier = Modifier.padding(vertical = 8.dp),
                    )
                } else {
                    matchingParcels.forEachIndexed { index, parcel ->
                        val label = parcel.get("parcel_label")?.takeUnless { it.isJsonNull }?.asString?.takeIf { it.isNotBlank() }
                            ?: parcel.get("description")?.takeUnless { it.isJsonNull }?.asString?.takeIf { it.isNotBlank() }
                            ?: parcel.get("tracking_number")?.takeUnless { it.isJsonNull }?.asString?.takeIf { it.isNotBlank() }
                            ?: "-"
                        val courier = parcel.get("courier_company")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        val tracking = parcel.get("tracking_number")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        val recipient = parcel.get("recipient_name")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        val unit = parcel.get("unit_code")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        val description = parcel.get("description")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                        val receivedAt = parcel.get("received_at")?.takeUnless { it.isJsonNull }?.asString.orEmpty()

                        Card(
                            onClick = { onSelect(parcel) },
                            modifier = Modifier.fillMaxWidth(),
                            shape = RoundedCornerShape(14.dp),
                            colors = CardDefaults.cardColors(
                                containerColor = if (index == 0) CvpmsTokens.Teal.copy(alpha = 0.07f) else CvpmsTokens.Surface,
                            ),
                            border = BorderStroke(1.dp, if (index == 0) CvpmsTokens.Teal.copy(alpha = 0.55f) else CvpmsTokens.Border),
                            elevation = CardDefaults.cardElevation(0.dp),
                        ) {
                            Row(
                                Modifier.fillMaxWidth().padding(12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                Surface(
                                    shape = RoundedCornerShape(8.dp),
                                    color = if (index == 0) CvpmsTokens.Teal else CvpmsTokens.Navy.copy(alpha = 0.10f),
                                ) {
                                    Text(
                                        "${index + 1}",
                                        modifier = Modifier.padding(horizontal = 9.dp, vertical = 6.dp),
                                        color = if (index == 0) Color.White else CvpmsTokens.Navy,
                                        style = MaterialTheme.typography.labelMedium,
                                        fontWeight = FontWeight.Bold,
                                    )
                                }
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                    Text(label, style = MaterialTheme.typography.titleSmall, color = CvpmsTokens.Navy, fontWeight = FontWeight.Bold)
                                    Text(
                                        "${displayOrDash(recipient)} · ${displayOrDash(unit)}",
                                        style = MaterialTheme.typography.bodySmall,
                                        color = CvpmsTokens.PrimaryText,
                                    )
                                    Text(
                                        "${displayOrDash(courier)} · ${tx("Tracking")}: ${displayOrDash(tracking)}",
                                        style = MaterialTheme.typography.labelSmall,
                                        color = CvpmsTokens.SecondaryText,
                                    )
                                    Text(
                                        if (description.isNotBlank() && description != label) description else "-",
                                        style = MaterialTheme.typography.labelSmall,
                                        color = CvpmsTokens.SecondaryText,
                                    )
                                    Text(
                                        tx("Received: ") + formatVisitorDateTime(receivedAt),
                                        style = MaterialTheme.typography.labelSmall,
                                        color = CvpmsTokens.SecondaryText,
                                    )
                                }
                                Icon(Icons.Outlined.ArrowForward, contentDescription = tx("Select parcel", "选择包裹"), tint = CvpmsTokens.Teal)
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onClick = onDismiss) { Text(tx("Cancel")) } },
    )
}


@Composable
private fun AssignParcelOwnerDialog(
    residents: JsonArray,
    busy: Boolean,
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    var selectedId by remember(residents) { mutableStateOf("") }
    var selectedName by remember(residents) { mutableStateOf("") }
    var expanded by remember { mutableStateOf(false) }

    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("PARCEL OWNER"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                Text(tx("Assign unassigned parcel"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Box {
                    OutlinedButton(
                        onClick = { expanded = true },
                        modifier = Modifier.fillMaxWidth(),
                        shape = RoundedCornerShape(13.dp),
                    ) {
                        Text(selectedName.ifBlank { tx("Select active Resident") }, modifier = Modifier.weight(1f))
                        Text(tx("⌄"))
                    }
                    DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                        residents.forEach { element ->
                            if (element.isJsonObject) {
                                val resident = element.asJsonObject
                                DropdownMenuItem(
                                    text = { Text(displayOrDash(resident.get("full_name")?.takeUnless { it.isJsonNull }?.asString)) },
                                    onClick = {
                                        selectedId = resident.get("profiles_id")?.asString.orEmpty()
                                        selectedName = displayOrDash(resident.get("full_name")?.takeUnless { it.isJsonNull }?.asString)
                                        expanded = false
                                    },
                                )
                            }
                        }
                    }
                }
                if (residents.size() == 0) {
                    Text(tx("No active Residents are available in this Unit."), color = CvpmsTokens.Warning, style = MaterialTheme.typography.labelSmall)
                }
            }
        },
        confirmButton = {
            Button(
                enabled = !busy && selectedId.isNotBlank(),
                onClick = { onConfirm(selectedId) },
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Color.White)
                else Text(tx("Assign Owner"))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(tx("Cancel")) }
        },
    )
}


@Composable
private fun ManageParcelSharesDialog(
    shares: JsonArray,
    onDismiss: () -> Unit,
    onRevoke: (String) -> Unit,
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(tx("PARCEL PRIVACY"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                Text(tx("Shared access"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            }
        },
        text = {
            Column(
                Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                if (shares.size() == 0) {
                    Text(tx("This parcel is not currently shared with anyone."), style = MaterialTheme.typography.bodySmall)
                }
                shares.forEach { element ->
                    if (element.isJsonObject) {
                        val share = element.asJsonObject
                        val shareId = share.get("share_id")?.asString.orEmpty()
                        val status = share.get("status")?.asString?.uppercase().orEmpty()
                        Card(
                            colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface),
                            shape = RoundedCornerShape(14.dp),
                            border = androidx.compose.foundation.BorderStroke(1.dp, CvpmsTokens.Border),
                            elevation = CardDefaults.cardElevation(0.dp),
                        ) {
                            Row(
                                Modifier.fillMaxWidth().padding(12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(9.dp),
                            ) {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                    Text(displayOrDash(share.get("display_name")?.takeUnless { it.isJsonNull }?.asString), fontWeight = FontWeight.SemiBold)
                                    Text(displayOrDash(status), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                                }
                                if (status == "ACTIVE" && shareId.isNotBlank()) {
                                    TextButton(onClick = { onRevoke(shareId) }) {
                                        Text(tx("Revoke"), color = CvpmsTokens.Error)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text(tx("Done")) }
        },
        dismissButton = {},
    )
}


@SuppressLint("MissingPermission")
private fun showVisitorPassPhoneNotification(context: Context, visitorName: String, preapprovalId: String) {
    val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    val channelId = "cvpms_visitor_passes"
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val channel = NotificationChannel(
            channelId,
            "Visitor pass alerts",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Alerts when a Resident creates a visitor QR pass"
            enableVibration(true)
        }
        manager.createNotificationChannel(channel)
    }
    val openIntent = Intent(context, MainActivity::class.java).apply {
        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
        putExtra(EXTRA_NOTIFICATION_ENTITY_ID, preapprovalId)
    }
    val pendingIntent = PendingIntent.getActivity(
        context,
        preapprovalId.hashCode(),
        openIntent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
    val displayName = displayOrDash(visitorName)
    val notification = Notification.Builder(context, channelId)
        .setSmallIcon(android.R.drawable.ic_dialog_info)
        .setContentTitle("Visitor QR pass created")
        .setContentText("$displayName's visitor pass is ready. Tap to view its details.")
        .setContentIntent(pendingIntent)
        .setAutoCancel(true)
        .setCategory(Notification.CATEGORY_EVENT)
        .setVisibility(Notification.VISIBILITY_PRIVATE)
        .setPriority(Notification.PRIORITY_HIGH)
        .build()
    manager.notify(preapprovalId.hashCode(), notification)
}
