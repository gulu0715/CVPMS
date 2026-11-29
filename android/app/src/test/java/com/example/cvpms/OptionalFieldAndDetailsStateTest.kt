package com.example.cvpms

import com.example.cvpms.ui.screens.FieldSpec
import com.example.cvpms.ui.screens.buildFormPayload
import com.example.cvpms.ui.screens.canSubmitForm
import com.example.cvpms.ui.screens.detailsRecordKey
import com.example.cvpms.ui.screens.isDetailsRecordExpanded
import com.example.cvpms.ui.screens.toggleDetailsRecordKey
import com.google.gson.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OptionalFieldAndDetailsStateTest {
    @Test
    fun accountDetailsUseAuthUserIdWhenGenericIdIsAbsent() {
        val account = JsonObject().apply {
            addProperty("auth_user_id", "auth-user-1")
            addProperty("profiles_id", "profile-1")
        }

        assertEquals("auth-user-1", detailsRecordKey("accounts", account))
        assertFalse(isDetailsRecordExpanded("accounts", account, ""))
        assertEquals("auth-user-1", toggleDetailsRecordKey("accounts", account, ""))
        assertTrue(isDetailsRecordExpanded("accounts", account, "auth-user-1"))
        assertEquals("", toggleDetailsRecordKey("accounts", account, "auth-user-1"))
    }

    @Test
    fun missingRecordIdentityNeverAppearsExpandedOrTogglesOpen() {
        val account = JsonObject()
        assertEquals("", detailsRecordKey("accounts", account))
        assertFalse(isDetailsRecordExpanded("accounts", account, ""))
        assertEquals("", toggleDetailsRecordKey("accounts", account, ""))
    }

    @Test
    fun optionalBlankFieldDoesNotBlockFormSubmission() {
        val fields = listOf(
            FieldSpec("block", "Block"),
            FieldSpec("unit_number", "Unit number"),
            FieldSpec("floor_label", "Floor label (optional)", required = false),
        )

        assertTrue(
            canSubmitForm(
                fields,
                mapOf("block" to "Block A", "unit_number" to "F1-U1", "floor_label" to "")
            )
        )
        assertFalse(
            canSubmitForm(
                fields,
                mapOf("block" to "", "unit_number" to "F1-U1", "floor_label" to "")
            )
        )
    }

    @Test
    fun optionalBlankFieldIsSerializedAsExplicitNull() {
        val fields = listOf(
            FieldSpec("block", "Block"),
            FieldSpec("floor_label", "Floor label (optional)", required = false),
        )

        val payload = buildFormPayload(fields, mapOf("block" to " Block A ", "floor_label" to "   "))

        assertEquals("Block A", payload.get("block").asString)
        assertTrue(payload.get("floor_label").isJsonNull)
    }

    @Test
    fun optionalValueIsTrimmedAndStored() {
        val fields = listOf(FieldSpec("tracking_number", "Tracking number (optional)", required = false))

        val payload = buildFormPayload(fields, mapOf("tracking_number" to "  TRACK-123  "))

        assertEquals("TRACK-123", payload.get("tracking_number").asString)
    }
}
