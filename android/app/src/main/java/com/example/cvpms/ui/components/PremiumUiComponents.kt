package com.example.cvpms

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.clickable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.Inbox
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.cvpms.ui.theme.CvpmsTokens
import com.google.gson.JsonArray
import com.google.gson.JsonObject
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import androidx.compose.ui.text.style.TextOverflow

@Composable
fun PremiumMessageStrip(
    message: String,
    isSuccess: Boolean = false,
    isError: Boolean = false,
) {
    val background = when {
        isSuccess -> CvpmsTokens.SoftTeal
        isError -> CvpmsTokens.SoftRed
        else -> CvpmsTokens.SoftBlue
    }
    val foreground = when {
        isSuccess -> CvpmsTokens.Success
        isError -> CvpmsTokens.Error
        else -> CvpmsTokens.Blue
    }
    val messageIcon = when {
        isSuccess -> Icons.Outlined.CheckCircle
        isError -> Icons.Outlined.ErrorOutline
        else -> Icons.Outlined.Info
    }
    Surface(color = background, shape = RoundedCornerShape(12.dp), modifier = Modifier.fillMaxWidth()) {
        Row(
            Modifier.padding(horizontal = 13.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(9.dp),
        ) {
            Icon(messageIcon, null, tint = foreground, modifier = Modifier.size(18.dp))
            Text(
                displayOrDash(message),
                Modifier.weight(1f),
                style = MaterialTheme.typography.bodySmall,
                color = foreground,
            )
        }
    }
}

@Composable
fun PremiumEmptyState(title:String,detail:String,onRetry:()->Unit) {
    Card(modifier=Modifier.fillMaxWidth(),colors=CardDefaults.cardColors(containerColor=CvpmsTokens.Surface),shape=RoundedCornerShape(18.dp),border=BorderStroke(1.dp,CvpmsTokens.Border),elevation=CardDefaults.cardElevation(0.dp)) {
        Column(Modifier.fillMaxWidth().padding(horizontal=22.dp,vertical=28.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(9.dp)) {
            Surface(color=CvpmsTokens.SoftBlue,shape=RoundedCornerShape(16.dp),modifier=Modifier.size(54.dp)){Icon(Icons.Outlined.Inbox,null,modifier=Modifier.padding(15.dp),tint=CvpmsTokens.Blue)}
            Text(tx(title),style=MaterialTheme.typography.titleMedium,fontWeight=FontWeight.Bold,color=CvpmsTokens.Navy)
            Text(displayOrDash(detail),style=MaterialTheme.typography.bodySmall,color=CvpmsTokens.SecondaryText)
            OutlinedButton(onClick=onRetry,shape=RoundedCornerShape(11.dp)){Icon(Icons.Outlined.Refresh,null);Spacer(Modifier.width(6.dp));Text(tx("Refresh data"))}
        }
    }
}

@Composable
fun PremiumStatusBadge(value:String) {
    val state=value.uppercase()
    val (bg,fg)=when {
        state in setOf("ACTIVE","COLLECTED","CHECKED_OUT","SENT","USED","ACCEPTED")->CvpmsTokens.SoftTeal to CvpmsTokens.Success
        state.contains("PENDING")||state=="AWAITING_COLLECTION"||state=="NOT_SENT"->CvpmsTokens.SoftAmber to CvpmsTokens.Warning
        state.contains("REJECT")||state.contains("FAIL")||state.contains("EXPIRED")||state.contains("CANCEL")||state=="SUSPENDED"->CvpmsTokens.SoftRed to CvpmsTokens.Error
        else->CvpmsTokens.SoftBlue to CvpmsTokens.Blue
    }
    val statusLabel = if (state == "SUSPENDED") accountStatusDisplayLabel(state) else
        displayOrDash(value.takeIf { it.isNotBlank() }?.lowercase()?.split('_')?.joinToString(" ") { word -> word.replaceFirstChar { it.uppercase() } })
    Surface(color=bg,contentColor=fg,shape=RoundedCornerShape(50)){Text(tx(statusLabel),Modifier.padding(horizontal=10.dp,vertical=5.dp),style=MaterialTheme.typography.labelSmall,fontWeight=FontWeight.SemiBold,maxLines=1)}
}

@Composable
private fun jsonDisplayText(item: JsonObject, key: String): String? =
    item.get(key)?.takeUnless { it.isJsonNull }?.let { element ->
        runCatching { if (element.isJsonPrimitive) element.asString else element.toString() }.getOrNull()
    }?.takeIf { it.isNotBlank() }

@Composable
fun PremiumDataRecordCard(
    item: JsonObject,
    route: String,
    role: String,
    detailsExpanded: Boolean,
    onToggleDetails: () -> Unit,
    onLoadUnitMembers: (String, (Result<JsonArray>) -> Unit) -> Unit,
    onLoadParcelShares: (String, (Result<JsonArray>) -> Unit) -> Unit,
    onAction: (String) -> Unit,
    onRevealUnitKey: (String, (String) -> Unit) -> Unit,
    onClick: () -> Unit = {},
) {
    val title = when (route) {
        "accounts" -> displayOrDash(jsonDisplayText(item, "display_name") ?: jsonDisplayText(item, "email"))
        "units" -> displayOrDash(jsonDisplayText(item, "unit_code"))
        "residents" -> displayOrDash(jsonDisplayText(item, "display_name") ?: jsonDisplayText(item, "email"))
        "household" -> displayOrDash(jsonDisplayText(item, "display_name"))
        "visitors" -> displayOrDash(jsonDisplayText(item, "visitor_name"))
        "preapprovals" -> displayOrDash(jsonDisplayText(item, "visitor_name"))
        "parcels" -> displayOrDash(jsonDisplayText(item, "parcel_label") ?: jsonDisplayText(item, "recipient_name")
            ?: jsonDisplayText(item, "courier_company") ?: jsonDisplayText(item, "tracking_number"))
        "collections" -> displayOrDash(jsonDisplayText(item, "parcel_label") ?: jsonDisplayText(item, "recipient_name"))
        "notifications" -> displayOrDash(jsonDisplayText(item, "title"))
        else -> displayOrDash(jsonDisplayText(item, "display_name"))
    }
    val keys = when (route) {
        "accounts" -> listOf("email", "role", "status")
        "units" -> listOf("block", "unit_number", "member_count", "status")
        "residents" -> listOf("email", "phone", "status", "units")
        "household" -> listOf("unit_code")
        "visitors" -> listOf("unit_code", "vehicle_plate", "purpose", "status", "checked_in_at", "checked_out_at")
        "preapprovals" -> listOf("unit_code", "visitor_phone", "purpose", "status", "expected_at", "expires_at")
        "parcels" -> if (role == "RESIDENT") {
            listOf("courier_company", "received_at")
        } else {
            listOf("unit_code", "courier_company", "tracking_number", "description", "status", "notification_status", "received_at")
        }
        "collections" -> if (role == "GUARD") {
            listOf("recipient_name", "unit_code", "courier_company", "tracking_number", "received_at")
        } else {
            listOf("parcel_label", "unit_code", "recipient_name", "courier_company", "tracking_number", "collected_at")
        }
        "notifications" -> listOf("message", "created_at")
        else -> item.keySet().toList().take(5)
    }
    val status = item.get("status")?.takeUnless { it.isJsonNull }?.asString
        ?: item.get("notification_status")?.takeUnless { it.isJsonNull }?.asString
    val initials = title.trim().split(Regex("\\s+")).filter { it.isNotBlank() }
        .take(2).mapNotNull { it.firstOrNull()?.uppercase() }.joinToString("").ifBlank { "CV" }
    val recordId = if (route in setOf("accounts", "residents")) {
        item.get("auth_user_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
    } else {
        item.get("id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
    }
    val unitId = if (route == "units") recordId else item.get("residential_units_id")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
    val parcelId = if (route == "parcels") recordId else ""
    val accessKeyStatus = item.get("has_active_access_key")?.takeUnless { it.isJsonNull }
    val unitKeyVersion = item.get("unit_key_version")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
    val revealedUnitKey = remember(unitId, unitKeyVersion) { mutableStateOf("") }
    val unitKeyVisible = remember(unitId, unitKeyVersion) { mutableStateOf(false) }
    val unitKeyLoading = remember(unitId, unitKeyVersion) { mutableStateOf(false) }

    val unitMembers = remember(recordId) { mutableStateOf<JsonArray?>(null) }
    val unitMembersLoading = remember(recordId) { mutableStateOf(false) }
    val unitMembersError = remember(recordId) { mutableStateOf("") }
    val parcelShareRows = remember(recordId) { mutableStateOf<JsonArray?>(null) }
    val parcelSharesLoading = remember(recordId) { mutableStateOf(false) }
    val parcelSharesError = remember(recordId) { mutableStateOf("") }

    fun loadUnitMembers() {
        if (unitId.isBlank() || unitMembersLoading.value) return
        unitMembersLoading.value = true
        unitMembersError.value = ""
        onLoadUnitMembers(unitId) { result ->
            result.onSuccess { unitMembers.value = it }
                .onFailure { unitMembersError.value = it.message ?: "Unable to load details." }
            unitMembersLoading.value = false
        }
    }

    fun loadParcelShares() {
        if (parcelId.isBlank() || parcelSharesLoading.value) return
        parcelSharesLoading.value = true
        parcelSharesError.value = ""
        onLoadParcelShares(parcelId) { result ->
            result.onSuccess { parcelShareRows.value = it }
                .onFailure { parcelSharesError.value = it.message ?: "Unable to load details." }
            parcelSharesLoading.value = false
        }
    }

    LaunchedEffect(detailsExpanded, recordId, route, role) {
        if (!detailsExpanded) return@LaunchedEffect
        if (route == "units" && unitMembers.value == null && !(role == "GUARD" && item.get("status")?.asString == "INACTIVE")) loadUnitMembers()
        if (route == "parcels" && role == "RESIDENT" && item.get("is_owner")?.asBoolean == true &&
            parcelShareRows.value == null
        ) loadParcelShares()
    }

    val detailRows = when (route) {
        "units" -> listOfNotNull(
            detailField(item, "Block", "block"),
            detailField(item, "Floor label", "floor_label"),
            detailField(item, "Unit number", "unit_number"),
            detailField(item, "Status", "status"),
            detailField(item, "Member count", "member_count"),
        )
        "accounts" -> listOfNotNull(
            detailField(item, "Email", "email"),
            detailField(item, "Phone", "phone"),
            detailField(item, "Role", "role"),
            detailField(item, "Status", "status"),
            detailField(item, "Linked Unit", "unit"),
            detailField(item, "Created at", "created_at"),
        )
        "visitors" -> listOfNotNull(
            detailField(item, "Visitor name", "visitor_name"),
            detailField(item, "Phone", "visitor_phone"),
            detailField(item, "Vehicle plate", "vehicle_plate"),
            detailField(item, "Unit", "unit_code"),
            detailField(item, "Purpose", "purpose"),
            detailField(item, "Entry method", "entry_method"),
            detailField(item, "Checked in at", "checked_in_at"),
            detailField(item, "Checked out at", "checked_out_at"),
        )
        "parcels" -> if (role == "RESIDENT") {
            listOfNotNull(
                detailField(item, "Unit", "unit_code"),
                detailField(item, "Recipient", "recipient_name"),
                detailField(item, "Courier company", "courier_company"),
                detailField(item, "Tracking number", "tracking_number"),
                detailField(item, "Description", "description"),
                detailField(item, "Status", "status"),
                detailField(item, "Received at", "received_at"),
                detailField(item, "Collected at", "collected_at"),
                detailField(item, "Access type", "access_type"),
            )
        } else {
            listOfNotNull(
                detailField(item, "Unit", "unit_code"),
                detailField(item, "Recipient", "recipient_name"),
                detailField(item, "Courier company", "courier_company"),
                detailField(item, "Tracking number", "tracking_number"),
                detailField(item, "Description", "description"),
                detailField(item, "Status", "status"),
                detailField(item, "Notification status", "notification_status"),
                detailField(item, "Notification created at", "notification_created_at"),
                detailField(item, "Received at", "received_at"),
                detailField(item, "Collected at", "collected_at"),
                detailField(item, "Access type", "access_type"),
            )
        }
        else -> emptyList()
    }

    Card(
        modifier = if (route == "notifications") Modifier.clickable(onClick = onClick) else Modifier,
        colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface),
        shape = RoundedCornerShape(18.dp),
        border = BorderStroke(1.dp, CvpmsTokens.Border),
        elevation = CardDefaults.cardElevation(0.dp),
    ) {
        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(11.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(11.dp)) {
                Surface(color = CvpmsTokens.SoftBlue, shape = RoundedCornerShape(13.dp), modifier = Modifier.size(42.dp)) {
                    Box(contentAlignment = Alignment.Center) {
                        Text(initials, color = CvpmsTokens.Blue, fontWeight = FontWeight.Bold, style = MaterialTheme.typography.labelLarge)
                    }
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(title, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, color = CvpmsTokens.PrimaryText)
                    recordContext(route, role).takeIf { it.isNotBlank() }?.let {
                        Text(tx(it), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText, maxLines = 1)
                    }
                }
                PremiumStatusBadge(displayOrDash(status))
            }

            val display = keys.filter { it != "status" }
            if (display.isNotEmpty()) {
                HorizontalDivider(color = CvpmsTokens.Border.copy(alpha = 0.75f))
                display.forEach { key ->
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                        val fieldLabel = if (route == "notifications" && key == "created_at") {
                            tx("Notification time", "通知时间")
                        } else {
                            tx(key.replace('_', ' ').replaceFirstChar { it.uppercase() })
                        }
                        Text(fieldLabel, Modifier.weight(0.42f), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                        val rawValue = item.get(key)?.takeUnless { it.isJsonNull }?.let { element ->
                            runCatching { if (element.isJsonPrimitive) element.asString else element.toString() }.getOrNull()
                        }
                        val displayValue = if (key.endsWith("_at")) formatRecordDateTime(rawValue) else displayOrDash(rawValue)
                        Text(
                            localizeDetailValue(displayValue),
                            Modifier.weight(0.58f),
                            style = MaterialTheme.typography.bodySmall,
                            color = CvpmsTokens.PrimaryText,
                            fontWeight = FontWeight.Medium,
                            maxLines = if (route == "notifications" && key == "message") 3 else 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }

                    // Preserve the original masked Unit Access Key row and its Admin-only reveal action.
                    if (route == "units" && role == "ADMIN" && key == "member_count" &&
                        accessKeyStatus?.asBoolean == true && unitId.isNotBlank()
                    ) {
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Text(tx("Unit Access Key", "住宅访问密钥"), Modifier.weight(0.42f), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                            Row(Modifier.weight(0.58f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(
                                    if (unitKeyVisible.value) revealedUnitKey.value else "********",
                                    Modifier.weight(1f),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = CvpmsTokens.PrimaryText,
                                    fontWeight = FontWeight.Medium,
                                )
                                TextButton(
                                    enabled = !unitKeyLoading.value,
                                    onClick = {
                                        if (unitKeyVisible.value) {
                                            unitKeyVisible.value = false
                                        } else if (revealedUnitKey.value.isNotBlank()) {
                                            unitKeyVisible.value = true
                                        } else {
                                            unitKeyLoading.value = true
                                            onRevealUnitKey(unitId) { keyValue ->
                                                revealedUnitKey.value = keyValue
                                                unitKeyLoading.value = false
                                                unitKeyVisible.value = keyValue.isNotBlank()
                                            }
                                        }
                                    },
                                    contentPadding = PaddingValues(horizontal = 7.dp, vertical = 0.dp),
                                ) {
                                    Text(
                                        when {
                                            unitKeyLoading.value -> tx("Loading…", "读取中…")
                                            unitKeyVisible.value -> tx("Hide", "隐藏")
                                            else -> tx("Show", "显示")
                                        },
                                        fontWeight = FontWeight.SemiBold,
                                    )
                                }
                            }
                        }
                    }
                }
            }

            if (route == "parcels" && role == "RESIDENT" && item.get("is_shared_with_me")?.asBoolean == true) {
                Text(
                    tx(
                        "Shared by household · Use your own OTP.",
                        "家庭成员共享 · 使用自己的 OTP。",
                    ),
                    style = MaterialTheme.typography.labelSmall,
                    color = CvpmsTokens.Teal,
                )
            }
            if (route == "parcels" && role == "RESIDENT" && item.get("is_owner")?.asBoolean == true &&
                !item.get("share_id")?.asString.isNullOrBlank()
            ) {
                Text(
                    tx("This parcel has an active household share.", "此包裹目前已共享给家庭成员。"),
                    style = MaterialTheme.typography.labelSmall,
                    color = CvpmsTokens.Teal,
                )
            }

            if (route in setOf("units", "accounts", "visitors", "parcels")) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Start) {
                    TextButton(
                        onClick = onToggleDetails,
                        modifier = Modifier.heightIn(min = 34.dp),
                        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 1.dp),
                    ) {
                        Text(tx(if (detailsExpanded) "Hide details" else "Details"), fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.labelLarge)
                    }
                }
                if (detailsExpanded) {
                    Surface(
                        color = CvpmsTokens.SoftBlue.copy(alpha = 0.42f),
                        shape = RoundedCornerShape(12.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(
                                tx(when (route) {
                                    "units" -> "Unit details"
                                    "accounts" -> "Account details"
                                    "visitors" -> "Visitor details"
                                    else -> "Parcel details"
                                }),
                                style = MaterialTheme.typography.labelLarge,
                                fontWeight = FontWeight.Bold,
                                color = CvpmsTokens.Navy,
                            )
                            detailRows.forEach { (label, value) -> DetailValueRow(label, value) }

                            if (route == "units") {
                                DetailSectionTitle("Household members")
                                when {
                                    role == "GUARD" && item.get("status")?.asString == "INACTIVE" ->
                                        Text(tx("Resident list is unavailable for inactive Units."), style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.SecondaryText)
                                    unitMembersLoading.value -> Text(tx("Loading…", "读取中…"), style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.SecondaryText)
                                    unitMembersError.value.isNotBlank() -> {
                                        Text(unitMembersError.value, style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.Error)
                                        TextButton(onClick = { loadUnitMembers() }, contentPadding = PaddingValues(horizontal = 6.dp, vertical = 0.dp)) {
                                            Text(tx("Retry"), fontWeight = FontWeight.SemiBold)
                                        }
                                    }
                                    (unitMembers.value == null || unitMembers.value!!.size() == 0) -> Text(tx("No active residents found."), style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.SecondaryText)
                                    else -> unitMembers.value!!.forEach { member ->
                                        if (member.isJsonObject) {
                                            val memberName = displayOrDash(
                                                jsonDisplayText(member.asJsonObject, "display_name")
                                                    ?: jsonDisplayText(member.asJsonObject, "full_name")
                                            )
                                            val current = member.asJsonObject.get("is_current_user")?.asBoolean == true
                                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                                                Text(memberName, style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.PrimaryText, fontWeight = FontWeight.Medium)
                                                if (current) Text(tx("You"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.Teal)
                                            }
                                        }
                                    }
                                }
                                if (role == "ADMIN") {
                                    val keyLabel = when {
                                        item.get("key_status_unavailable")?.asBoolean == true -> "Key status unavailable"
                                        accessKeyStatus?.asBoolean == true -> "Available"
                                        accessKeyStatus != null -> "Not generated"
                                        else -> "-"
                                    }
                                    DetailValueRow("Unit Access Key status", keyLabel)
                                }
                            }

                            if (route == "parcels" && role == "RESIDENT" && item.get("is_owner")?.asBoolean == true) {
                                DetailSectionTitle("Share history")
                                when {
                                    parcelSharesLoading.value -> Text(tx("Loading…", "读取中…"), style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.SecondaryText)
                                    parcelSharesError.value.isNotBlank() -> {
                                        Text(parcelSharesError.value, style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.Error)
                                        TextButton(onClick = { loadParcelShares() }, contentPadding = PaddingValues(horizontal = 6.dp, vertical = 0.dp)) {
                                            Text(tx("Retry"), fontWeight = FontWeight.SemiBold)
                                        }
                                    }
                                    (parcelShareRows.value == null || parcelShareRows.value!!.size() == 0) -> Text(tx("No parcel shares found."), style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.SecondaryText)
                                    else -> parcelShareRows.value!!.forEach { share ->
                                        if (share.isJsonObject) {
                                            val row = share.asJsonObject
                                            val name = displayOrDash(jsonDisplayText(row, "display_name"))
                                            val shareStatus = displayOrDash(jsonDisplayText(row, "status"))
                                            val createdAt = displayOrDash(jsonDisplayText(row, "created_at"))
                                            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                                Text(displayOrDash(name), style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.PrimaryText, fontWeight = FontWeight.Medium)
                                                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                                                    Text(tx("Status"), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
                                                    Text(localizeDetailValue(shareStatus), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.PrimaryText)
                                                }
                                                DetailValueRow("Shared at", createdAt)
                                            }
                                        }
                                    }
                                }
                            }

                            if (route == "parcels" && item.get("access_type")?.asString == "DELEGATE") {
                                Text(
                                    tx("You are an authorized delegate for this parcel.", "你是此包裹的获授权代领人。"),
                                    style = MaterialTheme.typography.labelSmall,
                                    color = CvpmsTokens.Teal,
                                )
                            }
                        }
                    }
                }
            }

            val state = item.get("status")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
            val actions = mutableListOf<Pair<String, String>>()
            if (route == "accounts" && role == "ADMIN" && state == "ACTIVE") actions += "Deactivate" to "deactivate"
            if (route == "accounts" && role == "ADMIN" && state == "SUSPENDED") actions += "Reactivate" to "activate"
            if (route == "residents" && role == "ADMIN" && state == "ACTIVE") actions += "Block Resident" to "block_resident"
            if (route == "residents" && role == "ADMIN" && state == "SUSPENDED") actions += "Unblock Resident" to "unblock_resident"
            if (route == "residents" && role == "ADMIN" && state in setOf("ACTIVE", "SUSPENDED") &&
                !item.get("residential_units_id")?.asString.isNullOrBlank() && (item.get("active_unit_count")?.asInt ?: 0) == 1
            ) actions += "Remove from Unit" to "remove_resident_from_unit"
            if (route == "units" && role == "ADMIN" && state == "ACTIVE") actions += "Deactivate unit" to "unit_deactivate"
            if (route == "units" && role == "ADMIN" && item.get("has_active_access_key")?.takeUnless { it.isJsonNull }?.asBoolean == true) actions += "Rotate Unit Access Key" to "rotate_unit_key"
            if (route == "units" && role == "ADMIN" && item.get("has_active_access_key")?.takeUnless { it.isJsonNull }?.asBoolean == true) actions += "Revoke Unit Access Key" to "revoke_unit_key"
            if (route == "units" && role == "ADMIN" && item.get("has_active_access_key")?.takeUnless { it.isJsonNull }?.asBoolean == false) actions += "Generate Unit Access Key" to "rotate_unit_key"
            if (route == "units" && role == "ADMIN" && state == "INACTIVE") actions += "Activate unit" to "unit_activate"
            if (route == "visitors" && role == "GUARD" && state == "CHECKED_IN") actions += "Check out" to "checkout"
            if (route == "preapprovals" && role == "RESIDENT" && state == "ACTIVE" &&
                item.get("is_owner")?.asBoolean == true && item.get("qr_available")?.asBoolean == true
            ) actions += "Show QR" to "show_visitor_qr"
            if (route == "preapprovals" && role == "RESIDENT" && state == "ACTIVE" &&
                item.get("is_owner")?.asBoolean == true && item.get("can_regenerate_qr")?.asBoolean == true
            ) actions += "Get QR again" to "regenerate_visitor_qr"
            if (route == "preapprovals" && role == "RESIDENT" && state == "ACTIVE" &&
                item.get("is_owner")?.asBoolean == true
            ) actions += "Cancel pass" to "cancel_pass"
            if (route == "collections" && role == "GUARD" && state == "AWAITING_COLLECTION") actions += "Start verification" to "verify_collection"
            if (route == "parcels" && role == "RESIDENT" && state == "AWAITING_COLLECTION") actions += "Generate my collection OTP" to "generate_parcel_otp"
            if (route == "parcels" && role in setOf("ADMIN", "GUARD") &&
                item.get("recipient_profiles_id")?.asString.isNullOrBlank() && state == "AWAITING_COLLECTION"
            ) actions += "Assign parcel Owner" to "assign_parcel_owner"
            if (route == "parcels" && role == "RESIDENT" && item.get("is_owner")?.asBoolean == true && state == "AWAITING_COLLECTION") {
                actions += "Share with household member" to "share_parcel"
                if ((item.get("active_share_count")?.asInt ?: 0) > 0) actions += "Manage shared access" to "manage_parcel_shares"
            }
            if (actions.isNotEmpty()) {
                HorizontalDivider(color = CvpmsTokens.Border.copy(alpha = 0.75f))
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    actions.forEach { (label, action) ->
                        if (route == "collections" && role == "GUARD" && action == "verify_collection") {
                            Button(
                                onClick = { onAction(action) },
                                modifier = Modifier.fillMaxWidth(),
                                shape = RoundedCornerShape(11.dp),
                                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
                            ) {
                                Text(tx(label), fontWeight = FontWeight.SemiBold)
                            }
                        } else {
                            TextButton(
                                onClick = { onAction(action) },
                                colors = ButtonDefaults.textButtonColors(
                                    contentColor = if (action in setOf("reject", "deactivate", "block_resident", "unit_deactivate", "revoke_unit_key", "cancel_pass", "revoke_parcel_share", "remove_resident_from_unit")) CvpmsTokens.Error else CvpmsTokens.Blue,
                                ),
                                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 2.dp),
                            ) {
                                Text(
                                    when (label) {
                                        "Block Resident" -> tx("Block Resident", "封锁住户")
                                        "Unblock Resident" -> tx("Unblock Resident", "解除封锁")
                                        else -> tx(label)
                                    },
                                    fontWeight = FontWeight.SemiBold,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun formatRecordDateTime(value: String?): String {
    val raw = value?.trim().orEmpty()
    if (raw.isBlank()) return "-"
    val formatter = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm")
    return runCatching {
        OffsetDateTime.parse(raw).atZoneSameInstant(ZoneId.systemDefault()).format(formatter)
    }.recoverCatching {
        LocalDateTime.parse(raw.replace(' ', 'T')).format(formatter)
    }.getOrElse {
        raw.replace('T', ' ').take(16).ifBlank { "-" }
    }
}

private fun detailField(item: JsonObject, label: String, key: String): Pair<String, String> {
    val element = item.get(key)?.takeUnless { it.isJsonNull }
    val value = element?.let { runCatching { if (it.isJsonPrimitive) it.asString else it.toString() }.getOrNull() }
    return label to if (key.endsWith("_at")) formatRecordDateTime(value) else displayOrDash(value)
}

@Composable
private fun DetailValueRow(label: String, value: String) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Text(tx(label), Modifier.weight(0.42f), style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText)
        Text(localizeDetailValue(displayOrDash(value)), Modifier.weight(0.58f), style = MaterialTheme.typography.bodySmall, color = CvpmsTokens.PrimaryText, fontWeight = FontWeight.Medium)
    }
}

@Composable
private fun DetailSectionTitle(label: String) {
    Text(tx(label), style = MaterialTheme.typography.labelMedium, color = CvpmsTokens.Navy, fontWeight = FontWeight.Bold)
}

@Composable
private fun localizeDetailValue(value: String): String = if (value.isBlank()) "-" else when (value.uppercase()) {
    "ADMIN" -> tx("ADMIN")
    "GUARD" -> tx("GUARD")
    "RESIDENT" -> tx("RESIDENT")
    "ACTIVE" -> tx("Active")
    "INACTIVE" -> tx("Inactive")
    "SUSPENDED" -> tx(accountStatusDisplayLabel(value))
    "PENDING" -> tx("Pending")
    "PENDING_APPROVAL" -> tx("Pending Approval")
    "AWAITING_COLLECTION" -> tx("Awaiting Collection")
    "COLLECTED" -> tx("Collected")
    "CHECKED_IN" -> tx("Checked In")
    "CHECKED_OUT" -> tx("Checked Out")
    "NOTIFIED" -> tx("Notified")
    "RETURNED" -> tx("Returned")
    "EXPIRED" -> tx("Expired")
    "CANCELLED" -> tx("Cancelled")
    "APPROVED" -> tx("Approved")
    "REJECTED" -> tx("Rejected")
    "REVOKED" -> tx("Revoked")
    "USED" -> tx("Used")
    "READ" -> tx("Read")
    "UNREAD" -> tx("Unread")
    "IN_APP" -> tx("In-app notification created")
    "NOT_SENT" -> tx("Not sent")
    "OWNER" -> tx("Owner")
    "DELEGATE" -> tx("Delegate")
    "UNASSIGNED" -> tx("Unassigned")
    "STAFF" -> tx("Staff")
    "WALK_IN" -> tx("Walk-in")
    "QR" -> tx("QR")
    "MEMBER" -> tx("Member")
    else -> value
}


private fun recordContext(route:String,role:String)=when(route) {
    "accounts"->"Account access and roles";"residents"->"Resident membership";"units"->"Residential unit record"
    "household"->"Shared household access";"visitors"->if(role=="GUARD")"Gate visitor record" else "Visitor history for your unit"
    "preapprovals"->"One-time visitor pass";"parcels"->if (role == "RESIDENT") "" else "Parcel receiving record"
    "collections"->if (role == "GUARD") "Waiting for Resident pickup" else "Completed parcel collection"
    "notifications"->"";else->"Community record"
}
