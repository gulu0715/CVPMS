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

@Composable
internal fun ParcelReceiveDialog(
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
        onDismissRequest = { if (!busy) onDismiss() },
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
        dismissButton = { TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel")) } },
    )
}

@Composable
internal fun VisitorPassFormDialog(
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
        onDismissRequest = { if (!busy) onDismiss() },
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
        dismissButton = { TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel", "取消")) } },
    )
}
private fun LocalDateTime.withDate(date: LocalDate): LocalDateTime =
    LocalDateTime.of(date, toLocalTime())

private fun LocalDateTime.withTime(time: LocalTime): LocalDateTime =
    LocalDateTime.of(toLocalDate(), time)

@Composable
internal fun CvpmsFormDialog(title: String, fields: List<FieldSpec>, busy: Boolean, errorMessage: String, onDismiss: () -> Unit, onSubmit: (JsonObject) -> Unit) {
    val values = remember(fields) { fields.associate { it.key to mutableStateOf(it.initial) } }
    val requiredFields = fields.filter { !it.label.contains("optional", true) }
    val canSubmit = requiredFields.all { values[it.key]?.value?.isNotBlank() == true }
    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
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
        dismissButton = { TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel"), color = CvpmsTokens.SecondaryText) } }
    )
}

@Composable
internal fun ConfirmInputDialog(title: String, description: String, label: String, onDismiss: () -> Unit, onConfirm: (String) -> Unit) {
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
internal fun ConfirmActionDialog(
    title: String,
    description: String,
    onDismiss: () -> Unit,
    busy: Boolean = false,
    message: String = "",
    onConfirm: () -> Unit,
) {
    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = { Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(description, style = MaterialTheme.typography.bodySmall)
                if (message.isNotBlank()) {
                    Text(message, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
                }
                if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        },
        confirmButton = {
            Button(
                enabled = !busy,
                onClick = onConfirm,
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            ) {
                Text(if (busy) tx("Processing...", "处理中...") else tx("Confirm", "确认"))
            }
        },
        dismissButton = {
            TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel", "取消")) }
        },
    )
}
@Composable
internal fun VerifyCollectionDialog(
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
        onDismissRequest = { if (!busy) onDismiss() },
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
        dismissButton = { TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel")) } }
    )
}

@Composable
internal fun ChangePasswordDialog(busy: Boolean, errorMessage: String = "", onDismiss: () -> Unit, onConfirm: (String, String) -> Unit) {
    var old by remember { mutableStateOf("") }
    var new by remember { mutableStateOf("") }
    val newPasswordStrong = ResidentRegistrationValidator.isPasswordStrong(new)
    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
        shape = RoundedCornerShape(24.dp),
        containerColor = CvpmsTokens.Surface,
        titleContentColor = CvpmsTokens.Navy,
        textContentColor = CvpmsTokens.SecondaryText,
        title = { Text(tx("Change password","更改密码"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (errorMessage.isNotBlank()) Text(errorMessage, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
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
        dismissButton = { TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel","取消")) } }
    )
}

@Composable
internal fun OneTimeSecretDialog(title: String, description: String, value: String, onDismiss: () -> Unit) {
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
internal fun QrPassDialog(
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

internal fun formatVisitorDateTime(value: String): String =
    if (value.isBlank()) "-" else runCatching {
        OffsetDateTime.parse(value).format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm"))
    }.getOrDefault(value).ifBlank { "-" }

internal fun saveVisitorQrImage(context: Context, bitmap: Bitmap, visitorName: String) {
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

internal fun shareVisitorQrImage(context: Context, bitmap: Bitmap, visitorName: String) {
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
internal fun MessageStrip(message: String) {
    Surface(color = MaterialTheme.colorScheme.secondaryContainer, shape = RoundedCornerShape(10.dp)) {
        Text(message, modifier = Modifier.fillMaxWidth().padding(12.dp), style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
internal fun EmptyState(title: String, detail: String, onRetry: () -> Unit) {
    Column(Modifier.fillMaxWidth().padding(vertical = 34.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Icons.Outlined.Inbox, contentDescription = null, modifier = Modifier.size(36.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        TextButton(onClick = onRetry) { Text(tx("Refresh","刷新")) }
    }
}

@Composable
internal fun routeTitle(route: String, role: String) = tx(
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
internal fun routeSubtitle(route: String, role: String) = tx(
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
internal fun emptyDescription(route: String, role: String) = tx(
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
internal fun readable(key: String): String = tx(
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
private fun makeQrBitmap(payload: String): Bitmap? = try {
    val matrix = QRCodeWriter().encode(payload, BarcodeFormat.QR_CODE, 640, 640)
    val bitmap = Bitmap.createBitmap(640, 640, Bitmap.Config.ARGB_8888)
    for (x in 0 until 640) for (y in 0 until 640) bitmap.setPixel(x, y, if (matrix[x, y]) android.graphics.Color.BLACK else android.graphics.Color.WHITE)
    bitmap
} catch (_: Exception) { null }


@Composable
internal fun WalkInVisitorDialog(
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
        onDismissRequest = { if (!busy) onDismiss() },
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
            TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel", "取消")) }
        },
    )
}


@Composable
internal fun PendingCollectionPickerDialog(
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
internal fun AssignParcelOwnerDialog(
    residents: JsonArray,
    busy: Boolean,
    errorMessage: String = "",
    onDismiss: () -> Unit,
    onConfirm: (String) -> Unit,
) {
    var selectedId by remember(residents) { mutableStateOf("") }
    var selectedName by remember(residents) { mutableStateOf("") }
    var expanded by remember { mutableStateOf(false) }

    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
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
                if (errorMessage.isNotBlank()) Text(errorMessage, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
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
            TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Cancel")) }
        },
    )
}


@Composable
internal fun ManageParcelSharesDialog(
    shares: JsonArray,
    busy: Boolean = false,
    errorMessage: String = "",
    onDismiss: () -> Unit,
    onRevoke: (String) -> Unit,
) {
    AlertDialog(
        onDismissRequest = { if (!busy) onDismiss() },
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
                if (errorMessage.isNotBlank()) Text(errorMessage, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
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
                                    TextButton(enabled = !busy, onClick = { onRevoke(shareId) }) {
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
            TextButton(enabled = !busy, onClick = onDismiss) { Text(tx("Done")) }
        },
        dismissButton = {},
    )
}


@SuppressLint("MissingPermission")
internal fun showVisitorPassPhoneNotification(context: Context, visitorName: String, preapprovalId: String) {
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
