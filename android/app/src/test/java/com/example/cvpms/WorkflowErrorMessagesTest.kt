package com.example.cvpms

import org.junit.Assert.assertEquals
import org.junit.Test

class WorkflowErrorMessagesTest {
    @Test
    fun distinguishesInactiveAccountStatesFromNetworkFailures() {
        assertEquals(
            "此账号目前已暂停使用。请联系管理处确认账号状态。",
            accountAccessMessage("SUSPENDED", "zh"),
        )
        assertEquals(
            "This account is awaiting activation. Contact the management office for assistance.",
            accountAccessMessage("PENDING_APPROVAL", "en"),
        )
        assertEquals(
            "此账号未获批准。请联系管理处确认账号状态。",
            accountAccessMessage("REJECTED", "zh"),
        )
    }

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
            "OTP 错误，请核对包裹及验证码后重试。",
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
    fun mapsMissingCredentialAndWrongParcelToAnOperatorFriendlyOtpError() {
        assertEquals(
            "OTP 错误，请核对包裹及验证码后重试。",
            localizeParcelOtpMessage("credential_not_found", "zh"),
        )
        assertEquals(
            "Incorrect OTP. Check the selected parcel and collection code.",
            localizeParcelOtpMessage("credential_not_found", "en"),
        )
    }

    @Test
    fun localizesThreeNFCollectorOwnershipAndPrivacyErrors() {
        assertEquals(
            "所选领取人不是包裹拥有人或当前获授权的代领人。",
            localizeParcelOtpMessage("collector_not_owner_or_active_delegate", "zh"),
        )
        assertEquals(
            "此包裹尚未分配给住户，不能生成个人领取验证码。",
            localizeParcelOtpMessage("parcel_has_no_owner", "zh"),
        )
        assertEquals(
            "所选领取人的账号尚未启用。",
            localizeParcelOtpMessage("collector_account_not_active", "zh"),
        )
    }

    @Test
    fun localizesParcelRegistrationAndAssignmentFeedback() {
        assertEquals(
            "包裹已登记。所选住户已收到包含个人领取验证码的私人通知。",
            localizeParcelOtpMessage(
                "Parcel registered. The selected Owner has received a private notification containing their collection code.",
                "zh",
            ),
        )
        assertEquals(
            "包裹已登记为未分配状态，并保留在保安待处理列表中。指派住户后，系统才会发送私人领取验证码。",
            localizeParcelOtpMessage(
                "Parcel registered as unassigned. It remains in the Guard queue; assign it to a Resident to send a private collection code.",
                "zh",
            ),
        )
        assertEquals(
            "包裹已指派给所选住户，并已发送包含个人领取验证码的私人通知。",
            localizeParcelOtpMessage(
                "Parcel assigned. The selected Resident has received a private notification containing their collection code.",
                "zh",
            ),
        )
    }

    @Test
    fun localizesUsedRevokedAndAlreadyCollectedCredentials() {
        assertEquals(
            "此验证码已经使用，不能重复领取。",
            localizeParcelOtpMessage("otp_already_used", "zh"),
        )
        assertEquals(
            "此验证码已被撤销。请确认包裹共享授权或重新生成验证码。",
            localizeParcelOtpMessage("credential_revoked", "zh"),
        )
        assertEquals(
            "此包裹已经完成领取，不能重复操作。",
            localizeParcelOtpMessage("parcel_already_collected", "zh"),
        )
    }

    @Test
    fun preservesEnglishAndUnknownServerMessages() {
        assertEquals("otp_expired", localizeParcelOtpMessage("otp_expired", "en"))
        assertEquals(
            "Incorrect OTP. Check the selected parcel and collection code.",
            localizeParcelOtpMessage("Incorrect OTP. Raw server response", "en"),
        )
        assertEquals("unexpected_backend_error", localizeQrValidationMessage("unexpected_backend_error", "zh"))
    }
}
