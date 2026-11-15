package com.example.cvpms

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.HomeWork
import androidx.compose.material.icons.outlined.RadioButtonUnchecked
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.cvpms.core.auth.SecureSessionStore
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.core.network.jsonObject
import com.example.cvpms.ui.theme.CvpmsTokens
import com.google.gson.JsonArray
import com.google.gson.JsonObject
import kotlinx.coroutines.launch
import retrofit2.HttpException

@Composable
fun PremiumAuthScreen(
    api: CvpmsApiClient,
    store: SecureSessionStore,
    onSignedIn: (JsonObject) -> Unit,
    externalMessage: String,
    onMessage: (String) -> Unit,
    language: String,
    onLanguageChange: (String) -> Unit,
) {
    var registerMode by remember { mutableStateOf(false) }
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    var phone by remember { mutableStateOf("") }
    var registrationKey by remember { mutableStateOf("") }
    var selectedUnitId by remember { mutableStateOf("") }
    var selectedUnitLabel by remember { mutableStateOf("") }
    var unitRows by remember { mutableStateOf(JsonArray()) }
    var unitMenuExpanded by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf(externalMessage) }
    var messageIsError by remember { mutableStateOf(true) }
    val scope = rememberCoroutineScope()

    val hasMinLength = password.length >= 8
    val hasLowercase = password.any { it.isLowerCase() }
    val hasUppercase = password.any { it.isUpperCase() }
    val hasNumber = password.any { it.isDigit() }
    val hasSymbol = password.any { !it.isLetterOrDigit() }
    val passwordChecks = listOf(hasMinLength, hasLowercase, hasUppercase, hasNumber, hasSymbol)
    val passwordScore = passwordChecks.count { it }
    val passwordStrong = passwordChecks.all { it }
    val passwordsMatch = confirmPassword.isNotEmpty() && password == confirmPassword

    LaunchedEffect(registerMode) {
        if (registerMode) {
            try {
                unitRows = api.registrationUnits()
                if (unitRows.size() == 0) {
                    message = authText(language, "No active residential units are available yet. Contact the administrator.",
                        "目前没有可选的住宅单位，请联系管理员。")
                    messageIsError = true
                }
            } catch (error: Exception) {
                message = authErrorMessage(error, language)
                messageIsError = true
            }
        }
    }

    val strengthLabel = when {
        password.isBlank() -> tx("Password strength","密码强度")
        passwordScore <= 2 -> tx("Weak","弱")
        passwordScore <= 4 -> tx("Getting stronger","中等")
        else -> tx("Strong","强")
    }

    Column(
        Modifier.fillMaxSize()
            .background(CvpmsTokens.Background)
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 24.dp, vertical = 22.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Column(
            Modifier.fillMaxWidth().widthIn(max = 440.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Row(
                    Modifier.weight(1f),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Surface(color = CvpmsTokens.Navy, shape = RoundedCornerShape(15.dp), modifier = Modifier.size(48.dp)) {
                        Icon(Icons.Outlined.HomeWork, null, tint = Color.White, modifier = Modifier.padding(12.dp))
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("CVPMS", fontSize = 21.sp, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy, letterSpacing = (-0.4).sp)
                        Text("COMMUNITY SERVICES", style = MaterialTheme.typography.labelSmall, color = CvpmsTokens.SecondaryText, letterSpacing = 1.1.sp)
                    }
                }
                TextButton(onClick = { onLanguageChange(if (language == "en") "zh" else "en") }) {
                    Text(if (language == "en") "中文" else "EN", color = CvpmsTokens.Blue, fontWeight = FontWeight.Bold)
                }
            }

            Card(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(24.dp),
                colors = CardDefaults.cardColors(containerColor = CvpmsTokens.Surface),
                border = androidx.compose.foundation.BorderStroke(1.dp, CvpmsTokens.Border),
                elevation = CardDefaults.cardElevation(0.dp),
            ) {
                Column(
                    Modifier.fillMaxWidth().padding(22.dp),
                    verticalArrangement = Arrangement.spacedBy(13.dp),
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        Text(
                            if (registerMode) tx("Create your resident account","建立住户账号") else tx("Welcome back","欢迎回来"),
                            style = MaterialTheme.typography.headlineSmall,
                            fontWeight = FontWeight.Bold,
                            color = CvpmsTokens.Navy,
                        )
                        Text(
                            if (registerMode)
                                tx("Choose your home unit and enter the community registration key.",
                                    "选择你的住宅单位，并输入社区注册密钥。")
                            else
                                tx("Sign in to continue to your community workspace.",
                                    "登录以继续使用社区管理系统。"),
                            style = MaterialTheme.typography.bodyMedium,
                            color = CvpmsTokens.SecondaryText,
                        )
                    }

                    if (registerMode) {
                        OutlinedTextField(
                            value = name,
                            onValueChange = { name = it },
                            label = { Text(tx("Full name","姓名")) },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            shape = RoundedCornerShape(13.dp),
                        )
                        OutlinedTextField(
                            value = phone,
                            onValueChange = { phone = it },
                            label = { Text(tx("Phone (optional)","电话（可选）")) },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            shape = RoundedCornerShape(13.dp),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                        )

                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(tx("Residential unit","住宅单位"), style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold, color = CvpmsTokens.PrimaryText)
                            OutlinedButton(
                                onClick = { unitMenuExpanded = true },
                                modifier = Modifier.fillMaxWidth(),
                                shape = RoundedCornerShape(13.dp),
                                contentPadding = PaddingValues(horizontal = 14.dp, vertical = 15.dp),
                            ) {
                                Text(
                                    selectedUnitLabel.ifBlank { tx("Select your block and unit","选择楼栋与单位") },
                                    modifier = Modifier.weight(1f),
                                    color = if (selectedUnitLabel.isBlank()) CvpmsTokens.SecondaryText else CvpmsTokens.PrimaryText,
                                )
                                Text("⌄", color = CvpmsTokens.SecondaryText)
                            }
                            DropdownMenu(
                                expanded = unitMenuExpanded,
                                onDismissRequest = { unitMenuExpanded = false },
                                modifier = Modifier.heightIn(max = 300.dp),
                            ) {
                                unitRows.forEach { row ->
                                    if (row.isJsonObject) {
                                        val unit = row.asJsonObject
                                        val id = unit.get("id")?.asString.orEmpty()
                                        val block = unit.get("block_name")?.asString.orEmpty()
                                        val number = unit.get("unit_number")?.asString.orEmpty()
                                        val floor = unit.get("floor_label")?.asString.orEmpty()
                                        val label = listOf(block, number, floor).filter { it.isNotBlank() }.joinToString(" · ")
                                        DropdownMenuItem(
                                            text = { Text(label) },
                                            onClick = {
                                                selectedUnitId = id
                                                selectedUnitLabel = label
                                                unitMenuExpanded = false
                                            },
                                        )
                                    }
                                }
                            }
                        }

                        OutlinedTextField(
                            value = registrationKey,
                            onValueChange = { registrationKey = it },
                            label = { Text(tx("Community registration key","社区注册密钥")) },
                            supportingText = { Text(tx("For this student project, one shared development key is used.",
                                "本学生项目目前使用统一的开发注册密钥。")) },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            shape = RoundedCornerShape(13.dp),
                            visualTransformation = PasswordVisualTransformation(),
                        )
                    }

                    OutlinedTextField(
                        value = email,
                        onValueChange = { email = it },
                        label = { Text(tx("Email address","电子邮箱")) },
                        modifier = Modifier.fillMaxWidth(),
                        singleLine = true,
                        shape = RoundedCornerShape(13.dp),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                    )
                    OutlinedTextField(
                        value = password,
                        onValueChange = { password = it },
                        label = { Text(tx("Password","密码")) },
                        modifier = Modifier.fillMaxWidth(),
                        singleLine = true,
                        shape = RoundedCornerShape(13.dp),
                        visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    )

                    if (registerMode) {
                        Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(tx("Password strength","密码强度"), style = MaterialTheme.typography.labelMedium, color = CvpmsTokens.SecondaryText)
                                Spacer(Modifier.weight(1f))
                                Text(strengthLabel, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                                    color = if (passwordStrong) CvpmsTokens.Success else CvpmsTokens.Warning)
                            }
                            LinearProgressIndicator(
                                progress = passwordScore / 5f,
                                modifier = Modifier.fillMaxWidth().height(6.dp),
                                color = if (passwordStrong) CvpmsTokens.Success else CvpmsTokens.Warning,
                                trackColor = CvpmsTokens.Border,
                            )
                            val checks = listOf(
                                tx("At least 8 characters","至少 8 个字符") to hasMinLength,
                                tx("One lowercase letter","至少一个小写字母") to hasLowercase,
                                tx("One uppercase letter","至少一个大写字母") to hasUppercase,
                                tx("One number","至少一个数字") to hasNumber,
                                tx("One symbol","至少一个特殊符号") to hasSymbol,
                            )
                            checks.forEach { (label, passed) ->
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                                    Icon(
                                        if (passed) Icons.Outlined.CheckCircle else Icons.Outlined.RadioButtonUnchecked,
                                        contentDescription = null,
                                        tint = if (passed) CvpmsTokens.Success else CvpmsTokens.SecondaryText,
                                        modifier = Modifier.size(15.dp),
                                    )
                                    Text(label, style = MaterialTheme.typography.labelSmall,
                                        color = if (passed) CvpmsTokens.Success else CvpmsTokens.SecondaryText)
                                }
                            }
                        }

                        OutlinedTextField(
                            value = confirmPassword,
                            onValueChange = { confirmPassword = it },
                            label = { Text(tx("Confirm password","确认密码")) },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            shape = RoundedCornerShape(13.dp),
                            isError = confirmPassword.isNotEmpty() && !passwordsMatch,
                            visualTransformation = PasswordVisualTransformation(),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                            supportingText = {
                                if (confirmPassword.isNotEmpty()) {
                                    Text(
                                        if (passwordsMatch) tx("Passwords match","密码一致")
                                        else tx("Passwords do not match","两次输入的密码不一致"),
                                        color = if (passwordsMatch) CvpmsTokens.Success else CvpmsTokens.Error,
                                    )
                                }
                            },
                        )
                    }

                    if (message.isNotBlank()) {
                        PremiumMessageStrip(message)
                    }

                    Button(
                        enabled = !busy && email.isNotBlank() && password.isNotBlank() &&
                            (!registerMode || (name.isNotBlank() && selectedUnitId.isNotBlank() &&
                                registrationKey.isNotBlank() && passwordStrong && passwordsMatch)),
                        modifier = Modifier.fillMaxWidth().height(52.dp),
                        shape = RoundedCornerShape(13.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
                        onClick = {
                            scope.launch {
                                busy = true
                                message = ""
                                try {
                                    if (registerMode) {
                                        if (!passwordStrong) {
                                            message = authText(language, "Please meet all password requirements.","请满足全部密码强度要求。")
                                            messageIsError = true
                                        } else if (password != confirmPassword) {
                                            message = authText(language, "The passwords do not match.","两次输入的密码不一致。")
                                            messageIsError = true
                                        } else {
                                            val response = api.post(
                                                "auth/register/",
                                                jsonObject(
                                                    "email" to email.trim(),
                                                    "password" to password,
                                                    "full_name" to name.trim(),
                                                    "phone" to phone.trim(),
                                                    "unit_id" to selectedUnitId,
                                                    "registration_key" to registrationKey.trim(),
                                                ),
                                            )
                                            if (response.get("success")?.asBoolean == true) {
                                                val data = response.getAsJsonObject("data")
                                                val access = data?.get("access")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                                val refresh = data?.get("refresh")?.takeUnless { it.isJsonNull }?.asString.orEmpty()
                                                if (access.isNotBlank() && refresh.isNotBlank()) {
                                                    store.save(access, refresh)
                                                    val me = api.get("auth/me/")
                                                    if (me.get("success")?.asBoolean == true) {
                                                        onSignedIn(me.getAsJsonObject("data"))
                                                    } else {
                                                        store.clear()
                                                        message = me.get("message")?.asString ?: authText(language, "Your account was created, but the profile could not be loaded. Please sign in.",
                                                            "账号已建立，但暂时无法读取资料，请重新登录。")
                                                        messageIsError = false
                                                        registerMode = false
                                                    }
                                                } else {
                                                    message = response.get("message")?.asString
                                                        ?: authText(language, "Registration complete. Verify your email if requested, then sign in. No administrator approval is needed.",
                                                            "注册完成。如系统要求，请先验证邮箱，然后登录；无需管理员审批。")
                                                    messageIsError = false
                                                    registerMode = false
                                                }
                                            } else {
                                                message = response.get("message")?.asString ?: authText(language, "Registration was not accepted.","注册未成功。")
                                                messageIsError = true
                                            }
                                        }
                                    } else {
                                        val response = api.post("auth/login/", jsonObject("email" to email.trim(), "password" to password))
                                        if (response.get("success")?.asBoolean == true) {
                                            val data = response.getAsJsonObject("data")
                                            store.save(data.get("access").asString, data.get("refresh").asString)
                                            val me = api.get("auth/me/")
                                            if (me.get("success")?.asBoolean == true) {
                                                onSignedIn(me.getAsJsonObject("data"))
                                            } else {
                                                store.clear()
                                                message = me.get("message")?.asString ?: authText(language, "Unable to load your profile.","无法读取个人资料。")
                                                messageIsError = true
                                            }
                                        } else {
                                            message = response.get("message")?.asString ?: authText(language, "Sign in was not successful.","登录失败。")
                                            messageIsError = true
                                        }
                                    }
                                } catch (error: Exception) {
                                    message = authErrorMessage(error, language)
                                    messageIsError = true
                                }
                                busy = false
                            }
                        },
                    ) {
                        if (busy) CircularProgressIndicator(Modifier.size(19.dp), strokeWidth = 2.dp, color = Color.White)
                        else Text(if (registerMode) tx("Create account","注册账号") else tx("Sign in","登录"), fontWeight = FontWeight.SemiBold)
                    }

                    TextButton(
                        onClick = {
                            registerMode = !registerMode
                            message = ""
                            messageIsError = false
                            if (!registerMode) {
                                confirmPassword = ""
                                registrationKey = ""
                                selectedUnitId = ""
                                selectedUnitLabel = ""
                                password = ""
                            }
                        },
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Text(
                            if (registerMode) tx("Already have an account? Sign in","已经有账号？登录")
                            else tx("New resident? Create an account","新住户？创建账号"),
                            color = CvpmsTokens.Blue,
                        )
                    }
                }
            }
            Text(
                tx("A shared workspace for residents, security guards and administrators.",
                    "为住户、保安和管理员提供的社区管理平台。"),
                style = MaterialTheme.typography.bodySmall,
                color = CvpmsTokens.SecondaryText,
            )
        }
    }
}

private fun authErrorMessage(error: Exception, language: String): String {
    val chinese = language == "zh"
    if (error is HttpException) {
        val raw = try { error.response()?.errorBody()?.string().orEmpty() } catch (_: Exception) { "" }
        val body = runCatching {
            com.google.gson.JsonParser.parseString(raw).takeIf { it.isJsonObject }?.asJsonObject
        }.getOrNull()
        val code = runCatching { body?.get("code")?.takeUnless { it.isJsonNull }?.asString.orEmpty() }.getOrDefault("")
        val serverMessage = listOf("message", "msg", "error_description", "error")
            .firstNotNullOfOrNull { key ->
                runCatching { body?.get(key)?.takeUnless { it.isJsonNull }?.asString?.takeIf { it.isNotBlank() } }.getOrNull()
            }.orEmpty()
        val normalized = "${code} ${serverMessage}".lowercase()

        return when {
            code == "weak_password" || normalized.contains("weak password") ->
                if (chinese) "密码强度不足。请使用至少 8 个字符，并包含大写字母、小写字母、数字和符号。"
                else "Password is too weak. Use at least 8 characters with uppercase, lowercase, a number and a symbol."
            code == "invalid_registration_key_or_unit" ->
                if (chinese) "注册密钥无效，或所选住宅单位不可用。请检查单位和密钥。"
                else "The registration key is invalid or the selected residential unit is unavailable."
            code in setOf("user_already_exists", "email_exists") || normalized.contains("already registered") ->
                if (chinese) "这个电子邮箱已经注册。请直接登录或使用其他邮箱。"
                else "This email is already registered. Sign in or use another email address."
            code == "invalid_credentials" || normalized.contains("invalid login credentials") ->
                if (chinese) "电子邮箱或密码不正确。"
                else "The email address or password is incorrect."
            normalized.contains("email not confirmed") ->
                if (chinese) "邮箱尚未验证。请先完成邮箱验证，再登录。"
                else "Your email has not been confirmed. Verify it before signing in."
            error.code() == 401 ->
                if (chinese) "登录会话已失效，请重新登录。"
                else "Your session is no longer valid. Please sign in again."
            else ->
                if (chinese) "服务器请求失败（HTTP ${error.code()}）。请检查资料后重试。"
                else serverMessage.ifBlank { "Server returned HTTP ${error.code()}." }
        }
    }

    val detail = error.message.orEmpty().lowercase()
    if (detail.contains("expired") || detail.contains("invalid jwt") || detail.contains("invalid refresh token")) {
        return if (chinese) "登录会话已失效，请重新登录。" else "Your session has expired. Please sign in again."
    }
    if (error is java.io.IOException) {
        return if (chinese) "无法连接服务器。请检查网络连接后重试。" else "Unable to reach the server. Check your internet connection and try again."
    }
    return if (chinese) "暂时无法完成请求，请稍后重试。" else "Unable to complete the request. Please try again."
}

private fun authText(language: String, english: String, chinese: String): String =
    if (language == "zh") chinese else english
