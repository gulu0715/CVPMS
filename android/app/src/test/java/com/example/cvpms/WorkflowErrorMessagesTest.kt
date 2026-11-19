package com.example.cvpms

import org.junit.Assert.assertEquals
import org.junit.Test

class WorkflowErrorMessagesTest {
    @Test
    fun localizesExpiredReusedAndUnapprovedQrPasses() {
        assertEquals(
            "二维码无效、已过期或已使用。请住户重新生成访客通行证。",
            localizeQrValidationMessage("qr_invalid_expired_or_used", "zh"),
        )
        assertEquals(
            "访客预先批准未获批准或已取消，不能登记入场。",
            localizeQrValidationMessage("preapproval_not_approved", "zh"),
        )
    }

    @Test
    fun localizesQrPermissionAndNetworkFailures() {
        assertEquals(
            "此操作仅限已授权的保安或管理员账号。",
            localizeQrValidationMessage("guard_required", "zh"),
        )
        assertEquals(
            "无法连接 Supabase。请检查网络连接后重试。",
            localizeQrValidationMessage("Cannot reach Supabase. Check your internet connection.", "zh"),
        )
    }

    @Test
    fun localizesWrongExpiredAndLockedOtp() {
        assertEquals(
            "验证码错误，失败次数已记录；连续错误 5 次将暂时锁定 15 分钟。",
            localizeParcelOtpMessage("Incorrect OTP. The failed attempt has been recorded.", "zh"),
        )
        assertEquals(
            "此领取验证码已过期。请包裹拥有人或获授权成员重新生成验证码。",
            localizeParcelOtpMessage("otp_expired", "zh"),
        )
        assertEquals(
            "验证码已暂时锁定。请等待 15 分钟后再尝试。",
            localizeParcelOtpMessage("otp_temporarily_locked", "zh"),
        )
    }

    @Test
    fun localizesOwnerDelegateAndAlreadyCollectedFailures() {
        assertEquals(
            "此包裹的共享授权已撤销或不再有效。",
            localizeParcelOtpMessage("delegate_share_inactive", "zh"),
        )
        assertEquals(
            "此验证码已经使用，不能重复领取。",
            localizeParcelOtpMessage("otp_already_used", "zh"),
        )
        assertEquals(
            "此包裹已经完成领取，不能重复操作。",
            localizeParcelOtpMessage("parcel_already_collected", "zh"),
        )
    }

    @Test
    fun preservesEnglishAndUnknownServerMessages() {
        assertEquals(
            "otp_expired",
            localizeParcelOtpMessage("otp_expired", "en"),
        )
        assertEquals(
            "unexpected_backend_error",
            localizeQrValidationMessage("unexpected_backend_error", "zh"),
        )
    }
}
