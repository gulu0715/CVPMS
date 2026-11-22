package com.example.cvpms

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.QrCodeScanner
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.core.network.jsonObject
import com.example.cvpms.ui.theme.CvpmsTokens
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import kotlinx.coroutines.launch
import java.io.IOException

@Composable
fun PremiumQrValidationScreen(
    api: CvpmsApiClient,
    message: String,
    onMessage: (String) -> Unit,
    onRefresh: () -> Unit,
) {
    var token by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val language = LocalCvpmsLanguage.current
    val scanPrompt = tx("Scan CVPMS visitor pass", "扫描 CVPMS 访客通行证")
    val scanCancelledMessage = tx(
        "QR scan cancelled. You can enter the token manually.",
        "已取消二维码扫描。你仍可手动输入通行令牌。",
    )
    val cameraDeniedMessage = tx(
        "Camera permission was denied. You can still enter the one-time pass token manually; enable Camera permission in Android app settings to scan.",
        "相机权限被拒绝。你仍可手动输入一次性通行令牌；如需扫描，请到 Android 应用设置启用相机权限。",
    )

    val scannerLauncher = rememberLauncherForActivityResult(ScanContract()) { result ->
        if (result.contents != null) {
            token = result.contents
        } else {
            onMessage(scanCancelledMessage)
        }
    }

    fun launchScanner() {
        val options = ScanOptions().apply {
            setDesiredBarcodeFormats(ScanOptions.QR_CODE)
            setPrompt(scanPrompt)
            setBeepEnabled(false)
            setOrientationLocked(false)
        }
        scannerLauncher.launch(options)
    }

    val cameraPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        if (granted) {
            launchScanner()
        } else {
            onMessage(cameraDeniedMessage)
        }
    }

    Column(
        Modifier.fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 2.dp, vertical = 18.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                tx("GATE OPERATIONS", "门岗操作"),
                style = MaterialTheme.typography.labelSmall,
                color = CvpmsTokens.Teal,
                fontWeight = FontWeight.Bold,
                letterSpacing = 1.sp,
            )
            Text(
                tx("Validate visitor pass", "验证访客通行证"),
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
                color = CvpmsTokens.Navy,
            )
            Text(
                tx(
                    "Scan the resident's one-time QR pass. The server checks its approval status, expiry and usage before recording entry.",
                    "扫描住户的一次性 QR 通行证。服务器会检查批准状态、有效期和使用记录，然后才登记入场。",
                ),
                color = CvpmsTokens.SecondaryText,
                style = MaterialTheme.typography.bodySmall,
            )
        }

        Card(
            colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface),
            shape = RoundedCornerShape(18.dp),
            border = androidx.compose.foundation.BorderStroke(1.dp, CvpmsTokens.Border),
            elevation = CardDefaults.cardElevation(0.dp),
        ) {
            Column(
                Modifier.fillMaxWidth().padding(18.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(9.dp),
            ) {
                Surface(
                    color = CvpmsTokens.SoftBlue,
                    shape = RoundedCornerShape(18.dp),
                    modifier = Modifier.size(66.dp),
                ) {
                    Icon(
                        Icons.Outlined.QrCodeScanner,
                        contentDescription = tx("QR scanner", "二维码扫描器"),
                        tint = CvpmsTokens.Blue,
                        modifier = Modifier.padding(17.dp),
                    )
                }
                Text(
                    tx("Scan a one-time visitor pass", "扫描一次性访客通行证"),
                    fontWeight = FontWeight.Bold,
                    color = CvpmsTokens.Navy,
                )
                Text(
                    tx(
                        "Only a successful server validation can approve entry. Expired or previously used passes are rejected.",
                        "只有服务器验证成功才能批准入场。过期或已使用的通行证会被拒绝。",
                    ),
                    style = MaterialTheme.typography.bodySmall,
                    color = CvpmsTokens.SecondaryText,
                )
            }
        }

        if (message.isNotBlank()) PremiumMessageStrip(message)

        OutlinedTextField(
            value = token,
            onValueChange = { token = it },
            label = { Text(tx("QR token / manual code", "QR 令牌 / 手动输入代码")) },
            modifier = Modifier.fillMaxWidth(),
            minLines = 2,
            shape = RoundedCornerShape(13.dp),
            enabled = !busy,
        )

        OutlinedButton(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(12.dp),
            enabled = !busy,
            onClick = {
                val cameraGranted = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.CAMERA,
                ) == PackageManager.PERMISSION_GRANTED

                if (cameraGranted) {
                    launchScanner()
                } else {
                    cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
                }
            },
        ) {
            Icon(Icons.Outlined.QrCodeScanner, contentDescription = null)
            Spacer(Modifier.width(8.dp))
            Text(tx("Scan QR with camera", "使用相机扫描 QR"))
        }

        Text(
            tx(
                "Camera unavailable? Enter the one-time pass token above. Entry is never approved without a successful server response.",
                "无法使用相机？请在上方手动输入一次性通行令牌。只有服务器验证成功才会批准入场。",
            ),
            style = MaterialTheme.typography.labelSmall,
            color = CvpmsTokens.SecondaryText,
        )

        Button(
            enabled = token.isNotBlank() && !busy,
            modifier = Modifier.fillMaxWidth().height(52.dp),
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
            onClick = {
                scope.launch {
                    busy = true
                    try {
                        val response = api.post(
                            "visitor-passes/validate/",
                            jsonObject("token" to token.trim()),
                        )
                        val serverMessage = response.get("message")?.asString
                            ?: "Validation response received."
                        onMessage(localizeQrValidationMessage(serverMessage, language))
                        if (response.get("success")?.asBoolean == true) {
                            token = ""
                            onRefresh()
                        }
                    } catch (error: Exception) {
                        val detail = if (error is IOException) {
                            "Cannot reach Supabase. Check your internet connection."
                        } else {
                            error.message?.takeIf { it.isNotBlank() }
                                ?: "Unable to validate this pass. Check the connection and try again."
                        }
                        onMessage(localizeQrValidationMessage(detail, language))
                    } finally {
                        busy = false
                    }
                }
            },
        ) {
            if (busy) {
                CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
            } else {
                Text(tx("Validate and check in", "验证并登记入场"))
            }
        }
    }
}
