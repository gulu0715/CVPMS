package com.example.cvpms

import androidx.compose.foundation.background
import androidx.compose.foundation.Image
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
import androidx.compose.ui.res.painterResource
import com.example.cvpms.core.auth.SecureSessionStore
import com.example.cvpms.core.auth.ResidentRegistrationValidator
import com.example.cvpms.core.network.CvpmsApiClient
import com.example.cvpms.core.network.CvpmsAccountNotActiveException
import com.example.cvpms.core.network.jsonObject
import com.example.cvpms.ui.theme.CvpmsTokens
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
    var resolvedUnitLabel by remember { mutableStateOf("") }
    var resolvingKey by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf(externalMessage) }
    var messageIsError by remember { mutableStateOf(true) }
    var showRecoveryHelp by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    val hasMinLength = password.length >= 8
    val hasLowercase = password.any { it.isLowerCase() }
    val hasUppercase = password.any { it.isUpperCase() }
    val hasNumber = password.any { it.isDigit() }
    val hasSymbol = password.any { !it.isLetterOrDigit() }
    val passwordChecks = listOf(hasMinLength, hasLowercase, hasUppercase, hasNumber, hasSymbol)
    val passwordScore = passwordChecks.count { it }
    val passwordStrong = ResidentRegistrationValidator.isPasswordStrong(password)
    val passwordsMatch = ResidentRegistrationValidator.passwordsMatch(password, confirmPassword)
    val validEmail = ResidentRegistrationValidator.isValidEmail(email)
    val validUnitKeyLength = ResidentRegistrationValidator.isValidUnitAccessKeyLength(registrationKey)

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
                        Image(
                            painter = painterResource(id = com.example.cvpms.R.drawable.cvpms_brand_mark),
                            contentDescription = "CVPMS",
                            modifier = Modifier.fillMaxSize().padding(4.dp),
                        )
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text("CVPMS", fontSize = 21.sp, fontWeight = FontWeight.Bold, color = CvpmsTokens.Navy, letterSpacing = (-0.4).sp)
                        Text(
                            tx("Community Visitor and Parcel Management System", "社区访客与包裹管理系统"),
                            style = MaterialTheme.typography.labelSmall,
                            fontSize = if (language == "en") 7.sp else 8.sp,
                            color = CvpmsTokens.SecondaryText,
                            maxLines = 1,
                        )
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
                                tx("Enter your Unit Access Key.", "输入住宅单位访问密钥。")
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
                            label = { Text(tx("Phone number","电话号码")) },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            shape = RoundedCornerShape(13.dp),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                        )

                        OutlinedTextField(
                            value = registrationKey,
                            onValueChange = { registrationKey = it; resolvedUnitLabel = "" },
                            label = { Text(tx("Unit Access Key","住宅单位访问密钥")) },
                            supportingText = { Text(tx("Links your account to your Unit.", "将你的账号关联到住宅单位。")) },
                            modifier = Modifier.fillMaxWidth(),
                            singleLine = true,
                            shape = RoundedCornerShape(13.dp),
                            visualTransformation = PasswordVisualTransformation(),
                        )
                        OutlinedButton(
                            onClick = {
                                scope.launch {
                                    resolvingKey = true
                                    message = ""
                                    try {
                                        val check = api.post("auth/resolve-unit/", jsonObject(
                                            "unit_access_key" to registrationKey.trim(),
                                        ))
                                        if (check.get("success")?.asBoolean == true) {
                                            val unit = check.getAsJsonObject("data")
                                            resolvedUnitLabel = listOf(
                                                displayOrDash(unit?.get("block_name")?.takeUnless { it.isJsonNull }?.asString),
                                                displayOrDash(unit?.get("floor_label")?.takeUnless { it.isJsonNull }?.asString),
                                                displayOrDash(unit?.get("unit_number")?.takeUnless { it.isJsonNull }?.asString),
                                            ).joinToString(" · ")
                                            message = authText(language, "Unit verified. Confirm the home shown below before creating your account.",
                                                "密钥验证成功，请确认以下住宅单位后再创建账号。")
                                            messageIsError = false
                                        } else {
                                            resolvedUnitLabel = ""
                                            message = check.get("message")?.asString ?: authText(language, "Invalid Unit Access Key.",
                                                "Unit Access Key 无效。")
                                            messageIsError = true
                                        }
                                    } catch (error: Exception) {
                                        resolvedUnitLabel = ""
                                        message = authErrorMessage(error, language)
                                        messageIsError = true
                                    }
                                    resolvingKey = false
                                }
                            },
                            enabled = !resolvingKey && validUnitKeyLength,
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            if (resolvingKey) CircularProgressIndicator(Modifier.size(17.dp), strokeWidth = 2.dp)
                            else Text(tx("Verify Unit Access Key","验证住宅密钥"))
                        }
                        if (resolvedUnitLabel.isNotBlank()) {
                            Surface(
                                color = CvpmsTokens.SoftTeal,
                                shape = RoundedCornerShape(12.dp),
                                modifier = Modifier.fillMaxWidth(),
                            ) {
                                Column(Modifier.padding(13.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                    Text(tx("Unit confirmed","住宅单位已确认"), style = MaterialTheme.typography.labelMedium,
                                        color = CvpmsTokens.Teal, fontWeight = FontWeight.Bold)
                                    Text(resolvedUnitLabel, style = MaterialTheme.typography.titleSmall,
                                        color = CvpmsTokens.PrimaryText, fontWeight = FontWeight.SemiBold)
                                }
                            }
                        }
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

                    if (!registerMode) {
                        TextButton(
                            onClick = { showRecoveryHelp = true },
                            enabled = !busy,
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                                Text(tx("Forgot password?","忘记密码？"), color = CvpmsTokens.Blue)
                            }
                        }
                    }

                    if (registerMode) {
                        Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(tx("Password strength","密码强度"), style = MaterialTheme.typography.labelMedium, color = CvpmsTokens.SecondaryText)
                                Spacer(Modifier.weight(1f))
                                Text(strengthLabel, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                                    color = if (passwordStrong) CvpmsTokens.Success else CvpmsTokens.Warning)
                            }
                            LinearProgressIndicator(
                                progress = { passwordScore / 5f },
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
                        enabled = !busy && (if (registerMode) {
                            name.isNotBlank() && validEmail && phone.isNotBlank() && resolvedUnitLabel.isNotBlank() &&
                                validUnitKeyLength && passwordStrong && passwordsMatch
                        } else {
                            email.isNotBlank() && password.isNotBlank()
                        }),
                        modifier = Modifier.fillMaxWidth().height(52.dp),
                        shape = RoundedCornerShape(13.dp),
                        colors = ButtonDefaults.buttonColors(containerColor = CvpmsTokens.Navy),
                        onClick = {
                            scope.launch {
                                busy = true
                                message = ""
                                try {
                                    if (registerMode) {
                                        val missing = ResidentRegistrationValidator.missingRequiredFields(
                                            fullName = name,
                                            email = email,
                                            phone = phone,
                                            password = password,
                                            confirmation = confirmPassword,
                                            unitAccessKey = registrationKey,
                                        )
                                        if (missing.isNotEmpty()) {
                                            message = authText(
                                                language,
                                                "Complete the required details: " + missing.joinToString(", ") + ".",
                                                "请完成以下必填资料：" + missing.joinToString("、") + "。",
                                            )
                                            messageIsError = true
                                        } else {
                                            val response = api.post(
                                                "auth/register/",
                                                jsonObject(
                                                    "email" to email.trim(),
                                                    "password" to password,
                                                    "confirm_password" to confirmPassword,
                                                    "full_name" to name.trim(),
                                                    "phone" to phone.trim(),
                                                    "unit_access_key" to registrationKey.trim(),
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
                                                        ?: authText(language, "Your account is ready. Please sign in to continue.",
                                                            "账号已建立，请登录以继续使用。")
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
                                resolvedUnitLabel = ""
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

            if (showRecoveryHelp) {
                AlertDialog(
                    onDismissRequest = { showRecoveryHelp = false },
                    title = {
                        Text(tx("Account recovery","账号恢复"), fontWeight = FontWeight.Bold)
                    },
                    text = {
                        Text(
                            tx(
                                "No reset email or SMS is sent. Visit the management office for in-person verification. Never share your password or parcel OTP.",
                                "系统不会发送重置邮件或短信。请亲自到管理处核实身份。切勿透露密码或包裹 OTP。"
                            )
                        )
                    },
                    confirmButton = {
                        TextButton(onClick = { showRecoveryHelp = false }) {
                            Text(tx("Got it","知道了"))
                        }
                    },
                )
            }
        }
    }
}

private fun authErrorMessage(error: Exception, language: String): String {
    if (error is CvpmsAccountNotActiveException) return accountAccessMessage(error.status, language)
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
                if (chinese) "此账号尚未完成启用。请联系社区管理处核实账号状态；CVPMS 不会发送邮箱验证邮件。"
                else "This account is not enabled for sign-in. Contact the community management office; CVPMS does not send email verification messages."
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
