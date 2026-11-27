package com.example.cvpms

/**
 * Translate known server messages only. Unknown messages remain visible so the UI
 * never hides a backend failure or invents a success state.
 */
internal fun localizeQrValidationMessage(message: String, language: String): String {
    if (!language.equals("zh", ignoreCase = true)) return message
    val value = message.lowercase()
    return when {
        value.contains("qr_invalid_expired_or_used") ->
            "二维码无效、已过期或已使用。请住户重新生成访客通行证。"
        value.contains("preapproval_not_approved") ->
            "访客预先批准未获批准或已取消，不能登记入场。"
        value.contains("guard_required") ->
            "此操作仅限已授权的保安或管理员账号。"
        value.contains("qr pass accepted") ->
            "二维码验证成功，访客已登记入场。"
        value.contains("cannot reach supabase") ->
            "无法连接 Supabase。请检查网络连接后重试。"
        else -> message
    }
}

internal fun localizeParcelOtpMessage(message: String, language: String): String {
    val chinese = language.equals("zh", ignoreCase = true)
    val value = message.lowercase()
    if (value.contains("credential_not_found") || value.contains("incorrect otp")) {
        return if (chinese) "OTP 错误，请核对包裹及验证码后重试。"
        else "Incorrect OTP. Check the selected parcel and collection code."
    }
    if (!chinese) return message
    return when {
        value.contains("otp_temporarily_locked") ->
            "验证码已暂时锁定。请等待 15 分钟后再尝试。"
        value.contains("otp_expired") ->
            "此领取验证码已过期。请包裹拥有人或获授权成员重新生成验证码。"
        value.contains("otp_already_used") ->
            "此验证码已经使用，不能重复领取。"
        value.contains("credential_revoked") ->
            "此验证码已被撤销。请确认包裹共享授权或重新生成验证码。"
        value.contains("collector_account_not_active") ->
            "所选领取人的账号尚未启用。"
        value.contains("collector_not_owner_or_active_delegate") ->
            "所选领取人不是包裹拥有人或当前获授权的代领人。"
        value.contains("parcel_has_no_owner") ->
            "此包裹尚未分配给住户，不能生成个人领取验证码。"
        value.contains("parcel_not_available_for_collection") ->
            "此包裹当前不可领取。请刷新列表后重试。"
        value.contains("parcel_owner_or_active_delegate_required") ->
            "只有包裹拥有人或有效共享成员可以生成个人领取验证码。"
        value.contains("active_resident_required") || value.contains("active_resident_account_required") ->
            "需要使用已启用的住户账号执行此操作。"
        value.contains("parcel_already_collected") ->
            "此包裹已经完成领取，不能重复操作。"
        value.contains("parcel_not_found") ->
            "找不到此包裹记录。请刷新列表后重试。"
        value.contains("guard_required") ->
            "此操作仅限已授权的保安或管理员账号。"
        value.contains("parcel registered. the selected owner") ->
            "包裹已登记。所选住户已收到包含个人领取验证码的私人通知。"
        value.contains("parcel registered as unassigned") ->
            "包裹已登记为未分配状态，并保留在保安待处理列表中。指派住户后，系统才会发送私人领取验证码。"
        value.contains("parcel assigned.") ->
            "包裹已指派给所选住户，并已发送包含个人领取验证码的私人通知。"
        value.contains("your personal collection code is ready") ->
            "个人领取验证码已生成。领取包裹时仅向保安出示。"
        value.contains("otp verified") ->
            "验证码正确，包裹领取已完成。"
        value.contains("parcel shared.") ->
            "包裹已共享。获授权住户可在 CVPMS 中生成自己的个人领取验证码。"
        value.contains("parcel access revoked") || value.contains("parcel sharing") ->
            "包裹共享权限已撤销；该成员无法再查看或领取此包裹。"
        value.contains("cannot reach supabase") ->
            "无法连接 Supabase。请检查网络连接后重试。"
        else -> message
    }
}
