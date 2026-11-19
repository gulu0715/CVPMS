package com.example.cvpms

/**
 * Maps known PostgREST/RPC result codes to concise Chinese feedback while preserving
 * the original English text and any unknown server message.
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
    if (!language.equals("zh", ignoreCase = true)) return message
    val value = message.lowercase()
    return when {
        value.contains("otp_temporarily_locked") ->
            "验证码已暂时锁定。请等待 15 分钟后再尝试。"
        value.contains("otp_expired") ->
            "此领取验证码已过期。请包裹拥有人或获授权成员重新生成验证码。"
        value.contains("otp_already_used") ->
            "此验证码已经使用，不能重复领取。"
        value.contains("credential_revoked") ->
            "此验证码已被撤销。请确认包裹共享授权或重新生成验证码。"
        value.contains("credential_not_found") ->
            "找不到所选领取人的有效验证码。请先在 CVPMS 生成个人领取验证码。"
        value.contains("incorrect otp") ->
            "验证码错误，失败次数已记录；连续错误 5 次将暂时锁定 15 分钟。"
        value.contains("collector_not_active_member_of_parcel_unit") ->
            "所选领取人不是该住宅单位的有效住户成员。"
        value.contains("parcel_owner_mismatch") ->
            "此验证码不属于所选领取人。"
        value.contains("delegate_share_inactive") ->
            "此包裹的共享授权已撤销或不再有效。"
        value.contains("parcel_already_collected") ->
            "此包裹已经完成领取，不能重复操作。"
        value.contains("parcel_not_found") ->
            "找不到此包裹记录。请刷新列表后重试。"
        value.contains("guard_required") ->
            "此操作仅限已授权的保安或管理员账号。"
        value.contains("otp verified") ->
            "验证码正确，包裹领取已完成。"
        value.contains("cannot reach supabase") ->
            "无法连接 Supabase。请检查网络连接后重试。"
        else -> message
    }
}
