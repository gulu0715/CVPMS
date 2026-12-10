package com.example.cvpms

import android.Manifest
import android.content.Context
import android.content.ContextWrapper
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.FlashOff
import androidx.compose.material.icons.outlined.FlashOn
import androidx.compose.material.icons.outlined.Image
import androidx.compose.material.icons.outlined.QrCodeScanner
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.core.network.jsonObject
import com.example.cvpms.ui.theme.CvpmsTokens
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.ResultPoint
import com.journeyapps.barcodescanner.BarcodeCallback
import com.journeyapps.barcodescanner.BarcodeResult
import com.journeyapps.barcodescanner.BarcodeView
import com.journeyapps.barcodescanner.DefaultDecoderFactory
import com.journeyapps.barcodescanner.Size as BarcodeFrameSize
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import kotlin.math.max
import kotlin.math.roundToInt

@Composable
fun PremiumQrValidationScreen(
    api: CvpmsApiClient,
    message: String,
    messageIsError: Boolean,
    onMessage: (String) -> Unit,
    onError: (String) -> Unit,
    onSuccess: (String) -> Unit,
    onRefresh: () -> Unit,
) {
    var token by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var showScanner by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val language = LocalCvpmsLanguage.current

    val cameraDeniedMessage = tx(
        "Camera permission denied. Enter the code manually or enable Camera in Settings.",
        "相机权限被拒绝。请手动输入代码，或到设置启用相机权限。",
    )

    val cameraPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        if (granted) {
            showScanner = true
        } else {
            onError(cameraDeniedMessage)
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
                        "Scan the QR code displayed by the visitor.",
                        "扫描访客出示的一次性二维码。",
                    ),
                    style = MaterialTheme.typography.bodySmall,
                    color = CvpmsTokens.SecondaryText,
                )
            }
        }

        if (message.isNotBlank()) PremiumMessageStrip(message, isError = messageIsError)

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
            modifier = Modifier.fillMaxWidth().height(52.dp),
            shape = RoundedCornerShape(12.dp),
            enabled = !busy,
            onClick = {
                val cameraGranted = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.CAMERA,
                ) == PackageManager.PERMISSION_GRANTED

                if (cameraGranted) {
                    showScanner = true
                } else {
                    cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
                }
            },
        ) {
            Icon(Icons.Outlined.QrCodeScanner, contentDescription = null)
            Spacer(Modifier.width(8.dp))
            Text(tx("Scan QR with camera", "使用相机扫描 QR"))
        }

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
                        val serverMessage = response.get("message")?.asString.orEmpty()
                        if (response.get("success")?.asBoolean == true) {
                            onSuccess(
                                localizeQrValidationMessage(
                                    serverMessage.ifBlank { "QR pass accepted." },
                                    language,
                                ),
                            )
                            token = ""
                            onRefresh()
                        } else {
                            onError(
                                localizeQrValidationMessage(
                                    serverMessage.ifBlank { "Visitor pass validation was not successful. Check the QR code and try again." },
                                    language,
                                ),
                            )
                        }
                    } catch (error: Exception) {
                        val detail = if (error is IOException) {
                            "Cannot reach Supabase. Check your internet connection."
                        } else {
                            error.message?.takeIf { it.isNotBlank() }
                                ?: "Unable to validate this pass. Check the connection and try again."
                        }
                        onError(localizeQrValidationMessage(detail, language))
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

    if (showScanner) {
        VisitorQrScannerDialog(
            onDismiss = { showScanner = false },
            onCodeScanned = { scanned ->
                token = scanned
                showScanner = false
                onMessage(
                    if (language == "zh") {
                        "已读取二维码。请检查代码，然后点击“验证并登记入场”。"
                    } else {
                        "QR code captured. Review it, then tap Validate and check in."
                    },
                )
            },
        )
    }
}

@Composable
private fun VisitorQrScannerDialog(
    onDismiss: () -> Unit,
    onCodeScanned: (String) -> Unit,
) {
    val context = LocalContext.current
    val language = LocalCvpmsLanguage.current
    val lifecycleOwner = remember(context) { context.findLifecycleOwner() }
    val scope = rememberCoroutineScope()
    val latestOnCodeScanned by rememberUpdatedState(onCodeScanned)
    var torchEnabled by remember { mutableStateOf(false) }
    var galleryBusy by remember { mutableStateOf(false) }
    var galleryError by remember { mutableStateOf("") }

    val scannerView = remember(context) {
        BarcodeView(context).apply {
            setUseTextureView(true)
            setDecoderFactory(DefaultDecoderFactory(listOf(BarcodeFormat.QR_CODE)))
            val framePx = (264.dp.value * context.resources.displayMetrics.density).roundToInt()
            setFramingRectSize(BarcodeFrameSize(framePx, framePx))
            decodeSingle(object : BarcodeCallback {
                override fun barcodeResult(result: BarcodeResult) {
                    result.text?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        latestOnCodeScanned(it)
                    }
                }

                override fun possibleResultPoints(resultPoints: MutableList<ResultPoint>) = Unit
            })
        }
    }

    DisposableEffect(lifecycleOwner, scannerView) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> scannerView.resume()
                Lifecycle.Event.ON_PAUSE -> scannerView.pause()
                else -> Unit
            }
        }
        lifecycleOwner?.lifecycle?.addObserver(observer)
        if (lifecycleOwner?.lifecycle?.currentState?.isAtLeast(Lifecycle.State.RESUMED) == true) {
            scannerView.resume()
        }
        onDispose {
            lifecycleOwner?.lifecycle?.removeObserver(observer)
            scannerView.pause()
        }
    }

    val galleryLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.GetContent(),
    ) { uri ->
        if (uri != null) {
            scope.launch {
                galleryBusy = true
                galleryError = ""
                val decoded = withContext(Dispatchers.IO) {
                    runCatching { decodeQrImage(context, uri) }.getOrNull()
                }
                galleryBusy = false
                if (!decoded.isNullOrBlank()) {
                    latestOnCodeScanned(decoded)
                } else {
                    galleryError = if (language == "zh") {
                        "这张图片中没有可读取的二维码，请选择另一张图片。"
                    } else {
                        "No readable QR code found in this image. Try another image."
                    }
                }
            }
        }
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Box(
            Modifier.fillMaxSize().background(Color.Black),
        ) {
            AndroidView(
                factory = { scannerView },
                modifier = Modifier.fillMaxSize(),
            )

            Box(
                Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.18f)),
            )

            Row(
                Modifier.fillMaxWidth()
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(start = 18.dp, end = 18.dp, top = 10.dp, bottom = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Surface(
                    color = Color.Black.copy(alpha = 0.42f),
                    shape = CircleShape,
                ) {
                    IconButton(onClick = onDismiss) {
                        Icon(
                            Icons.Outlined.Close,
                            contentDescription = tx("Close scanner", "关闭扫描器"),
                            tint = Color.White,
                        )
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        tx("SCAN", "扫描"),
                        color = Color.White,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = 1.2.sp,
                    )
                    Text(
                        tx("CVPMS VISITOR PASS", "CVPMS 访客通行证"),
                        color = Color.White.copy(alpha = 0.72f),
                        style = MaterialTheme.typography.labelSmall,
                        letterSpacing = 0.8.sp,
                    )
                }
            }

            Text(
                tx("Scan the visitor's QR code", "将访客二维码对准扫描框"),
                modifier = Modifier.align(Alignment.Center).offset(y = (-158).dp),
                color = Color.White,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
            )

            Canvas(
                Modifier.size(264.dp).align(Alignment.Center),
            ) {
                val corner = size.minDimension * 0.22f
                val stroke = 5.dp.toPx()
                val color = Color(0xFF29B6F6)
                drawLine(color, androidx.compose.ui.geometry.Offset(0f, 0f), androidx.compose.ui.geometry.Offset(corner, 0f), stroke, cap = StrokeCap.Round)
                drawLine(color, androidx.compose.ui.geometry.Offset(0f, 0f), androidx.compose.ui.geometry.Offset(0f, corner), stroke, cap = StrokeCap.Round)
                drawLine(color, androidx.compose.ui.geometry.Offset(size.width - corner, 0f), androidx.compose.ui.geometry.Offset(size.width, 0f), stroke, cap = StrokeCap.Round)
                drawLine(color, androidx.compose.ui.geometry.Offset(size.width, 0f), androidx.compose.ui.geometry.Offset(size.width, corner), stroke, cap = StrokeCap.Round)
                drawLine(color, androidx.compose.ui.geometry.Offset(0f, size.height - corner), androidx.compose.ui.geometry.Offset(0f, size.height), stroke, cap = StrokeCap.Round)
                drawLine(color, androidx.compose.ui.geometry.Offset(0f, size.height), androidx.compose.ui.geometry.Offset(corner, size.height), stroke, cap = StrokeCap.Round)
                drawLine(color, androidx.compose.ui.geometry.Offset(size.width - corner, size.height), androidx.compose.ui.geometry.Offset(size.width, size.height), stroke, cap = StrokeCap.Round)
                drawLine(color, androidx.compose.ui.geometry.Offset(size.width, size.height - corner), androidx.compose.ui.geometry.Offset(size.width, size.height), stroke, cap = StrokeCap.Round)
            }

            Column(
                Modifier.align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .navigationBarsPadding()
                    .padding(start = 24.dp, end = 24.dp, bottom = 24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Button(
                        onClick = { galleryLauncher.launch("image/*") },
                        enabled = !galleryBusy,
                        shape = RoundedCornerShape(28.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Blue),
                        contentPadding = PaddingValues(horizontal = 20.dp, vertical = 12.dp),
                    ) {
                        if (galleryBusy) {
                            CircularProgressIndicator(
                                Modifier.size(18.dp),
                                color = Color.White,
                                strokeWidth = 2.dp,
                            )
                        } else {
                            Icon(Icons.Outlined.Image, contentDescription = null)
                        }
                        Spacer(Modifier.width(8.dp))
                        Text(
                            tx(
                                if (galleryBusy) "Reading image…" else "Scan from gallery",
                                if (galleryBusy) "正在读取图片…" else "从相册扫描",
                            ),
                        )
                    }

                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Surface(
                            color = Color.Black.copy(alpha = 0.46f),
                            shape = CircleShape,
                            border = androidx.compose.foundation.BorderStroke(
                                1.dp,
                                Color.White.copy(alpha = 0.35f),
                            ),
                        ) {
                            IconButton(
                                onClick = {
                                    torchEnabled = !torchEnabled
                                    scannerView.setTorch(torchEnabled)
                                },
                            ) {
                                Icon(
                                    if (torchEnabled) Icons.Outlined.FlashOff else Icons.Outlined.FlashOn,
                                    contentDescription = tx(
                                        if (torchEnabled) "Turn flashlight off" else "Turn flashlight on",
                                        if (torchEnabled) "关闭手电筒" else "开启手电筒",
                                    ),
                                    tint = Color.White,
                                )
                            }
                        }
                        Text(
                            tx("Flash", "闪光灯"),
                            style = MaterialTheme.typography.labelSmall,
                            color = Color.White.copy(alpha = 0.86f),
                        )
                    }
                }

                if (galleryError.isNotBlank()) {
                    Text(
                        galleryError,
                        color = Color(0xFFFFD5D5),
                        style = MaterialTheme.typography.bodySmall,
                    )
                }

                Surface(
                    color = Color.Black.copy(alpha = 0.55f),
                    shape = RoundedCornerShape(16.dp),
                    border = androidx.compose.foundation.BorderStroke(
                        1.dp,
                        Color.White.copy(alpha = 0.16f),
                    ),
                ) {
                    Row(
                        Modifier.fillMaxWidth().padding(horizontal = 15.dp, vertical = 12.dp),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(
                            Icons.Outlined.QrCodeScanner,
                            contentDescription = null,
                            tint = Color.White.copy(alpha = 0.9f),
                            modifier = Modifier.size(18.dp),
                        )
                        Spacer(Modifier.width(9.dp))
                        Text(
                            tx(
                                "Only CVPMS visitor passes are accepted",
                                "这里只接受 CVPMS 访客通行证",
                            ),
                            color = Color.White.copy(alpha = 0.92f),
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
            }
        }
    }
}

private fun Context.findLifecycleOwner(): LifecycleOwner? = when (this) {
    is LifecycleOwner -> this
    is ContextWrapper -> baseContext.findLifecycleOwner()
    else -> null
}

private fun decodeQrImage(context: Context, uri: Uri): String? {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    context.contentResolver.openInputStream(uri)?.use {
        BitmapFactory.decodeStream(it, null, bounds)
    }
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

    var sampleSize = 1
    while (max(bounds.outWidth / sampleSize, bounds.outHeight / sampleSize) > 1800) {
        sampleSize *= 2
    }
    val options = BitmapFactory.Options().apply { inSampleSize = sampleSize }
    val bitmap: Bitmap = context.contentResolver.openInputStream(uri)?.use {
        BitmapFactory.decodeStream(it, null, options)
    } ?: return null

    return try {
        val pixels = IntArray(bitmap.width * bitmap.height)
        bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
        val source = RGBLuminanceSource(bitmap.width, bitmap.height, pixels)
        val reader = MultiFormatReader().apply {
            setHints(mapOf(DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE)))
        }
        reader.decodeWithState(BinaryBitmap(HybridBinarizer(source))).text
    } catch (_: Exception) {
        null
    } finally {
        bitmap.recycle()
    }
}
