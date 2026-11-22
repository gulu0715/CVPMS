package com.example.cvpms.core.auth

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** App-private, Android-Keystore-backed token storage. Tokens are encrypted at rest. */
class SecureSessionStore(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("cvpms_secure_session", Context.MODE_PRIVATE)
    private val alias = "cvpms.session.aes.v1"

    fun save(access: String, refresh: String) {
        prefs.edit()
            .putString("access", encrypt(access))
            .putString("refresh", encrypt(refresh))
            .apply()
    }

    fun accessToken(): String? = prefs.getString("access", null)?.let(::decrypt)
    fun refreshToken(): String? = prefs.getString("refresh", null)?.let(::decrypt)

    /**
     * A Visitor QR token is recoverable only by the Resident who created the pass on
     * this device. Store it encrypted with the Android Keystore key, scoped by user + pass.
     */
    fun saveVisitorPassToken(userId: String, preapprovalId: String, token: String) {
        if (userId.isBlank() || preapprovalId.isBlank() || token.isBlank()) return
        val saved = prefs.edit()
            .putString(visitorPassKey(userId, preapprovalId), encrypt(token))
            .commit()
        check(saved) { "Unable to persist the encrypted visitor QR token on this device." }
    }

    fun visitorPassToken(userId: String, preapprovalId: String): String? {
        if (userId.isBlank() || preapprovalId.isBlank()) return null
        return prefs.getString(visitorPassKey(userId, preapprovalId), null)?.let(::decrypt)
    }

    fun removeVisitorPassToken(userId: String, preapprovalId: String) {
        if (userId.isBlank() || preapprovalId.isBlank()) return
        prefs.edit().remove(visitorPassKey(userId, preapprovalId)).apply()
    }

    private fun visitorPassKey(userId: String, preapprovalId: String) =
        "visitor_pass.$userId.$preapprovalId"

    fun language(): String = prefs.getString("language", "en")?.takeIf { it == "zh" } ?: "en"

    fun saveLanguage(language: String) {
        prefs.edit().putString("language", if (language == "zh") "zh" else "en").apply()
    }

    fun clear() {
        // Keep the user's language preference when signing out or recovering a session.
        prefs.edit().remove("access").remove("refresh").apply()
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .build()
        )
        return generator.generateKey()
    }

    private fun encrypt(value: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val encrypted = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        val combined = cipher.iv + encrypted
        return Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decrypt(value: String): String? = try {
        val combined = Base64.decode(value, Base64.NO_WRAP)
        require(combined.size > 12) { "Invalid encrypted token." }
        val iv = combined.copyOfRange(0, 12)
        val cipherText = combined.copyOfRange(12, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
        String(cipher.doFinal(cipherText), Charsets.UTF_8)
    } catch (_: Exception) {
        clear()
        null
    }
}
