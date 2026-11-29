package com.example.cvpms.ui.screens

import com.google.gson.JsonNull
import com.google.gson.JsonObject

/** Input metadata shared by feature route forms and their dialog components. */
internal data class FieldSpec(
    val key: String,
    val label: String,
    val initial: String = "",
    val secret: Boolean = false,
    val required: Boolean = true,
)

internal fun detailsRecordKey(route: String, item: JsonObject): String {
    val key = if (route in setOf("accounts", "residents")) "auth_user_id" else "id"
    return item.get(key)?.takeUnless { it.isJsonNull }?.let {
        runCatching { it.asString }.getOrDefault("")
    }.orEmpty()
}

internal fun isDetailsRecordExpanded(route: String, item: JsonObject, expandedKey: String): Boolean {
    val key = detailsRecordKey(route, item)
    return key.isNotBlank() && key == expandedKey
}

internal fun toggleDetailsRecordKey(route: String, item: JsonObject, expandedKey: String): String {
    val key = detailsRecordKey(route, item)
    if (key.isBlank()) return expandedKey
    return if (key == expandedKey) "" else key
}

internal fun canSubmitForm(fields: List<FieldSpec>, values: Map<String, String>): Boolean =
    fields.filter { it.required }.all { values[it.key]?.isNotBlank() == true }

internal fun buildFormPayload(fields: List<FieldSpec>, values: Map<String, String>): JsonObject =
    JsonObject().apply {
        fields.forEach { field ->
            val value = values[field.key]?.trim().orEmpty()
            when {
                value.isNotBlank() -> addProperty(field.key, value)
                !field.required -> add(field.key, JsonNull.INSTANCE)
            }
        }
    }


private fun JsonObject.addOptionalText(key: String, value: String) {
    val normalized = value.trim()
    if (normalized.isBlank()) add(key, JsonNull.INSTANCE) else addProperty(key, normalized)
}

/** A Guard walk-in requires a resolved Unit and visitor name; contact and visit details are optional. */
internal fun canSubmitGuardWalkIn(residentialUnitId: String, visitorName: String): Boolean =
    residentialUnitId.isNotBlank() && visitorName.isNotBlank()

internal fun buildGuardWalkInPayload(
    residentialUnitId: String,
    visitorName: String,
    visitorPhone: String,
    vehiclePlate: String,
    purpose: String,
): JsonObject = JsonObject().apply {
    addProperty("residential_units_id", residentialUnitId)
    addProperty("visitor_name", visitorName.trim())
    addOptionalText("visitor_phone", visitorPhone)
    addOptionalText("vehicle_plate", vehiclePlate)
    addOptionalText("purpose", purpose)
}

/** Recipient selection is required unless the Guard explicitly chooses the staff-only unassigned queue. */
internal fun canSubmitGuardParcelReceive(
    residentialUnitId: String,
    recipientProfilesId: String,
    unassignedRecipient: Boolean,
): Boolean = residentialUnitId.isNotBlank() &&
    (recipientProfilesId.isNotBlank() || unassignedRecipient)

internal fun buildGuardParcelReceivePayload(
    residentialUnitId: String,
    recipientProfilesId: String,
    unassignedRecipient: Boolean,
    courierCompany: String,
    parcelLabel: String,
    trackingNumber: String,
    description: String,
): JsonObject = JsonObject().apply {
    addProperty("residential_units_id", residentialUnitId)
    if (unassignedRecipient || recipientProfilesId.isBlank()) {
        add("recipient_profiles_id", JsonNull.INSTANCE)
    } else {
        addProperty("recipient_profiles_id", recipientProfilesId)
    }
    addOptionalText("courier_company", courierCompany)
    addOptionalText("parcel_label", parcelLabel)
    addOptionalText("tracking_number", trackingNumber)
    addOptionalText("description", description)
}


/** Profile Display Name is required; Phone remains an optional contact field. */
internal fun canSaveProfileName(displayName: String): Boolean = displayName.isNotBlank()
