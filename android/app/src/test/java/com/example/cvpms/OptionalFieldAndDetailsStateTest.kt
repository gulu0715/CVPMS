package com.example.cvpms

import com.example.cvpms.ui.screens.FieldSpec
import com.example.cvpms.core.network.createCvpmsRequestGson
import com.example.cvpms.ui.screens.buildFormPayload
import com.example.cvpms.ui.screens.buildGuardParcelReceivePayload
import com.example.cvpms.ui.screens.buildGuardWalkInPayload
import com.example.cvpms.ui.screens.canSubmitGuardParcelReceive
import com.example.cvpms.ui.screens.canSubmitGuardWalkIn
import com.example.cvpms.ui.screens.canSaveProfileName
import com.example.cvpms.ui.screens.canSubmitForm
import com.example.cvpms.ui.screens.detailsRecordKey
import com.example.cvpms.ui.screens.isDetailsRecordExpanded
import com.example.cvpms.ui.screens.toggleDetailsRecordKey
import com.google.gson.JsonObject
import com.google.gson.JsonNull
import com.google.gson.JsonParser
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

    @Test
    fun guardWalkInAllowsBlankOptionalContactAndVisitDetails() {
        assertTrue(canSubmitGuardWalkIn("unit-1", "Visitor A"))
        assertFalse(canSubmitGuardWalkIn("", "Visitor A"))
        assertFalse(canSubmitGuardWalkIn("unit-1", " "))

        val payload = buildGuardWalkInPayload(
            residentialUnitId = "unit-1",
            visitorName = " Visitor A ",
            visitorPhone = "",
            vehiclePlate = "   ",
            purpose = "",
        )

        assertEquals("unit-1", payload.get("residential_units_id").asString)
        assertEquals("Visitor A", payload.get("visitor_name").asString)
        assertTrue(payload.get("visitor_phone").isJsonNull)
        assertTrue(payload.get("vehicle_plate").isJsonNull)
        assertTrue(payload.get("purpose").isJsonNull)
    }

    @Test
    fun guardParcelReceiveOnlyRequiresUnitAndRecipientDecision() {
        assertTrue(canSubmitGuardParcelReceive("unit-1", "resident-1", false))
        assertTrue(canSubmitGuardParcelReceive("unit-1", "", true))
        assertFalse(canSubmitGuardParcelReceive("unit-1", "", false))
        assertFalse(canSubmitGuardParcelReceive("", "resident-1", false))
    }

    @Test
    fun guardParcelReceiveAllowsAllOptionalMetadataToBeBlank() {
        val payload = buildGuardParcelReceivePayload(
            residentialUnitId = "unit-1",
            recipientProfilesId = "",
            unassignedRecipient = true,
            courierCompany = "",
            parcelLabel = "   ",
            trackingNumber = "",
            description = " ",
        )

        assertEquals("unit-1", payload.get("residential_units_id").asString)
        assertTrue(payload.get("recipient_profiles_id").isJsonNull)
        assertTrue(payload.get("courier_company").isJsonNull)
        assertTrue(payload.get("parcel_label").isJsonNull)
        assertTrue(payload.get("tracking_number").isJsonNull)
        assertTrue(payload.get("description").isJsonNull)
    }

    @Test
    fun guardParcelOptionalMetadataIsTrimmedWhenProvided() {
        val payload = buildGuardParcelReceivePayload(
            residentialUnitId = "unit-1",
            recipientProfilesId = "resident-1",
            unassignedRecipient = false,
            courierCompany = "  DHL  ",
            parcelLabel = "  Envelope  ",
            trackingNumber = "  TRACK-99  ",
            description = "  Documents  ",
        )

        assertEquals("DHL", payload.get("courier_company").asString)
        assertEquals("Envelope", payload.get("parcel_label").asString)
        assertEquals("TRACK-99", payload.get("tracking_number").asString)
        assertEquals("Documents", payload.get("description").asString)
    }


    @Test
    fun profileDisplayNameIsRequiredButWhitespaceIsNotAccepted() {
        assertTrue(canSaveProfileName("Resident A"))
        assertFalse(canSaveProfileName(""))
        assertFalse(canSaveProfileName("   "))
    }


    @Test
    fun apiRequestSerializerPreservesNullNamedRpcArguments() {
        val walkInArgs = JsonObject().apply {
            addProperty("p_residential_units_id", "unit-1")
            addProperty("p_visitor_name", "Visitor A")
            add("p_visitor_phone", JsonNull.INSTANCE)
            add("p_vehicle_no", JsonNull.INSTANCE)
            add("p_notes", JsonNull.INSTANCE)
        }
        val parcelArgs = JsonObject().apply {
            addProperty("p_residential_units_id", "unit-1")
            add("p_recipient_profiles_id", JsonNull.INSTANCE)
            add("p_courier_name", JsonNull.INSTANCE)
            add("p_tracking_reference", JsonNull.INSTANCE)
            add("p_description", JsonNull.INSTANCE)
            add("p_parcel_label", JsonNull.INSTANCE)
        }

        val gson = createCvpmsRequestGson()
        val serializedWalkIn = JsonParser.parseString(gson.toJson(walkInArgs)).asJsonObject
        val serializedParcel = JsonParser.parseString(gson.toJson(parcelArgs)).asJsonObject

        listOf("p_visitor_phone", "p_vehicle_no", "p_notes").forEach { key ->
            assertTrue(serializedWalkIn.has(key))
            assertTrue(serializedWalkIn.get(key).isJsonNull)
        }
        listOf(
            "p_recipient_profiles_id", "p_courier_name", "p_tracking_reference",
            "p_description", "p_parcel_label",
        ).forEach { key ->
            assertTrue(serializedParcel.has(key))
            assertTrue(serializedParcel.get(key).isJsonNull)
        }
    }

}
